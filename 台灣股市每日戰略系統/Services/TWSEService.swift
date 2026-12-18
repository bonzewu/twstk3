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

    // MARK: 產業別

    /// 取得上市公司代號 → 產業名稱對照表（每日快取一次）
    func industryMap() async -> [String: String] {
        let cacheName = "industry_\(TaipeiClock.dateKey(Date()))"
        if let cached: [String: String] = cache.loadCache(name: cacheName) { return cached }
        do {
            let json = try await http.getJSON("https://openapi.twse.com.tw/v1/opendata/t187ap03_L")
            guard let rows = json as? [[String: Any]] else { return [:] }
            let map: [String: String] = Dictionary(
                rows.compactMap { row -> (String, String)? in
                    guard let code = row["公司代號"] as? String,
                          let industry = row["產業別"] as? String else { return nil }
                    return (code, Self.industryName(industry))
                },
                uniquingKeysWith: { a, _ in a }
            )
            cache.saveCache(map, name: cacheName)
            return map
        } catch {
            AppLogger.network.error("產業別取得失敗：\(error.localizedDescription, privacy: .public)")
            return cache.loadLatestCache(prefix: "industry_") ?? [:]
        }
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
