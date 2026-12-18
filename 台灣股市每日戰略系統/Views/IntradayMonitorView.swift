import SwiftUI
import Charts

/// SOP 第 2–6 步：盤中監控清單 + 個股詳細
struct IntradayMonitorView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var selected: String?

    var body: some View {
        HSplitView {
            List(store.analyses, selection: $selected) { a in
                AnalysisRow(analysis: a).tag(a.code)
            }
            .frame(minWidth: 380, idealWidth: 430)
            .overlay {
                if store.analyses.isEmpty {
                    EmptyHint(text: store.isLoadingIntraday ? "抓取 5 分 K 中…" : "尚無盤中資料，請按重新整理",
                              systemImage: "chart.xyaxis.line")
                }
            }

            Group {
                if let code = selected ?? store.analyses.first?.code, let a = store.analysis(for: code) {
                    StockDetailView(analysis: a)
                } else {
                    EmptyHint(text: "選擇左側股票查看 SOP 判斷")
                }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("盤中監控")
    }
}

struct AnalysisRow: View {
    let analysis: StockAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(analysis.code) \(analysis.name)").font(.headline)
                Spacer()
                PercentText(value: analysis.currentPercent)
                TagChip(text: analysis.verdict.label, color: analysis.verdict.color)
            }
            HStack(spacing: 6) {
                if let s = analysis.openingScore {
                    TagChip(text: s.rawValue, color: s == .guarded ? .red : .gray)
                }
                if let w = analysis.firstWave, w != .noRush { TagChip(text: w.rawValue, color: .orange) }
                if analysis.isPullbackCandidate { TagChip(text: "拉回測試", color: .purple) }
                if analysis.signal930 != .pending { TagChip(text: analysis.signal930.rawValue, color: .teal) }
            }
            Text(analysis.verdict.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

/// 個股 SOP 詳細判斷
struct StockDetailView: View {
    @EnvironmentObject private var store: StrategyStore
    let analysis: StockAnalysis

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(analysis.code) \(analysis.name)").font(.title.bold())
                    Text(analysis.industry).foregroundStyle(.secondary)
                    Spacer()
                    if let last = analysis.last { Text(last.priceString).font(.title2.monospacedDigit()) }
                    PercentText(value: analysis.currentPercent, font: .title2.monospacedDigit())
                }
                HStack {
                    TagChip(text: analysis.verdict.label, color: analysis.verdict.color)
                    Text(analysis.verdict.detail)
                    Spacer()
                    Text("交易日 \(TaipeiClock.displayDate(analysis.sessionDate))").font(.caption).foregroundStyle(.secondary)
                }

                IntradayChart(analysis: analysis)
                    .frame(height: 260)

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    stepRow("② 開盤", analysis.openGapPercent.map { "開盤 \($0.pctString)・\(analysis.openingScore?.rawValue ?? "")" } ?? "未開盤")
                    stepRow("③ 第一波", analysis.firstWave?.rawValue ?? "資料不足")
                    stepRow("④ 拉回測試", pullbackText)
                    stepRow("④ 拉回量", analysis.pullbackVolume.rawValue)
                    stepRow("④ 相對大盤", analysis.relativeStrength.rawValue)
                    stepRow("④ 開盤低點", analysis.openLow.map { "\($0.priceString)\(analysis.brokeOpenLow ? "（已跌破 ❌）" : "（守住 ✅）")" } ?? "—")
                    stepRow("⑤ 9:30 K 棒", bar930Text)
                    stepRow("均價線", analysis.vwap.map { $0.priceString } ?? "—")
                }

                Card(title: "⑥ 進場前三關", systemImage: "checkmark.shield", tint: .mint) {
                    GateBadge(title: String(format: "第一關：前 30 分鐘量 %@ 昨量 40%%（%.0f%%）",
                                            analysis.gate1 ? ">" : "≤", (analysis.first30Ratio ?? 0) * 100),
                              passed: analysis.gate1)
                    GateBadge(title: "第二關：\(analysis.relativeStrength.rawValue)", passed: analysis.gate2)
                    GateBadge(title: "第三關：拉回量縮並站上均價線", passed: analysis.gate3)
                    HStack {
                        Text("停損：\(analysis.stopLoss?.priceString ?? "—")（這波拉回低點）")
                        Spacer()
                        Text("停利：\(analysis.target?.priceString ?? "—")（9:30 那根高點，過了就抱，沒過出一半）")
                    }
                    .font(.callout)
                    HStack {
                        Button("記錄做多進場") { store.openPosition(from: analysis, side: .long) }
                        Button("記錄做空進場") { store.openPosition(from: analysis, side: .short) }
                        Spacer()
                        if store.watchlist.contains(analysis.code) {
                            Button("刪自選", role: .destructive) { store.removeFromWatchlist(analysis.code) }
                        }
                    }
                }

                if !analysis.notes.isEmpty {
                    Card(title: "提醒", systemImage: "lightbulb", tint: .orange) {
                        ForEach(analysis.notes, id: \.self) { Text("• \($0)").font(.callout) }
                    }
                }
            }
            .padding(16)
        }
    }

    private var pullbackText: String {
        let peak = analysis.peakPercent.map { "最高 \($0.pctString)" } ?? "—"
        let now = analysis.pullbackPercent.map { "9:30 前收 \($0.pctString)" } ?? ""
        return "\(peak)・\(now)・\(analysis.isPullbackCandidate ? "符合「漲 4% 拉回剩 1–2%」" : "不符合")"
    }

    private var bar930Text: String {
        guard let t = analysis.today930 else { return "尚未收完" }
        let vol = analysis.bar930VolumeVsYesterday.map { String(format: "・量為昨天 9:30 的 %.1f 倍", $0) } ?? ""
        return "\(t.rawValue)・\(analysis.signal930.rawValue)\(vol)"
    }

    private func stepRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).font(.callout.bold()).foregroundStyle(.secondary)
            Text(value).font(.callout)
        }
    }
}

