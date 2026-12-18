import Foundation

/// 單一交易日的 K 棒
struct SessionBars: Hashable {
    let dateKey: String
    let bars: [Bar]

    var totalVolume: Double { bars.map(\.volume).reduce(0, +) }
    var lastClose: Double? { bars.last?.close }
}

/// 個股盤中結論
enum Verdict: Hashable {
    case removed(String)
    case skipped(String)
    case watching(String)
    case waitingEntry(String)
    case entryReady(String)
    case noNewEntry(String)

    var label: String {
        switch self {
        case .removed: return "刪自選"
        case .skipped: return "跳過"
        case .watching: return "觀察中"
        case .waitingEntry: return "等進場"
        case .entryReady: return "可進場"
        case .noNewEntry: return "不再進場"
        }
    }

    var detail: String {
        switch self {
        case .removed(let s), .skipped(let s), .watching(let s),
             .waitingEntry(let s), .entryReady(let s), .noNewEntry(let s): return s
        }
    }

    /// 排序權重（越小越重要）
    var rank: Int {
        switch self {
        case .entryReady: return 0
        case .waitingEntry: return 1
        case .watching: return 2
        case .noNewEntry: return 3
        case .skipped: return 4
        case .removed: return 5
        }
    }
}

/// 個股盤中分析（SOP 第 2–6 步的完整結果）
struct StockAnalysis: Hashable, Identifiable {
    var id: String { code }
    let code: String
    let name: String
    let industry: String
    let sessionDate: String
    let previousClose: Double
    let todayBars: [Bar]

    // 第 2 步
    let openGapPercent: Double?
    let openingScore: OpeningScore?
    let openLow: Double?
    // 第 3 步
    let firstWave: FirstWaveTag?
    // 第 4 步
    let peakPercent: Double?
    let pullbackPercent: Double?
    let isPullbackCandidate: Bool
    let pullbackVolume: PullbackVolume
    let relativeStrength: RelativeStrength
    let brokeOpenLow: Bool
    let pullbackLow: Double?
    // 第 5 步
    let yesterday930: CandleType?
    let today930: CandleType?
    let bar930: Bar?
    let bar930VolumeVsYesterday: Double?
    let signal930: Signal930
    // 第 6 步
    let first30Volume: Double
    let yesterdayVolume: Double
    let gate1: Bool
    let gate2: Bool
    let gate3: Bool
    let vwap: Double?
    let last: Double?
    let stopLoss: Double?
    let target: Double?

    let verdict: Verdict
    let notes: [String]

    var currentPercent: Double? {
        guard let last, previousClose > 0 else { return nil }
        return (last - previousClose) / previousClose * 100
    }

    var first30Ratio: Double? {
        yesterdayVolume > 0 ? first30Volume / yesterdayVolume : nil
    }

    var gatesPassed: Int { [gate1, gate2, gate3].filter { $0 }.count }
}

/// SOP 第 2–8 步的盤中判斷（全部為純函式）
enum IntradayEngine {
    struct Config {
        var gapUpGuarded = 3.0
        var gapFlat = 0.5
        var pullbackPeakPercent = 4.0
        var pullbackRange: ClosedRange<Double> = 1.0...2.0
        /// 拉回區間的容忍值（避免剛好 2.05% 就被排除）
        var pullbackTolerance = 0.3
        var bar930VolumeMultiple = 1.5
        var first30Ratio = 0.4
        var selfStrongSpread = 1.0
        var selfStrongResilience = 0.6
    }

    // MARK: 工具

    /// 依台北日期切成交易日（舊 → 新）
    static func sessions(_ bars: [Bar]) -> [SessionBars] {
        let grouped = Dictionary(grouping: bars) { TaipeiClock.dateKey($0.time) }
        return grouped.keys.sorted().map { key in
            SessionBars(dateKey: key, bars: grouped[key]!.sorted { $0.time < $1.time })
        }
    }

    static func minute(_ bar: Bar) -> Int { TaipeiClock.minuteOfDay(bar.time) }

    static func bar(at hour: Int, _ min: Int, in bars: [Bar]) -> Bar? {
        let target = TaipeiClock.hm(hour, min)
        return bars.first { minute($0) == target }
    }

    /// 取 [from, to) 區間的 K 棒
    static func bars(_ bars: [Bar], from: Int, to: Int) -> [Bar] {
        bars.filter { (from..<to).contains(minute($0)) }
    }

    /// 只保留已完成的 K 棒（K 棒起始 + 5 分鐘 <= 有效時間）
    static func completed(_ bars: [Bar], effectiveMinute: Int) -> [Bar] {
        bars.filter { minute($0) + 5 <= effectiveMinute }
    }

