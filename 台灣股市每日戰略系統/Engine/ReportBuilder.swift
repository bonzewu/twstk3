import Foundation

/// 大盤開盤型態
struct OpeningPattern: Hashable {
    let gapPercent: Double
    let first30Percent: Double
    let label: String
}

/// SOP 第 11 步：每日報告（開盤型態、成交量變化、交易復盤、早盤推薦）
enum ReportBuilder {
    /// 依加權指數 5 分 K 判斷開盤型態（開高/開平/開低 × 走高/震盪/走低）
    static func openingPattern(indexToday: [Bar], indexPrevClose: Double?) -> OpeningPattern? {
        guard let prev = indexPrevClose, prev > 0, let first = indexToday.first else { return nil }
        let first30 = IntradayEngine.bars(indexToday, from: TaipeiClock.hm(9, 0), to: TaipeiClock.hm(9, 30))
        guard let last30 = first30.last else { return nil }
        let gap = (first.open - prev) / prev * 100
        let move = (last30.close - first.open) / first.open * 100
        let gapLabel = gap > 0.3 ? "開高" : (gap < -0.3 ? "開低" : "開平")
        let moveLabel = move > 0.3 ? "走高" : (move < -0.3 ? "走低" : "震盪")
        return OpeningPattern(gapPercent: gap, first30Percent: move, label: gapLabel + moveLabel)
    }

    /// 名單轉文字，空名單顯示「無」
    static func listText(_ names: [String]) -> String {
        names.isEmpty ? "無" : names.joined(separator: "、")
    }

    static func markdown(dateKey: String,
                         mood: MarketMood?,
                         pattern: OpeningPattern?,
                         latest: DailySnapshot?,
                         previous: DailySnapshot?,
                         analyses: [StockAnalysis],
                         sector: SectorReport?,
                         journal: JournalEntry?,
                         dayTrade: [Recommendation],
                         swing: [Recommendation]) -> String {
        var lines: [String] = []
        lines.append("# 台灣股市每日戰略報告 \(TaipeiClock.displayDate(dateKey))")
        lines.append("")
        lines.append("> \(SOPStage.mantraText)")
        lines.append("")

        // 開盤型態
        lines.append("## 一、開盤型態")
        if let mood {
            let night = mood.nightFuturesPercent.map { $0.pctString } ?? "未輸入"
            // 夜盤數字只影響情緒底色，未輸入時輸出與原本相同
            let us = mood.usIndices.map { "\($0.name) \($0.changePercent.pctString)" }.joined(separator: "、")
            lines.append("- 情緒底色：**\(mood.tone.rawValue)**（台指期夜盤 \(night)；\(us.isEmpty ? "美股資料未取得" : us)）")
            lines.append("- \(mood.advice)")
        }
        if let pattern {
            lines.append("- 加權指數：**\(pattern.label)**（開盤 \(pattern.gapPercent.pctString)，前 30 分鐘 \(pattern.first30Percent.pctString)）")
        } else {
            lines.append("- 加權指數開盤型態：尚無 9:00–9:30 資料")
        }
        let scores = Dictionary(grouping: analyses.compactMap(\.openingScore), by: { $0 }).mapValues(\.count)
        if !scores.isEmpty {
            lines.append("- 自選開盤評分：" + [OpeningScore.guarded, .mildGapUp, .ignored]
                .map { "\($0.rawValue) \(scores[$0] ?? 0) 檔" }.joined(separator: "、"))
        }
        lines.append("")

        // 成交量變化
        lines.append("## 二、成交量變化")
        if let latest, let previous, previous.marketTradeValue > 0 {
            let change = (latest.marketTradeValue - previous.marketTradeValue) / previous.marketTradeValue * 100
            lines.append("- 大盤成交金額：\(TaipeiClock.displayDate(latest.dateKey)) \(latest.marketTradeValue.yiString)，較前一日 \(change.pctString)")
        }
        let withRatio = analyses.compactMap { a in a.first30Ratio.map { (a, $0) } }
        if !withRatio.isEmpty {
            let passed = withRatio.filter { $0.1 > 0.4 }
            lines.append("- 觀察名單中前 30 分鐘量 > 昨量 40% 的有 \(passed.count)/\(withRatio.count) 檔：" +
                         listText(passed.map { "\($0.0.name)(\(Int($0.1 * 100))%)" }))
        }
        let shrink = analyses.filter { $0.isPullbackCandidate && $0.pullbackVolume == .shrinking }
        let expand = analyses.filter { $0.isPullbackCandidate && $0.pullbackVolume == .expanding }
        lines.append("- 9:15–9:30 拉回測試：量縮 \(shrink.count) 檔（\(listText(shrink.map(\.name)))）、量增 \(expand.count) 檔（\(listText(expand.map(\.name)))）")
        lines.append("")

        // 交易復盤
        lines.append("## 三、交易復盤")
        let longs = analyses.filter { $0.signal930 == .long }
        let shorts = analyses.filter { $0.signal930 == .short }
        let ready = analyses.filter { if case .entryReady = $0.verdict { return true } else { return false } }
        lines.append("- 9:30 表態：做多 \(longs.count) 檔、做空 \(shorts.count) 檔；三關全過可進場 \(ready.count) 檔（\(listText(ready.map { "\($0.code) \($0.name)" }))）")
        if let sector {
            lines.append("- 族群性：\(sector.isThemeDay ? "有" : "無")。\(sector.advice)")
        }
        if let journal {
            lines.append("- 拉回量判斷：\(journal.pullbackVolumeNote.isEmpty ? "（未填）" : journal.pullbackVolumeNote)")
            lines.append("- 9:30 K 棒：\(journal.bar930Note.isEmpty ? "（未填）" : journal.bar930Note)")
            lines.append("- 族群：\(journal.sectorNote.isEmpty ? "（未填）" : journal.sectorNote)")
            lines.append("- 明天少犯的一個錯：\(journal.mistakeToAvoid.isEmpty ? "（未填）" : journal.mistakeToAvoid)")
        }
        lines.append("")

        // 推薦
        lines.append("## 四、早盤推薦")
        func block(_ title: String, _ recs: [Recommendation]) {
            lines.append("### 【\(title)】")
            if recs.isEmpty { lines.append("- 今日無符合條件標的（寧缺勿濫）") }
            recs.enumerated().forEach { i, r in
                lines.append("\(i + 1). **\(r.code) \(r.name)**")
                r.reasons.forEach { lines.append("   - \($0)") }
                lines.append("   - 計畫：\(r.plan)")
            }
        }
        block("當沖", dayTrade)
        block("短線", swing)
        lines.append("")
        lines.append("*本報告由公開資料以技術規則自動產生，僅供紀律執行與學習參考，不構成投資建議。*")
        return lines.joined(separator: "\n")
    }
}
