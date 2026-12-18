import SwiftUI

/// SOP 第 7 步：看族群，決定抱還是跑
struct SectorView: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("⑦ 看族群，決定這筆要抱還是要跑").font(.title.bold())
                    Spacer()
                    StickyNote(text: SOPStage.sector.note)
                }
                scanStatus
                if let report = store.sectorReport {
                    Card(title: report.isThemeDay ? "族群效應：有主流題材" : "散戶盤：沒有族群性",
                         systemImage: report.isThemeDay ? "flame" : "aqi.low",
                         tint: report.isThemeDay ? .red : .gray) {
                        Text(report.advice)
                    }
                    Card(title: "族群分布（漲幅前 20 名）", systemImage: "square.grid.3x3", tint: .pink) {
                        ForEach(report.groups) { g in
                            HStack(alignment: .top) {
                                Text(g.industry).font(.headline).frame(width: 100, alignment: .leading)
                                Text("\(g.count) 檔").frame(width: 50)
                                Text(g.members.map { "\($0.name) \($0.changePercent.pctString)" }.joined(separator: "、"))
                                    .font(.callout).foregroundStyle(.secondary)
                                Spacer()
                            }
                        }
                    }
                    Card(title: "漲幅前 20 名", systemImage: "arrow.up.right", tint: .red) {
                        ForEach(Array(report.topGainers.enumerated()), id: \.element.id) { i, q in
                            HStack {
                                Text("\(i + 1)").frame(width: 24)
                                Text("\(q.code) \(q.name)").frame(width: 150, alignment: .leading)
                                Text(q.exchange == "otc" ? "上櫃" : "上市").font(.caption2)
                                    .foregroundStyle(q.exchange == "otc" ? Color.purple : Color.secondary)
                                    .frame(width: 32)
                                Text(store.industries[q.code] ?? "未分類").font(.caption).frame(width: 90, alignment: .leading)
                                Text(q.last.priceString).monospacedDigit().frame(width: 70, alignment: .trailing)
                                PercentText(value: q.changePercent).frame(width: 80, alignment: .trailing)
                                Text(q.accumulatedLots.lotsString).font(.caption).frame(width: 80, alignment: .trailing)
                                Spacer()
                            }
                        }
                    }
                    Text("排名條件：當日累計成交 ≥ 300 張的普通股（排除 ETF、冷門股）。本次取得即時報價：上市 \(report.scannedTSE) 檔、上櫃 \(report.scannedOTC) 檔。")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    EmptyHint(text: "尚無即時報價")
                }
            }
            .padding(20)
        }
        .navigationTitle("族群分析")
    }

    /// 全市場掃描狀態
    private var scanStatus: some View {
        let universe = store.marketUniverse
        return HStack(spacing: 8) {
            if store.isScanningMarket {
                ProgressView().controlSize(.small)
                Text("全市場掃描中（上市 \(universe.tse.count)＋上櫃 \(universe.otc.count) 檔，約 1 分鐘）…")
            } else if let t = store.lastMarketScan {
                Image(systemName: "checkmark.circle").foregroundStyle(.green)
                Text("全市場掃描：上市 \(universe.tse.count)＋上櫃 \(universe.otc.count) 檔，\(TaipeiClock.timeString(t)) 更新；盤中約每 3 分鐘自動重掃")
            } else {
                Image(systemName: "clock").foregroundStyle(.secondary)
                Text("尚未完成全市場掃描，暫以自選與熱門股計算")
            }
            Spacer()
            Button("立即重掃") { Task { await store.scanFullMarket() } }
                .disabled(store.isScanningMarket)
        }
        .font(.callout)
    }
}
