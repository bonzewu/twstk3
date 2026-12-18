import Foundation

/// TWSE 基本市況報導（MIS）即時報價服務
actor MISService {
    private let http: HTTPClient
    /// 每次請求的預設檔數（實測 MIS 單次 100 檔可用，200 檔會回「參數不足」）
    static let maxBatchSize = 100

    init(http: HTTPClient = HTTPClient()) {
        self.http = http
    }

    /// 將頻道切成批次（純函式）
    static func batches(_ channels: [String], size: Int) -> [[String]] {
        let size = max(1, min(size, maxBatchSize))
        return stride(from: 0, to: channels.count, by: size).map {
            Array(channels[$0..<min($0 + size, channels.count)])
        }
    }

    /// 取得多檔即時報價
    /// - Parameters:
    ///   - tseCodes: 上市代號
    ///   - otcCodes: 上櫃代號
    ///   - batchSize: 每次請求檔數（最多 100）
    ///   - pause: 批次間隔秒數；全市場掃描時要放慢，避免被 MIS 暫時封鎖
    func quotes(tseCodes: [String], otcCodes: [String] = [], batchSize: Int = 50,
                pause: Double = 0) async -> [String: LiveQuote] {
        let channels = tseCodes.map { "tse_\($0).tw" } + otcCodes.map { "otc_\($0).tw" }
        let groups = Self.batches(channels, size: batchSize)
        var merged: [String: LiveQuote] = [:]
        var failures = 0
        var consecutiveFailures = 0
        for (index, batch) in groups.enumerated() {
            if index > 0, pause > 0 {
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            }
            if let quotes = await fetchWithBackoff(channels: batch, label: "\(index + 1)/\(groups.count)") {
                quotes.forEach { merged[$0.code] = $0 }
                consecutiveFailures = 0
            } else {
                failures += 1
                consecutiveFailures += 1
                // 熔斷：連續失敗代表已被限流，繼續打只會延長封鎖時間
                if consecutiveFailures >= Self.circuitBreakerThreshold {
                    AppLogger.network.error("MIS 連續 \(consecutiveFailures) 批失敗，提早結束本輪掃描（完成 \(index + 1)/\(groups.count) 批）")
                    break
                }
            }
        }
        if groups.count > 2 {
            AppLogger.network.info("MIS 掃描 \(channels.count) 檔，取得 \(merged.count) 檔，失敗批次 \(failures)")
        }
        return merged
    }

    /// MIS 單次請求逾時秒數
    static let requestTimeout: TimeInterval = 8
    /// 連續失敗幾批後停止本輪掃描
    static let circuitBreakerThreshold = 3
    /// 限流時的退避秒數（依序重試）
    static let backoffSeconds: [Double] = [3, 6]

    /// 單一批次：遇到限流（空白回應）或網路錯誤時退避後重試
    private func fetchWithBackoff(channels: [String], label: String) async -> [LiveQuote]? {
        for attempt in 0...Self.backoffSeconds.count {
            do {
                return try await fetch(channels: channels)
            } catch {
                guard attempt < Self.backoffSeconds.count else {
                    AppLogger.network.error("MIS 批次 \(label) 放棄：\(error.localizedDescription, privacy: .public)")
                    return nil
                }
                let wait = Self.backoffSeconds[attempt]
                AppLogger.network.info("MIS 批次 \(label) 失敗（\(error.localizedDescription, privacy: .public)），\(Int(wait)) 秒後重試")
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
        return nil
    }

    /// 取得加權指數即時資料
    func indexQuote() async -> LiveQuote? {
        (try? await fetch(channels: ["tse_t00.tw"]))?.first
    }

    private func fetch(channels: [String]) async throws -> [LiveQuote] {
        let joined = channels.joined(separator: "|")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?
            .replacingOccurrences(of: "|", with: "%7C") ?? ""
        let url = "https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch=\(joined)&json=1&delay=0"
        // 正常回應約 0.1 秒；被限流時連線可能卡住，縮短逾時以便盡快退避
        let data = try await http.get(url, headers: ["Referer": "https://mis.twse.com.tw/stock/index.jsp"],
                                      retries: 0, timeout: Self.requestTimeout)
        if Self.isThrottledResponse(data) { throw AppError.throttled("MIS") }
        do {
            return Self.parse(try JSONSerialization.jsonObject(with: data))
        } catch {
            throw AppError.decoding("MIS 回應不是 JSON（\(data.count) bytes）")
        }
    }

    /// MIS 限流時會回 HTTP 200 但內容只有空白與換行（純函式）
    static func isThrottledResponse(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 解析 MIS 回應（純函式）
    static func parse(_ json: Any) -> [LiveQuote] {
        guard let root = json as? [String: Any],
              let items = root["msgArray"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            let str = { (key: String) in item[key] as? String }
            guard let code = str("c") else { return nil }
            let previous = NumberParsing.double(str("y")) ?? 0
            // 最新成交價可能為 "-"（該快照無成交），依序退回其他欄位
            let tradeLast = (item["trade"] as? [String: Any]).flatMap { NumberParsing.double($0["z"] as? String) }
            let firstBid = str("b")?.split(separator: "_").first.flatMap { NumberParsing.double(String($0)) }
            let last = NumberParsing.double(str("z")) ?? tradeLast ?? NumberParsing.double(str("pz")) ?? firstBid ?? previous
            return LiveQuote(
                code: code,
                name: str("n") ?? code,
                last: last,
                open: NumberParsing.double(str("o")) ?? 0,
                high: NumberParsing.double(str("h")) ?? 0,
                low: NumberParsing.double(str("l")) ?? 0,
                previousClose: previous,
                accumulatedLots: NumberParsing.double(str("v")) ?? 0,
                time: str("t") ?? "",
                exchange: str("ex") ?? "tse"
            )
        }
    }
}