/// 5 分 K 蠟燭圖 + 均價線 + 開盤低點
struct IntradayChart: View {
    let analysis: StockAnalysis

    var body: some View {
        let bars = analysis.todayBars
        let vwapLine = bars.indices.map { i in (bars[i].time, IntradayEngine.vwap(Array(bars[...i])) ?? bars[i].close) }
        let lows = bars.map(\.low) + [analysis.openLow ?? .infinity]
        let minY = (lows.min() ?? 0) * 0.998
        let maxY = (bars.map(\.high).max() ?? 1) * 1.002

        return Chart {
            ForEach(bars) { bar in
                RuleMark(x: .value("時間", bar.time), yStart: .value("低", bar.low), yEnd: .value("高", bar.high))
                    .foregroundStyle(bar.isBlack ? Color.green : Color.red)
                RectangleMark(x: .value("時間", bar.time),
                              yStart: .value("開", bar.open), yEnd: .value("收", bar.close == bar.open ? bar.open + 0.0001 : bar.close),
                              width: 6)
                    .foregroundStyle(bar.isBlack ? Color.green : Color.red)
                    .opacity(analysis.bar930?.time == bar.time ? 1 : 0.75)
            }
            ForEach(vwapLine, id: \.0) { point in
                LineMark(x: .value("時間", point.0), y: .value("均價", point.1))
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if let openLow = analysis.openLow {
                RuleMark(y: .value("開盤低點", openLow))
                    .foregroundStyle(.purple.opacity(0.7))
                    .annotation(position: .bottom, alignment: .leading) {
                        Text("開盤低點 \(openLow.priceString)").font(.caption2).foregroundStyle(.purple)
                    }
            }
            RuleMark(y: .value("昨收", analysis.previousClose))
                .foregroundStyle(.gray.opacity(0.5))
        }
        .chartYScale(domain: minY...maxY)
        .chartXAxis {
            AxisMarks(values: .stride(by: .minute, count: 30)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let d = value.as(Date.self) { Text(TaipeiClock.timeString(d)) }
                }
            }
        }
        .overlay {
            if bars.isEmpty { EmptyHint(text: "尚無今日 K 棒") }
        }
    }
}
