import Foundation

/// SOP 第 11 步：每日早盤推薦【當沖】【短線】各 2～3 檔（全部為純函式）
///
/// 注意：本推薦僅依公開盤後資料計算的技術面篩選，不構成任何投資建議。
enum RecommendationEngine {
    struct Config {
        var dayTradeMinValue: Double = 5e8      // 成交金額 >= 5 億
        var dayTradePercent: ClosedRange<Double> = 2.0...9.3
        var dayTradeMinCloseStrength = 0.6
        var swingMinValue: Double = 3e8
        var swingPercent: ClosedRange<Double> = 0.5...7.0
        var swingMaxExtension = 1.15            // 收盤 / MA20 上限，避免追太高
        var maxPicks = 3
    }

    /// 收盤位置：(收 - 低) / (高 - 低)，1 代表收在最高
    static func closeStrength(_ q: DailyQuote) -> Double {
        q.high > q.low ? (q.close - q.low) / (q.high - q.low) : 0.5
    }

    /// 前 N 名漲幅股中各產業的出現次數
    static func industryHeat(_ snapshot: DailySnapshot, industries: [String: String], top: Int = 50) -> [String: Int] {
        let gainers = snapshot.quotes
            .filter { $0.isCommonStock && $0.lots >= 500 }
            .sorted { $0.changePercent > $1.changePercent }
            .prefix(top)
        return gainers.reduce(into: [:]) { acc, q in acc[industries[q.code] ?? "未分類", default: 0] += 1 }
    }

    static func average(_ values: ArraySlice<Double>) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: 當沖

    static func dayTradePicks(latest: DailySnapshot, previous: DailySnapshot?, industries: [String: String],
                              mood: MoodTone, config: Config = Config()) -> [Recommendation] {
        let prevMap = previous?.quoteMap ?? [:]
        let heat = industryHeat(latest, industries: industries)
        let picks = latest.quotes
            .filter { q in
                q.isCommonStock && q.tradeValue >= config.dayTradeMinValue
                    && config.dayTradePercent.contains(q.changePercent)
                    && closeStrength(q) >= config.dayTradeMinCloseStrength
                    && !PreMarketEngine.isDumped(q)
            }
            .map { q -> Recommendation in
                let volRatio = volumeRatio(q, previous: prevMap[q.code])
                let industry = industries[q.code] ?? "未分類"
                let sectorCount = heat[industry] ?? 0
                let strength = closeStrength(q)
                let volumeScore: Double = min(volRatio, 4) * 10
                let strengthScore: Double = strength * 20 + q.changePercent * 2
                let sectorScore: Double = sectorCount >= 3 ? 10 : 0
                let liquidityScore: Double = log10(max(q.tradeValue / 1e8, 1)) * 5
                let score = volumeScore + strengthScore + sectorScore + liquidityScore
                let reasons = [
                    "昨收 \(q.close.priceString)（\(q.changePercent.pctString)），收在當日高檔（位置 \(Int(strength * 100))%）",
                    String(format: "量比 %.1f 倍，成交 %@", volRatio, q.tradeValue.yiString),
                    sectorCount >= 3 ? "所屬族群「\(industry)」昨日有 \(sectorCount) 檔進漲幅前 50，題材集中" : "產業：\(industry)"
                ]
                let plan = "盯開盤：開高 >3% 標「有人顧」；等 9:15 拉回剩 1–2% 且量縮、不破開盤低點；9:30 長紅量 1.5 倍、三關過才進。"
                return Recommendation(kind: .dayTrade, code: q.code, name: q.name, score: score, reasons: reasons, plan: plan)
            }
            .sorted { $0.score > $1.score }
        let count = mood == .bearish ? min(2, config.maxPicks) : config.maxPicks
        return Array(diversified(picks).prefix(count))
    }

    // MARK: 短線

    /// 短線初選（之後需要日 K 才能精算）
    static func swingPreselect(latest: DailySnapshot, previous: DailySnapshot?, limit: Int = 15,
                               config: Config = Config()) -> [DailyQuote] {
        let prevMap = previous?.quoteMap ?? [:]
        let eligible = latest.quotes.filter { q in
            q.isCommonStock && q.tradeValue >= config.swingMinValue && config.swingPercent.contains(q.changePercent)
        }
        let scored: [(quote: DailyQuote, score: Double)] = eligible.compactMap { q in
            let ratio = volumeRatio(q, previous: prevMap[q.code])
            guard ratio >= 1.2 else { return nil }
            let score: Double = ratio * (1 + q.changePercent / 10)
            return (q, score)
        }
        let sorted = scored.sorted { $0.score > $1.score }
        return sorted.prefix(limit).map { $0.quote }
    }

    /// 量比：今日成交量 / 前一日成交量（無前日資料視為 1）
    static func volumeRatio(_ q: DailyQuote, previous: DailyQuote?) -> Double {
        guard let previous, previous.volume > 0 else { return 1 }
        return q.volume / previous.volume
    }

    /// 依日 K 計算均線多頭排列、突破等條件
    static func swingPicks(candidates: [DailyQuote], dailyBars: [String: [Bar]], industries: [String: String],
                           config: Config = Config()) -> [Recommendation] {
        let picks = candidates.compactMap { q -> Recommendation? in
            guard let bars = dailyBars[q.code], bars.count >= 20 else { return nil }
            let closes = bars.map(\.close)
            let volumes = bars.map(\.volume)
            guard let ma5 = average(closes.suffix(5)), let ma20 = average(closes.suffix(20)),
                  let vol20 = average(volumes.suffix(21).dropLast()) else { return nil }
            let lastClose = closes.last ?? q.close
            guard lastClose > ma5, ma5 > ma20, lastClose / ma20 <= config.swingMaxExtension else { return nil }
            let high20 = bars.suffix(21).dropLast().map(\.high).max() ?? .infinity
            let breakout = lastClose > high20
            let volRatio = vol20 > 0 ? (volumes.last ?? 0) / vol20 : 1
            let breakoutScore: Double = breakout ? 20 : 0
            let volumeScore: Double = min(volRatio, 4) * 8
            let trendScore: Double = (ma5 / ma20 - 1) * 200 + q.changePercent * 2
            let score = breakoutScore + volumeScore + trendScore
            let reasons = [
                "均線多頭排列：收 \(lastClose.priceString) > MA5 \(ma5.priceString) > MA20 \(ma20.priceString)",
                breakout ? "突破近 20 日高點 \(high20.priceString)" : "距 20 日高點 \(high20.priceString) 尚有空間",
                String(format: "量為 20 日均量 %.1f 倍；產業：%@", volRatio, industries[q.code] ?? "未分類")
            ]
            let plan = "拉回 MA5（\(ma5.priceString)）附近量縮承接；收盤跌破 MA20（\(ma20.priceString)）停損。"
            return Recommendation(kind: .swing, code: q.code, name: q.name, score: score, reasons: reasons, plan: plan)
        }
        .sorted { $0.score > $1.score }
        return Array(diversified(picks).prefix(config.maxPicks))
    }

    /// 避免重複代號
    static func diversified(_ picks: [Recommendation]) -> [Recommendation] {
        var seen = Set<String>()
        return picks.filter { seen.insert($0.code).inserted }
    }
}