    /// 成交量加權均價線（VWAP）
    static func vwap(_ bars: [Bar]) -> Double? {
        guard !bars.isEmpty else { return nil }
        let totalVol = bars.map(\.volume).reduce(0, +)
        guard totalVol > 0 else { return bars.map(\.close).reduce(0, +) / Double(bars.count) }
        let pv = bars.map { ($0.high + $0.low + $0.close) / 3 * $0.volume }.reduce(0, +)
        return pv / totalVol
    }

    static func percent(_ price: Double, from base: Double) -> Double {
        base > 0 ? (price - base) / base * 100 : 0
    }

    // MARK: 第 2 步：開盤評分

    static func openingScore(gapPercent: Double, config: Config = Config()) -> OpeningScore {
        if gapPercent > config.gapUpGuarded { return .guarded }
        if gapPercent <= config.gapFlat { return .ignored }
        return .mildGapUp
    }

    // MARK: 第 3 步：第一波

    /// 9:05–9:15 是否衝過開盤那根高點，以及量有沒有跟上
    static func firstWave(today: [Bar]) -> FirstWaveTag? {
        guard let first = bar(at: 9, 0, in: today) else { return nil }
        let wave = bars(today, from: TaipeiClock.hm(9, 5), to: TaipeiClock.hm(9, 15))
        guard wave.count >= 2 else { return nil }
        let rushed = (wave.map(\.high).max() ?? 0) > first.high
        guard rushed else { return .noRush }
        return wave[1].volume >= wave[0].volume ? .watchPullback : .starred
    }

    // MARK: 第 4 步：拉回量能

    /// 找出高點後的拉回 K 棒，判斷量縮或量增
    static func pullbackVolume(_ window: [Bar]) -> (PullbackVolume, peakIndex: Int?, pullbackLow: Double?) {
        guard let peakIndex = window.indices.max(by: { window[$0].high < window[$1].high }) else {
            return (.unknown, nil, nil)
        }
        let pullback = Array(window[(peakIndex + 1)...])
        guard let firstPB = pullback.first, let lastPB = pullback.last else { return (.unknown, peakIndex, nil) }
        // 攻擊量：從開盤到高點那根之間的最大量
        let attackVolume = window[...peakIndex].map(\.volume).max() ?? 0
        let maxPB = pullback.map(\.volume).max() ?? 0
        let low = pullback.map(\.low).min()
        let expanding = maxPB > attackVolume || (pullback.count >= 2 && lastPB.volume > firstPB.volume)
        return (expanding ? .expanding : .shrinking, peakIndex, low)
    }

    /// 自己強 / 跟風漲：大盤下跌的 K 棒中，個股不為所動的比例
    static func relativeStrength(stock: [Bar], index: [Bar], stockPrevClose: Double, indexPrevClose: Double?,
                                 config: Config = Config()) -> RelativeStrength {
        guard let lastStock = stock.last else { return .unknown }
        let stockPct = percent(lastStock.close, from: stockPrevClose)
        guard let indexPrevClose, let lastIndex = index.last(where: { $0.time <= lastStock.time }) else {
            return stockPct >= 3 ? .selfStrong : .unknown
        }
        let indexPct = percent(lastIndex.close, from: indexPrevClose)
        let indexByTime = Dictionary(index.map { ($0.time, $0) }, uniquingKeysWith: { a, _ in a })
        let downPairs = stock.compactMap { s -> (Bar, Bar)? in
            guard let i = indexByTime[s.time], i.close < i.open else { return nil }
            return (s, i)
        }
        let resilience: Double = downPairs.isEmpty ? 1 :
            Double(downPairs.filter { percent($0.0.close, from: $0.0.open) >= -0.2 }.count) / Double(downPairs.count)
        let strong = stockPct - indexPct >= config.selfStrongSpread && resilience >= config.selfStrongResilience
        return strong ? .selfStrong : .followMarket
    }

    // MARK: 主分析

