import Foundation

// MARK: - 每日行情

/// 單一個股的每日收盤資料（來源：TWSE MI_INDEX）
struct DailyQuote: Codable, Hashable, Identifiable {
    var id: String { code }
    let code: String
    let name: String
    /// 成交股數（股）
    let volume: Double
    /// 成交金額（元）
    let tradeValue: Double
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    /// 漲跌價差（含正負號）
    let change: Double

    /// 前一日收盤價（由收盤價減漲跌推回）
    var previousClose: Double { close - change }

    /// 漲跌幅（%）
    var changePercent: Double {
        guard previousClose > 0 else { return 0 }
        return change / previousClose * 100
    }

    /// 是否為一般普通股（四碼且非 0 開頭，排除 ETF / 特別股）
    var isCommonStock: Bool {
        code.count == 4 && !code.hasPrefix("0") && code.allSatisfy(\.isNumber)
    }

    /// 成交張數
    var lots: Double { volume / 1000 }
}

/// 某一交易日的全市場快照
struct DailySnapshot: Codable, Hashable {
    /// 交易日（yyyyMMdd）
    let dateKey: String
    let quotes: [DailyQuote]
    /// 大盤成交金額（元）
    let marketTradeValue: Double

    func quote(for code: String) -> DailyQuote? {
        quotes.first { $0.code == code }
    }

    var quoteMap: [String: DailyQuote] {
        Dictionary(quotes.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

// MARK: - 分 K

/// 五分鐘 K 棒（time 為 K 棒起始時間）
struct Bar: Codable, Hashable, Identifiable {
    var id: Date { time }
    let time: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let volume: Double

    var body: Double { abs(close - open) }
    var range: Double { high - low }
    var isRed: Bool { close > open }
    var isBlack: Bool { close < open }
    var midBody: Double { (open + close) / 2 }
}

/// 某檔股票（或指數）跨數個交易日的 5 分 K
struct IntradaySeries: Hashable {
    let symbol: String
    let bars: [Bar]
}

// MARK: - 即時報價

/// 即時報價（來源：TWSE MIS）
struct LiveQuote: Codable, Hashable, Identifiable {
    var id: String { code }
    let code: String
    let name: String
    let last: Double
    let open: Double
    let high: Double
    let low: Double
    let previousClose: Double
    /// 累計成交張數
    let accumulatedLots: Double
    let time: String
    /// 交易所別：tse / otc
    let exchange: String

    var changePercent: Double {
        guard previousClose > 0, last > 0 else { return 0 }
        return (last - previousClose) / previousClose * 100
    }

    var openGapPercent: Double {
        guard previousClose > 0, open > 0 else { return 0 }
        return (open - previousClose) / previousClose * 100
    }
}

// MARK: - 標記

/// 盤前標記（SOP 第 1 步）
enum PreMarketTag: String, Codable, CaseIterable, Hashable {
    case dayTradeCandidate = "隔日沖候選"
    case dumpedYesterday = "昨天有人倒貨"
    case bigPlayerYesterday = "昨天有大人"
}

/// 開盤評分（SOP 第 2 步）
enum OpeningScore: String, Codable, Hashable {
    case guarded = "今天有人顧"
    case mildGapUp = "小幅開高"
    case ignored = "今天沒人理"
}

/// 第一波表現（SOP 第 3 步）
enum FirstWaveTag: String, Codable, Hashable {
    case starred = "★ 衝高量縮，等拉回"
    case watchPullback = "等一下看拉回"
    case noRush = "未衝高"
}

/// K 棒型態
enum CandleType: String, Codable, Hashable {
    case longRed = "長紅"
    case longBlack = "長黑"
    case neutral = "實體短"
}

/// 9:30 五分 K 表態訊號（SOP 第 5 步）
enum Signal930: String, Codable, Hashable {
    case long = "做多訊號"
    case short = "做空訊號"
    case none = "沒有訊號"
    case pending = "尚未表態"
}

/// 拉回量能
enum PullbackVolume: String, Codable, Hashable {
    case shrinking = "量縮（多頭拉回測試）"
    case expanding = "量增（出貨拉回）"
    case unknown = "資料不足"
}

/// 相對大盤強弱
enum RelativeStrength: String, Codable, Hashable {
    case selfStrong = "自己強"
    case followMarket = "跟風漲"
    case unknown = "資料不足"
}

// MARK: - 市場情緒

/// 盤前情緒底色（SOP 第 1 步 8:45）
enum MoodTone: String, Codable, Hashable {
    case bullish = "偏多"
    case neutral = "中性 / 分歧"
    case bearish = "偏空"
}

struct IndexChange: Codable, Hashable, Identifiable {
    var id: String { symbol }
    let symbol: String
    let name: String
    let close: Double
    let changePercent: Double
}

struct MarketMood: Hashable {
    let tone: MoodTone
    let nightFuturesPercent: Double?
    let usIndices: [IndexChange]
    let advice: String
}

// MARK: - 推薦

enum RecommendationKind: String, Codable, Hashable, CaseIterable {
    case dayTrade = "當沖"
    case swing = "短線"
}

struct Recommendation: Codable, Hashable, Identifiable {
    var id: String { "\(kind.rawValue)-\(code)" }
    let kind: RecommendationKind
    let code: String
    let name: String
    let score: Double
    let reasons: [String]
    /// 參考價位說明
    let plan: String
}

// MARK: - 持倉

enum PositionSide: String, Codable, Hashable, CaseIterable {
    case long = "做多"
    case short = "做空"
}

struct Position: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    let code: String
    let name: String
    let side: PositionSide
    let entryPrice: Double
    let stopLoss: Double
    let target: Double
    let entryTime: Date
    var exitPrice: Double?
    var note: String = ""
}

// MARK: - 復盤日誌

/// 收盤後五分鐘復盤（SOP 第 9 步）
struct JournalEntry: Codable, Hashable, Identifiable {
    var id: String { dateKey }
    let dateKey: String
    var pullbackVolumeNote: String = ""
    var bar930Note: String = ""
    var sectorNote: String = ""
    var mistakeToAvoid: String = ""
    var updatedAt: Date = Date()
}
