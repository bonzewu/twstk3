import SwiftUI

/// SOP 第 8 步：10:00 之後只做兩件事
struct PositionsView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var code = ""
    @State private var side: PositionSide = .long
    @State private var entry = ""
    @State private var stop = ""
    @State private var target = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("⑧ 只做兩件事").font(.title.bold())
                    Spacer()
                    StickyNote(text: "已進場守均價線；沒進場的今天不要進")
                }
                if TaipeiClock.minuteOfDay(store.now) >= TaipeiClock.hm(10, 0) {
                    Label("已過 10:00：沒進場的，今天就不要進了。9:40 之後才表態的，追進去就是幫別人抬轎。",
                          systemImage: "hand.raised.fill").foregroundStyle(.orange)
                }
                Card(title: "今日持倉", systemImage: "briefcase", tint: .green) {
                    if store.positions.isEmpty { Text("今天沒有進場紀錄。").foregroundStyle(.secondary) }
                    ForEach(store.positions) { p in positionRow(p) }
                }
                Card(title: "手動新增持倉", systemImage: "plus.circle", tint: .blue) {
                    HStack {
                        TextField("代號", text: $code).frame(width: 80)
                        Picker("", selection: $side) {
                            ForEach(PositionSide.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .frame(width: 100)
                        TextField("進場價", text: $entry).frame(width: 80)
                        TextField("停損", text: $stop).frame(width: 80)
                        TextField("停利", text: $target).frame(width: 80)
                        Button("新增", action: addManual)
                            .disabled(Double(entry) == nil || Double(stop) == nil || Double(target) == nil || code.isEmpty)
                    }
                    .textFieldStyle(.roundedBorder)
                }
            }
            .padding(20)
        }
        .navigationTitle("持倉管理")
    }

    private func positionRow(_ p: Position) -> some View {
        let last = store.lastPrice(for: p.code)
        let exit = p.exitPrice ?? last
        let pnl = exit.map { (p.side == .long ? $0 - p.entryPrice : p.entryPrice - $0) / p.entryPrice * 100 }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                TagChip(text: p.side.rawValue, color: p.side == .long ? .red : .green)
                Text("\(p.code) \(p.name)").font(.headline)
                Text("進 \(p.entryPrice.priceString)・損 \(p.stopLoss.priceString)・利 \(p.target.priceString)")
                    .font(.callout.monospacedDigit())
                Spacer()
                Text("現價 \(last?.priceString ?? "—")").monospacedDigit()
                PercentText(value: pnl)
                if p.exitPrice == nil {
                    Button("出場") { if let last { store.closePosition(p.id, at: last) } }
                } else {
                    TagChip(text: "已出場 \(p.exitPrice!.priceString)", color: .gray)
                }
                Button(role: .destructive) { store.deletePosition(p.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            if p.exitPrice == nil {
                Text(store.positionAdvice(p)).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func addManual() {
        guard let e = Double(entry), let s = Double(stop), let t = Double(target) else { return }
        store.addPosition(Position(code: code, name: store.name(for: code), side: side, entryPrice: e,
                                   stopLoss: s, target: t, entryTime: Date()))
        code = ""; entry = ""; stop = ""; target = ""
    }
}