    /// - Parameters:
    ///   - stockBars: 個股多日 5 分 K
    ///   - indexBars: 加權指數多日 5 分 K
    ///   - now: 目前時間（決定哪些階段已發生）
    ///   - livePreviousClose: 若有即時報價提供的昨收，優先使用
    static func analyze(code: String, name: String, industry: String,
                        stockBars: [Bar], indexBars: [Bar], now: Date,
                        livePreviousClose: Double? = nil, config: Config = Config()) -> StockAnalysis? {
        let allSessions = sessions(stockBars)
        guard let todaySession = allSessions.last else { return nil }
        let yesterdaySession = allSessions.dropLast().last
        let previousClose = livePreviousClose.flatMap { $0 > 0 ? $0 : nil } ?? yesterdaySession?.lastClose ?? 0
        guard previousClose > 0 else { return nil }

        let isToday = todaySession.dateKey == TaipeiClock.dateKey(now)
        let effectiveMinute = isToday ? TaipeiClock.minuteOfDay(now) : TaipeiClock.hm(13, 35)
        let today = completed(todaySession.bars, effectiveMinute: effectiveMinute)

        let indexSessions = sessions(indexBars)
        let indexToday = indexSessions.first { $0.dateKey == todaySession.dateKey }?.bars ?? []
        let indexPrevClose = indexSessions.last { $0.dateKey < todaySession.dateKey }?.lastClose

        var notes: [String] = []

        // 第 2 步
        let firstBar = bar(at: 9, 0, in: today)
        let gap = firstBar.map { percent($0.open, from: previousClose) }
        let score = gap.map { openingScore(gapPercent: $0, config: config) }
        let openLow = firstBar?.low

        // 第 3 步
        let wave = firstWave(today: today)

        // 第 4 步：9:00–9:30 視窗
        let morning = bars(today, from: TaipeiClock.hm(9, 0), to: TaipeiClock.hm(9, 30))
        let (pbVolume, peakIndex, pbLow) = pullbackVolume(morning)
        let peakPct = peakIndex.map { percent(morning[$0].high, from: previousClose) }
        let pbPct = morning.last.map { percent($0.close, from: previousClose) }
        let range = (config.pullbackRange.lowerBound - config.pullbackTolerance)...(config.pullbackRange.upperBound + config.pullbackTolerance)
        let isCandidate = (peakPct ?? 0) >= config.pullbackPeakPercent && range.contains(pbPct ?? -99)
        let strength = relativeStrength(stock: morning, index: indexToday, stockPrevClose: previousClose,
                                        indexPrevClose: indexPrevClose, config: config)
        let brokeLow: Bool = {
            guard let openLow else { return false }
            return today.dropFirst().contains { $0.low < openLow }
        }()

        // 第 5 步
        let yesterday930Bar = yesterdaySession.flatMap { bar(at: 9, 30, in: $0.bars) }
        let yType = yesterday930Bar.map { PreMarketEngine.classify($0) }
        let b930 = bar(at: 9, 30, in: today)
        let tType = b930.map { PreMarketEngine.classify($0) }
        let b925 = bar(at: 9, 25, in: today)
        let volVsYesterday: Double? = {
            guard let b930, let y = yesterday930Bar, y.volume > 0 else { return nil }
            return b930.volume / y.volume
        }()
        let signal: Signal930 = {
            guard let b930, let tType else { return .pending }
            let volumeOK = (b925?.volume ?? 0) > 0 && b930.volume >= (b925?.volume ?? 0) * config.bar930VolumeMultiple
            if tType == .longRed && volumeOK { return .long }
            if tType == .longBlack, let openLow, b930.low < openLow { return .short }
            return .none
        }()

        // 第 6 步：三關
        let first30 = bars(today, from: TaipeiClock.hm(9, 0), to: TaipeiClock.hm(9, 30)).map(\.volume).reduce(0, +)
        let yVolume = yesterdaySession?.totalVolume ?? 0
        let lastBar = today.last
        let vw = vwap(today)
        let gate1 = yVolume > 0 && first30 > yVolume * config.first30Ratio
        let gate2 = strength == .selfStrong
        let gate3 = pbVolume == .shrinking && (lastBar.map { $0.close >= (vw ?? .infinity) } ?? false)

        let after935 = today.filter { minute($0) >= TaipeiClock.hm(9, 35) }
        let longHeld = b930.map { b in !after935.isEmpty && after935.allSatisfy { $0.low >= b.low } } ?? false
        let shortHeld = b930.map { b in !after935.isEmpty && after935.allSatisfy { $0.high < b.midBody } } ?? false

        let stop: Double? = signal == .short ? b930?.high : (pbLow ?? openLow)
        let target: Double? = signal == .short ? b930?.low : b930?.high

        // 提醒文字
        if let yType {
            notes.append(PreMarketEngine.yesterday930Advice(yType))
            if yType == .longBlack, (gap ?? 0) > 0 { notes.append("⚠️ 昨天 9:30 長黑且今天開高，留意解套賣壓") }
        }
        if let volVsYesterday { notes.append(String(format: "今天 9:30 量為昨天 9:30 的 %.1f 倍", volVsYesterday)) }
        if signal == .long { notes.append("等 9:35–9:40 拉回不破 9:30 長紅低點 \(b930!.low.priceString) 再進") }
        if signal == .short { notes.append("等反彈無力、彈不回長黑一半 \(b930!.midBody.priceString) 再空") }

        // 結論
        let verdict: Verdict = {
            let minuteNow = effectiveMinute
            if brokeLow && signal != .short { return .removed("破了開盤低點，今天節奏亂了") }
            if pbVolume == .expanding && isCandidate { return .removed("拉回量放大，出貨拉回") }
            if isCandidate && strength == .followMarket { return .removed("跟風漲，不如直接做台指期") }
            if minuteNow < TaipeiClock.hm(9, 35) {
                if minuteNow < TaipeiClock.hm(9, 5) { return .watching("9:05 前不動手，先打分數") }
                if minuteNow < TaipeiClock.hm(9, 15) { return .watching("情緒單時間，不要下單") }
                if minuteNow < TaipeiClock.hm(9, 30) {
                    return isCandidate ? .waitingEntry("拉回測試中，等 9:30 K 棒表態") : .watching("不符合「漲 4% 拉回剩 1–2%」")
                }
                return .watching("等 9:30 K 棒收完")
            }
            if signal == .none { return .skipped("9:30 不表態，今天沒戲") }
            if signal == .long {
                let allGates = gate1 && gate2 && gate3
                if allGates && longHeld {
                    return minuteNow <= TaipeiClock.hm(10, 0)
                        ? .entryReady("三關通過、拉回不破長紅低點、站上均價線")
                        : .noNewEntry("訊號成立但已過 10:00，沒進場的今天不進")
                }
                let failed = [gate1 ? nil : "前 30 分量不足昨量 40%",
                              gate2 ? nil : "非自己強",
                              gate3 ? nil : "拉回量未縮或未站上均價線",
                              longHeld ? nil : "跌破 9:30 長紅低點"].compactMap { $0 }
                return minuteNow <= TaipeiClock.hm(10, 0)
                    ? .waitingEntry("未過：" + failed.joined(separator: "、"))
                    : .noNewEntry("過 10:00 未過三關")
            }
            if signal == .short {
                if shortHeld && minuteNow <= TaipeiClock.hm(10, 0) { return .entryReady("做空：反彈彈不回長黑一半") }
                return minuteNow <= TaipeiClock.hm(10, 0) ? .waitingEntry("等反彈無力") : .noNewEntry("過 10:00 不再進場")
            }
            return .watching("資料不足")
        }()

        return StockAnalysis(
            code: code, name: name, industry: industry, sessionDate: todaySession.dateKey,
            previousClose: previousClose, todayBars: today,
            openGapPercent: gap, openingScore: score, openLow: openLow,
            firstWave: wave,
            peakPercent: peakPct, pullbackPercent: pbPct, isPullbackCandidate: isCandidate,
            pullbackVolume: pbVolume, relativeStrength: strength, brokeOpenLow: brokeLow, pullbackLow: pbLow,
            yesterday930: yType, today930: tType, bar930: b930, bar930VolumeVsYesterday: volVsYesterday,
            signal930: signal,
            first30Volume: first30, yesterdayVolume: yVolume, gate1: gate1, gate2: gate2, gate3: gate3,
            vwap: vw, last: lastBar?.close, stopLoss: stop, target: target,
            verdict: verdict, notes: notes
        )
    }

