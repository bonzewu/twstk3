import Foundation

/// TWSE 基本市況報導（MIS）即時報價服務
actor MISService {
    private let http: HTTPClient
    /// 每次請求的最大檔數（MIS 單次查詢過多會被拒）
    private let batchSize = 50

    init(http: HTTPClient = HTTPClient()) {
        self.http = http
    }

    /// 取得多檔上市股票即時報價；`includeOTC` 為 true 的代號會同時以上櫃查詢
    func quotes(tseCodes: [String], otcCodes: [String] = []) async -> [String: LiveQuote] {
        let channels = tseCodes.map { "tse_\($0).tw" } + otcCodes.map { "otc_\($0).tw" }
        let batches = stride(from: 0, to: channels.count, by: batchSize).map {
            Array(channels[$0..<min($0 + batchSize, channels.count)])
        }
        var merged: [String: LiveQuote] = [:]
        for batch in batches {
            do {
                let quotes = try await fetch(channels: batch)
                quotes.forEach { merged[$0.code] = $0 }
            } catch {
                AppLogger.network.error("MIS 批次查詢失敗：\(error.localizedDescription, privacy: .public)")
            }
        }
        return merged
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
        let json = try await http.getJSON(url, headers: ["Referer": "https://mis.twse.com.tw/stock/index.jsp"])
        return Self.parse(json)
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
