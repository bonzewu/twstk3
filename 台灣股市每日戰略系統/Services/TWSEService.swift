import Foundation

/// 臺灣證券交易所（TWSE）盤後資料服務
actor TWSEService {
    private let http: HTTPClient
    private let cache: PersistenceStore

    init(http: HTTPClient = HTTPClient(), cache: PersistenceStore) {
        self.http = http
        self.cache = cache
    }

    // MARK: 每日收盤行情

    /// 取得指定日期的全市場收盤行情；非交易日回傳 nil。已收盤的日期會快取到磁碟。
    func snapshot(dateKey: String) async throws -> DailySnapshot? {
        if let cached: DailySnapshot = cache.loadCache(name: "mi_index_\(dateKey)") {
            return cached
        }
        let url = "https://www.twse.com.tw/rwd/zh/afterTrading/MI_INDEX?date=\(dateKey)&type=ALLBUT0999&response=json"
        let json = try await http.getJSON(url)
        guard let snapshot = Self.parseMIIndex(json, dateKey: dateKey) else {
            AppLogger.network.info("MI_INDEX \(dateKey, privacy: .public) 無資料（可能為休市日或尚未收盤）")
            return nil
        }
        cache.saveCache(snapshot, name: "mi_index_\(dateKey)")
        return snapshot
    }

    /// 從 `before` 當天往前找，取得最近 `count` 個交易日的快照（新 → 舊）
    func recentSnapshots(count: Int, from date: Date = Date(), maxLookback: Int = 14) async throws -> [DailySnapshot] {
        var result: [DailySnapshot] = []
        var cursor = date
        for _ in 0..<maxLookback where result.count < count {
            if TaipeiClock.isWeekday(cursor) {
                let key = TaipeiClock.dateKey(cursor)
                // 今天的資料要等 14:00 後才會公布，避免無效請求
                let isTodayBeforeRelease = key == TaipeiClock.dateKey(Date())
                    && TaipeiClock.minuteOfDay(Date()) < TaipeiClock.hm(14, 0)
                if !isTodayBeforeRelease, let snap = try await snapshot(dateKey: key) {
                    result.append(snap)
                }
                // TWSE 有頻率限制，每次請求間隔一下
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            cursor = TaipeiClock.calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        guard !result.isEmpty else { throw AppError.noData("近 \(maxLookback) 天沒有任何交易日資料") }
        return result
    }

    /// 解析 MI_INDEX JSON（純函式，方便單元測試）
    static func parseMIIndex(_ json: Any, dateKey: String) -> DailySnapshot? {
        guard let root = json as? [String: Any],
              (root["stat"] as? String) == "OK",
              let tables = root["tables"] as? [[String: Any]] else { return nil }

        let quoteTable = tables.first { (($0["title"] as? String) ?? "").contains("每日收盤行情") }
        guard let quoteTable,
              let fields = quoteTable["fields"] as? [String],
              let rows = quoteTable["data"] as? [[Any]] else { return nil }

        func index(_ name: String) -> Int? { fields.firstIndex(of: name) }
        guard let iCode = index("證券代號"), let iName = index("證券名稱"),
              let iVol = index("成交股數"), let iValue = index("成交金額"),
              let iOpen = index("開盤價"), let iHigh = index("最高價"),
              let iLow = index("最低價"), let iClose = index("收盤價"),
              let iSign = index("漲跌(+/-)"), let iChange = index("漲跌價差") else { return nil }

        let quotes: [DailyQuote] = rows.compactMap { row in
            let cells = row.map { "\($0)" }
            guard cells.count > max(iChange, iSign, iClose),
                  let close = NumberParsing.double(cells[iClose]),
                  let open = NumberParsing.double(cells[iOpen]),
                  let high = NumberParsing.double(cells[iHigh]),
                  let low = NumberParsing.double(cells[iLow]) else { return nil }
            let change = (NumberParsing.double(cells[iChange]) ?? 0) * NumberParsing.sign(cells[iSign])
            return DailyQuote(
                code: cells[iCode].trimmingCharacters(in: .whitespaces),
                name: cells[iName].trimmingCharacters(in: .whitespaces),
                volume: NumberParsing.double(cells[iVol]) ?? 0,
                tradeValue: NumberParsing.double(cells[iValue]) ?? 0,
                open: open, high: high, low: low, close: close,
                change: change
            )
        }

        // 大盤統計資訊：取「總計」列的成交金額
        let statTable = tables.first { (($0["title"] as? String) ?? "").contains("大盤統計資訊") }
        let marketValue: Double = {
            guard let rows = statTable?["data"] as? [[Any]] else { return 0 }
            let total = rows.first { "\($0.first ?? "")".contains("總計") } ?? rows.first
            return total.flatMap { $0.count > 1 ? NumberParsing.double("\($0[1])") : nil } ?? 0
        }()

        return quotes.isEmpty ? nil : DailySnapshot(dateKey: dateKey, quotes: quotes, marketTradeValue: marketValue)
    }

    // MARK: 上櫃（TPEx）

    /// 取得上櫃最近一個交易日的收盤行情（每日快取一次）
    func otcSnapshot() async -> DailySnapshot? {
        let cacheName = "otc_daily_\(TaipeiClock.dateKey(Date()))"
        if let cached: DailySnapshot = cache.loadCache(name: cacheName) { return cached }
        do {
            let json = try await http.getJSON("https://www.tpex.org.tw/openapi/v1/tpex_mainboard_daily_close_quotes")
            guard let snapshot = Self.parseTPExDaily(json) else {
                AppLogger.network.error("TPEx 收盤行情解析失敗")
                return cache.loadLatestCache(prefix: "otc_daily_")
            }
            cache.saveCache(snapshot, name: cacheName)
            AppLogger.network.info("TPEx 收盤行情 \(snapshot.dateKey, privacy: .public)：\(snapshot.quotes.count) 檔")
            return snapshot
        } catch {
            AppLogger.network.error("TPEx 收盤行情取得失敗：\(error.localizedDescription, privacy: .public)")
            return cache.loadLatestCache(prefix: "otc_daily_")
        }
    }

    /// 解析 TPEx 每日收盤行情（純函式）。日期為民國年 yyyMMdd，會轉成西元 yyyyMMdd。
    static func parseTPExDaily(_ json: Any) -> DailySnapshot? {
        guard let rows = json as? [[String: Any]] else { return nil }
        let quotes: [DailyQuote] = rows.compactMap { row in
            let str = { (key: String) in row[key] as? String }
            guard let code = str("SecuritiesCompanyCode")?.trimmingCharacters(in: .whitespaces),
                  let close = NumberParsing.double(str("Close")),
                  let open = NumberParsing.double(str("Open")),
                  let high = NumberParsing.double(str("High")),
                  let low = NumberParsing.double(str("Low")) else { return nil }
            return DailyQuote(
                code: code,
                name: str("CompanyName")?.trimmingCharacters(in: .whitespaces) ?? code,
                volume: NumberParsing.double(str("TradingShares")) ?? 0,
                tradeValue: NumberParsing.double(str("TransactionAmount")) ?? 0,
                open: open, high: high, low: low, close: close,
                change: NumberParsing.double(str("Change")?.replacingOccurrences(of: "+", with: "")) ?? 0
            )
        }
        guard !quotes.isEmpty else { return nil }
        let rocDate = (rows.first?["Date"] as? String) ?? ""
        return DailySnapshot(dateKey: Self.gregorianKey(fromROC: rocDate) ?? rocDate, quotes: quotes, marketTradeValue: 0)
    }

    /// 民國年 yyyMMdd → 西元 yyyyMMdd
    static func gregorianKey(fromROC roc: String) -> String? {
        guard roc.count == 7, let year = Int(roc.prefix(3)) else { return nil }
        return "\(year + 1911)\(roc.suffix(4))"
    }

    // MARK: 產業別

    /// 取得上市＋上櫃公司代號 → 產業名稱對照表（每日快取一次）
    func industryMap() async -> [String: String] {
        let cacheName = "industry_all_\(TaipeiClock.dateKey(Date()))"
        if let cached: [String: String] = cache.loadCache(name: cacheName) { return cached }
        async let listed = listedIndustries()
        async let otc = otcIndustries()
        let (tse, tpex) = await (listed, otc)
        let map = tse.merging(tpex) { first, _ in first }
        if tse.isEmpty || tpex.isEmpty {
            AppLogger.network.error("產業別不完整：上市 \(tse.count) 檔、上櫃 \(tpex.count) 檔")
            // 不完整時不寫入當日快取，改用最近一次完整快取補上
            let fallback: [String: String] = cache.loadLatestCache(prefix: "industry_all_") ?? [:]
            return fallback.merging(map) { _, new in new }
        }
        cache.saveCache(map, name: cacheName)
        return map
    }

    /// 上市產業別（TWSE OpenAPI JSON）
    private func listedIndustries() async -> [String: String] {
        do {
            let json = try await http.getJSON("https://openapi.twse.com.tw/v1/opendata/t187ap03_L")
            guard let rows = json as? [[String: Any]] else { return [:] }
            return Dictionary(
                rows.compactMap { row -> (String, String)? in
                    guard let code = row["公司代號"] as? String,
                          let industry = row["產業別"] as? String else { return nil }
                    return (code, Self.industryName(industry))
                },
                uniquingKeysWith: { a, _ in a }
            )
        } catch {
            AppLogger.network.error("上市產業別取得失敗：\(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    /// 上櫃產業別（MOPS 開放資料 CSV；產業代碼與上市相同）
    private func otcIndustries() async -> [String: String] {
        do {
            let data = try await http.get("https://mopsfin.twse.com.tw/opendata/t187ap03_O.csv")
            guard let text = String(data: data, encoding: .utf8) else {
                throw AppError.decoding("上櫃公司基本資料 CSV 不是 UTF-8")
            }
            return Self.industries(fromCSV: text)
        } catch {
            AppLogger.network.error("上櫃產業別取得失敗：\(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    /// 從公司基本資料 CSV 取出「公司代號 → 產業名稱」（純函式）
    static func industries(fromCSV text: String) -> [String: String] {
        let rows = CSVParser.parse(text)
        guard let header = rows.first,
              let iCode = header.firstIndex(of: "公司代號"),
              let iIndustry = header.firstIndex(of: "產業別") else { return [:] }
        return Dictionary(
            rows.dropFirst().compactMap { row -> (String, String)? in
                guard row.count > max(iCode, iIndustry) else { return nil }
                let code = row[iCode].trimmingCharacters(in: .whitespaces)
                return code.isEmpty ? nil : (code, industryName(row[iIndustry].trimmingCharacters(in: .whitespaces)))
            },
            uniquingKeysWith: { a, _ in a }
        )
    }

    /// TWSE 產業別代碼對照
    static func industryName(_ code: String) -> String {
        let table: [String: String] = [
            "01": "水泥", "02": "食品", "03": "塑膠", "04": "紡織", "05": "電機機械",
            "06": "電器電纜", "08": "玻璃陶瓷", "09": "造紙", "10": "鋼鐵", "11": "橡膠",
            "12": "汽車", "14": "建材營造", "15": "航運", "16": "觀光餐旅", "17": "金融保險",
            "18": "貿易百貨", "19": "綜合", "20": "其他", "21": "化學", "22": "生技醫療",
            "23": "油電燃氣", "24": "半導體", "25": "電腦週邊", "26": "光電", "27": "通信網路",
            "28": "電子零組件", "29": "電子通路", "30": "資訊服務", "31": "其他電子",
            "32": "文化創意", "33": "農業科技", "34": "電子商務", "35": "綠能環保",
            "36": "數位雲端", "37": "運動休閒", "38": "居家生活", "91": "存託憑證"
        ]
        return table[code] ?? "其他"
    }
}
