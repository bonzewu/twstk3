import Foundation

/// 盤前標記結果
struct PreMarketItem: Hashable, Identifiable {
    var id: String { quote.code }
    let quote: DailyQuote
    let previousVolume: Double?
    let tags: [PreMarketTag]
    let industry: String

    var volumeRatio: Double? {
        guard let previousVolume, previousVolume > 0 else { return nil }
        return quote.volume / previousVolume
    }
}

/// SOP 第 1 步：盤前標記（全部為純函式）
enum PreMarketEngine {
    /// 參數（集中管理門檻值，方便調整與測試）
    struct Config {
        var topCount = 20
        /// 最少成交張數，排除冷門股
        var minLots: Double = 500
        /// 視為漲停的漲幅門檻
        var limitUpPercent = 9.4
        var dumpMinPercent = 5.0
        /// 上影線佔振幅的比例
        var upperShadowRatio = 0.3
        /// 上影線佔昨收的比例
        var upperShadowPercent = 1.0
        var bigPlayerVolumeMultiple = 2.0
    }

    /// 漲幅前 N 名（只取一般普通股）
    static func topGainers(_ snapshot: DailySnapshot, config: Config = Config()) -> [DailyQuote] {
        snapshot.quotes
            .filter { $0.isCommonStock && $0.lots >= config.minLots && $0.previousClose > 0 }
            .sorted { $0.changePercent > $1.changePercent }
            .prefix(config.topCount)
            .map { $0 }
    }

    /// 是否漲停（收盤在最高且漲幅達門檻）
    static func isLimitUp(_ q: DailyQuote, config: Config = Config()) -> Bool {
        q.changePercent >= config.limitUpPercent && q.close >= q.high
    }

    /// 上影線長度
    static func upperShadow(_ q: DailyQuote) -> Double {
        q.high - max(q.open, q.close)
    }

    /// 漲 5% 以上但留上影線 → 昨天有人倒貨
    static func isDumped(_ q: DailyQuote, config: Config = Config()) -> Bool {
        guard q.changePercent >= config.dumpMinPercent, q.high > q.low, q.previousClose > 0 else { return false }
        let shadow = upperShadow(q)
        let ratioOfRange = shadow / (q.high - q.low)
        let pctOfPrice = shadow / q.previousClose * 100
        return ratioOfRange >= config.upperShadowRatio && pctOfPrice >= config.upperShadowPercent
    }

    /// 成交量比前一天多一倍以上 → 昨天有大人
    static func isBigPlayer(_ q: DailyQuote, previousVolume: Double?, config: Config = Config()) -> Bool {
        guard let previousVolume, previousVolume > 0 else { return false }
        return q.volume >= previousVolume * config.bigPlayerVolumeMultiple
    }

    static func tags(for q: DailyQuote, previousVolume: Double?, config: Config = Config()) -> [PreMarketTag] {
        [
            isLimitUp(q, config: config) ? PreMarketTag.dayTradeCandidate : nil,
            isDumped(q, config: config) ? PreMarketTag.dumpedYesterday : nil,
            isBigPlayer(q, previousVolume: previousVolume, config: config) ? PreMarketTag.bigPlayerYesterday : nil
        ].compactMap { $0 }
    }

    /// 掃描昨日漲幅前 20 名並標記
    static func scan(latest: DailySnapshot, previous: DailySnapshot?, industries: [String: String],
                     config: Config = Config()) -> [PreMarketItem] {
        let prevMap = previous?.quoteMap ?? [:]
        return topGainers(latest, config: config).map { q in
            let prevVol = prevMap[q.code]?.volume
            return PreMarketItem(quote: q, previousVolume: prevVol,
                                 tags: tags(for: q, previousVolume: prevVol, config: config),
                                 industry: industries[q.code] ?? "未分類")
        }
    }

    // MARK: 第 0 步：台指期夜盤

    /// 將使用者輸入的夜盤數字換算成漲跌幅（純函式）
    /// - Parameters:
    ///   - text: 輸入文字，可含 %、千分位逗號、正負號
    ///   - mode: 漲跌幅 / 漲跌點數 / 夜盤收盤點位
    ///   - referenceText: 日盤收盤點位（點數、點位模式必填）
    static func nightFuturesPercent(text: String, mode: NightFuturesMode,
                                    referenceText: String) -> Result<(value: Double, reference: Double?, percent: Double), NightFuturesError> {
        func number(_ raw: String) -> Double? {
            let cleaned = raw.replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "＋", with: "+")
                .replacingOccurrences(of: "－", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(cleaned)
        }
        guard let value = number(text) else { return .failure(.notANumber) }
        let reference = number(referenceText)
        if mode.needsReference && (reference ?? 0) <= 0 { return .failure(.missingReference) }

        let percent: Double
        switch mode {
        case .percent: percent = value
        case .points: percent = value / reference! * 100
        case .close: percent = (value - reference!) / reference! * 100
        }
        guard abs(percent) <= 10 else { return .failure(.outOfRange(percent)) }
        return .success((value, mode.needsReference ? reference : nil, percent))
    }

    // MARK: 8:45 情緒底色

    /// 依台指期夜盤與美股判斷今天開盤情緒底色
    static func mood(nightFuturesPercent: Double?, usIndices: [IndexChange]) -> MarketMood {
        let usAvg = usIndices.isEmpty ? nil : usIndices.map(\.changePercent).reduce(0, +) / Double(usIndices.count)
        let signals = [nightFuturesPercent, usAvg].compactMap { $0 }
        let tone: MoodTone = {
            guard !signals.isEmpty else { return .neutral }
            if signals.allSatisfy({ $0 <= -0.5 }) { return .bearish }
            if signals.allSatisfy({ $0 >= 0.5 }) { return .bullish }
            return .neutral
        }()
        let advice: String = {
            switch tone {
            case .bearish: return "夜盤大跌、美股也跌：今天開盤的拉回測試會更兇，子彈留多一點，第一波不要急著進。"
            case .bullish: return "夜盤與美股同步走強：開盤情緒偏樂觀，但仍要等 9:15 拉回量與 9:30 表態，不追第一波。"
            case .neutral: return "訊號分歧或平淡：照表操課，量能與族群性比方向更重要。"
            }
        }()
        return MarketMood(tone: tone, nightFuturesPercent: nightFuturesPercent, usIndices: usIndices, advice: advice)
    }

    // MARK: 8:50 昨天 9:30 K 棒

    /// K 棒型態分類：實體佔振幅 60% 以上且實體佔開盤價 0.8% 以上視為長紅 / 長黑
    static func classify(_ bar: Bar, minBodyRatio: Double = 0.6, minBodyPercent: Double = 0.8) -> CandleType {
        guard bar.range > 0, bar.open > 0 else { return .neutral }
        let bodyRatio = bar.body / bar.range
        let bodyPercent = bar.body / bar.open * 100
        guard bodyRatio >= minBodyRatio, bodyPercent >= minBodyPercent else { return .neutral }
        return bar.isRed ? .longRed : (bar.isBlack ? .longBlack : .neutral)
    }

    /// 對昨天 9:30 K 棒給出今日提醒
    static func yesterday930Advice(_ type: CandleType) -> String {
        switch type {
        case .longRed: return "昨天 9:30 長紅：今天 9:30 那根要拿來比對，量有沒有比昨天大？"
        case .longBlack: return "昨天 9:30 長黑：今天若開高要特別小心，昨天套在上面的人可能解套賣壓。"
        case .neutral: return "昨天 9:30 實體短：沒有明確表態，今天以當日訊號為主。"
        }
    }
}
