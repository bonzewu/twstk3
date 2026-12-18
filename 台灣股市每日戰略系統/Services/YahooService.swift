import Foundation

/// Yahoo Finance 圖表 API：提供 5 分 K、日 K 與美股指數
actor YahooService {
    private let http: HTTPClient

    init(http: HTTPClient = HTTPClient()) {
        self.http = http
    }

    /// 美股與相關指數
    static let usIndices: [(symbol: String, name: String)] = [
        ("^DJI", "道瓊工業"),
        ("^GSPC", "S&P 500"),
        ("^IXIC", "那斯達克"),
        ("^SOX", "費城半導體")
    ]

    static let taiexSymbol = "^TWII"

    /// 將台股代號轉為 Yahoo 代號
    static func symbol(for code: String, isOTC: Bool) -> String {
        "\(code).\(isOTC ? "TWO" : "TW")"
    }

    /// 取得 K 棒（interval 例：5m、1d；range 例：5d、3mo）
    func bars(symbol: String, interval: String, range: String) async throws -> [Bar] {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? symbol
        let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=\(interval)&range=\(range)"
        let json = try await http.getJSON(url)
        let bars = Self.parseChart(json)
        guard !bars.isEmpty else { throw AppError.noData("Yahoo \(symbol) \(interval)") }
        return bars
    }

    /// 取得單一指數最新漲跌幅
    func indexChange(symbol: String, name: String) async throws -> IndexChange {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? symbol
        let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=1d&range=5d"
        let json = try await http.getJSON(url)
        let closes = Self.parseChart(json).map(\.close)
        guard closes.count >= 2, let last = closes.last else { throw AppError.noData("Yahoo \(symbol)") }
        let prev = closes[closes.count - 2]
        return IndexChange(symbol: symbol, name: name, close: last, changePercent: (last - prev) / prev * 100)
    }

    /// 解析 chart JSON（純函式）。會略過 null 值的 K 棒。
    static func parseChart(_ json: Any) -> [Bar] {
        guard let root = json as? [String: Any],
              let chart = root["chart"] as? [String: Any],
              let result = (chart["result"] as? [[String: Any]])?.first,
              let rawTimestamps = result["timestamp"] as? [Any],
              let indicators = result["indicators"] as? [String: Any],
              let quote = (indicators["quote"] as? [[String: Any]])?.first else { return [] }
        // 經由 NSNumber 轉換，整數或浮點數皆可處理
        let timestamps = rawTimestamps.compactMap { ($0 as? NSNumber)?.doubleValue }

        func series(_ key: String) -> [Double?] {
            (quote[key] as? [Any] ?? []).map { ($0 as? NSNumber)?.doubleValue }
        }
        let opens = series("open"), highs = series("high"), lows = series("low")
        let closes = series("close"), volumes = series("volume")

        return timestamps.indices.compactMap { i in
            guard i < opens.count, i < highs.count, i < lows.count, i < closes.count,
                  let o = opens[i], let h = highs[i], let l = lows[i], let c = closes[i] else { return nil }
            let v = i < volumes.count ? (volumes[i] ?? 0) : 0
            return Bar(time: Date(timeIntervalSince1970: timestamps[i]), open: o, high: h, low: l, close: c, volume: v)
        }
    }
}
