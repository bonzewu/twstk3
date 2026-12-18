import Foundation

/// 族群統計
struct SectorGroup: Hashable, Identifiable {
    var id: String { industry }
    let industry: String
    let members: [LiveQuote]
    var count: Int { members.count }
    var limitUpCount: Int { members.filter { $0.changePercent >= 9.4 }.count }
}

/// SOP 第 7 步：族群分析結果
struct SectorReport: Hashable {
    let topGainers: [LiveQuote]
    let groups: [SectorGroup]
    let isThemeDay: Bool
    let advice: String
    /// 本次參與排名的檔數（上市、上櫃）
    var scannedTSE: Int = 0
    var scannedOTC: Int = 0

    var mainThemes: [SectorGroup] { groups.filter { $0.count >= 3 } }
}

enum SectorEngine {
    /// 掃描漲幅前 N 名並依產業分組
    static func analyze(quotes: [LiveQuote], industries: [String: String], top: Int = 20,
                        minLots: Double = 300) -> SectorReport {
        let gainers = quotes
            .filter { $0.accumulatedLots >= minLots && $0.previousClose > 0 && $0.last > 0 }
            .sorted { $0.changePercent > $1.changePercent }
            .prefix(top)
            .map { $0 }
        let grouped = Dictionary(grouping: gainers) { industries[$0.code] ?? "未分類" }
        let groups = grouped
            .map { SectorGroup(industry: $0.key, members: $0.value) }
            .sorted { ($0.count, $0.limitUpCount) > ($1.count, $1.limitUpCount) }
        let isTheme = isThemeDay(groups: groups, total: gainers.count)
        let advice: String
        if gainers.isEmpty {
            advice = "尚無盤中資料。"
        } else if isTheme {
            let names = groups.filter { $0.count >= 3 }.map(\.industry).joined(separator: "、")
            advice = "族群效應：\(names) 集中上攻，有主流題材。進場的若屬此族群可抱到 10:30 甚至尾盤，拉回不破均價線就不出。"
        } else {
            advice = "漲幅板東一檔西一檔，沒有族群性：散戶盤，行情走不遠，有賺就跑，不要貪。"
        }
        return SectorReport(topGainers: gainers, groups: groups, isThemeDay: isTheme, advice: advice,
                            scannedTSE: quotes.filter { $0.exchange != "otc" }.count,
                            scannedOTC: quotes.filter { $0.exchange == "otc" }.count)
    }

    /// 合併全市場掃描與即時報價：同一檔取成交時間較新的那筆（純函式）
    static func merge(market: [String: LiveQuote], live: [String: LiveQuote]) -> [String: LiveQuote] {
        market.merging(live) { scanned, fresh in fresh.time >= scanned.time ? fresh : scanned }
    }

    /// 同一族群佔前 20 名 3 檔以上，且合計佔比 >= 15% 視為族群盤
    static func isThemeDay(groups: [SectorGroup], total: Int) -> Bool {
        guard total > 0, let top = groups.first(where: { $0.industry != "未分類" }) else { return false }
        return top.count >= 3 && Double(top.count) / Double(total) >= 0.15
    }
}
