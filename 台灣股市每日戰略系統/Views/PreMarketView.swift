import SwiftUI

/// SOP 第 1 步：盤前標記（昨天漲幅前 20 名 + 情緒底色 + 昨天 9:30 K 棒）
struct PreMarketView: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("① 先標記，不要先預測").font(.title.bold())
                    Spacer()
                    StickyNote(text: SOPStage.premarket.note)
                }
                MoodCard()
                Card(title: "8:30 昨天漲幅前 20 名（\(store.latest.map { TaipeiClock.displayDate($0.dateKey) } ?? "—")）",
                     systemImage: "list.number", tint: .blue) {
                    if store.preMarketItems.isEmpty {
                        EmptyHint(text: store.isLoadingDaily ? "載入盤後資料中…" : "尚無資料，請按重新整理")
                    } else {
                        header
                        ForEach(store.preMarketItems) { item in row(item) }
                    }
                }
                Card(title: "8:50 昨天 9:30 那根五分 K", systemImage: "chart.bar", tint: .teal) {
                    let items = store.analyses.filter { $0.yesterday930 != nil }
                    if items.isEmpty { Text("等待 5 分 K 資料…").foregroundStyle(.secondary) }
                    ForEach(items) { a in
                        HStack {
                            Text("\(a.code) \(a.name)").frame(width: 140, alignment: .leading)
                            TagChip(text: a.yesterday930?.rawValue ?? "—",
                                    color: a.yesterday930 == .longRed ? .red : (a.yesterday930 == .longBlack ? .green : .gray))
                            Text(PreMarketEngine.yesterday930Advice(a.yesterday930 ?? .neutral))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("盤前標記")
    }

    private var header: some View {
        HStack {
            Text("代號 名稱").frame(width: 150, alignment: .leading)
            Text("產業").frame(width: 80, alignment: .leading)
            Text("收盤").frame(width: 70, alignment: .trailing)
            Text("漲幅").frame(width: 80, alignment: .trailing)
            Text("量比").frame(width: 60, alignment: .trailing)
            Text("標記")
            Spacer()
        }
        .font(.caption.bold()).foregroundStyle(.secondary)
    }

    private func row(_ item: PreMarketItem) -> some View {
        HStack {
            Text("\(item.quote.code) \(item.quote.name)").frame(width: 150, alignment: .leading)
            Text(item.industry).font(.caption).frame(width: 80, alignment: .leading)
            Text(item.quote.close.priceString).monospacedDigit().frame(width: 70, alignment: .trailing)
            PercentText(value: item.quote.changePercent).frame(width: 80, alignment: .trailing)
            Text(item.volumeRatio.map { String(format: "%.1fx", $0) } ?? "—")
                .monospacedDigit().frame(width: 60, alignment: .trailing)
            HStack(spacing: 4) {
                ForEach(item.tags, id: \.self) { TagChip(text: $0.rawValue, color: $0.color) }
            }
            Spacer()
        }
    }
}