    // MARK: 第 8 步：持倉管理

    /// 依均價線、停損、停利判斷持倉動作
    static func positionAdvice(_ position: Position, last: Double, vwap: Double?, recentBars: [Bar]) -> String {
        let avgVol = recentBars.isEmpty ? 0 : recentBars.map(\.volume).reduce(0, +) / Double(recentBars.count)
        let lastVol = recentBars.last?.volume ?? 0
        let volumeUp = avgVol > 0 && lastVol > avgVol
        switch position.side {
        case .long:
            if last <= position.stopLoss { return "🛑 跌破拉回低點 \(position.stopLoss.priceString)，停損出場，不要凹" }
            if let vwap, last < vwap, volumeUp { return "🚪 跌破均價線且量放大，出場" }
            if last >= position.target { return "✅ 已過 9:30 高點 \(position.target.priceString)，續抱，守均價線" }
            return "🛡 守均價線\(vwap.map { " \($0.priceString)" } ?? "")：站穩就抱；未過 9:30 高點可先出一半"
        case .short:
            if last >= position.stopLoss { return "🛑 突破停損 \(position.stopLoss.priceString)，回補出場" }
            if let vwap, last > vwap, volumeUp { return "🚪 站上均價線且量放大，回補" }
            if last <= position.target { return "✅ 已破 9:30 低點 \(position.target.priceString)，續抱空單" }
            return "🛡 守均價線\(vwap.map { " \($0.priceString)" } ?? "")，彈不上去就續抱"
        }
    }
}
