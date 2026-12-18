import SwiftUI

/// SOP 第 9 步：收盤後五分鐘復盤
struct ReviewView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var entry = JournalEntry(dateKey: TaipeiClock.dateKey(Date()))
    @State private var savedAt: Date?
    @State private var secondsLeft = 300
    @State private var timerRunning = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("⑨ 五分鐘復盤，不要超過五分鐘").font(.title.bold())
                    Spacer()
                    countdown
                }
                Card(title: "系統自動摘要", systemImage: "wand.and.stars", tint: .indigo) {
                    ForEach(autoSummary, id: \.self) { Text("• \($0)").font(.callout) }
                }
                question("1. 今天 9:15–9:30 的拉回，量是縮還是增？跟盤中判斷一不一樣？看錯是看錯量還是看錯族群？",
                         text: $entry.pullbackVolumeNote)
                question("2. 9:30 那根五分 K，你是等拉回才進，還是看到長紅就追？兩種結果各怎樣？",
                         text: $entry.bar930Note)
                question("3. 今天漲幅前 20 名有沒有族群性？你進的那檔是不是族群裡的？是因為漲最多，還是過了三關？",
                         text: $entry.sectorNote)
                question("明天要少犯的一個錯", text: $entry.mistakeToAvoid)
                HStack {
                    Button("儲存復盤") {
                        store.saveJournal(entry)
                        savedAt = Date()
                    }
                    .keyboardShortcut("s", modifiers: .command)
                    if let savedAt { Text("已儲存 \(TaipeiClock.timeString(savedAt))").foregroundStyle(.secondary) }
                    Spacer()
                    Text("寫完就關電腦。復盤是為了明天少犯一個錯，不是為了今天找藉口。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                historyList
            }
            .padding(20)
        }
        .navigationTitle("收盤復盤")
        .onAppear { entry = store.journalEntry(for: store.todayKey) }
        .onReceive(ticker) { _ in
            guard timerRunning, secondsLeft > 0 else { return }
            secondsLeft -= 1
            if secondsLeft == 0 { timerRunning = false }
        }
    }

    private var countdown: some View {
        HStack {
            Text(String(format: "%d:%02d", secondsLeft / 60, secondsLeft % 60))
                .font(.title2.monospacedDigit())
                .foregroundStyle(secondsLeft == 0 ? .red : .primary)
            Button(timerRunning ? "暫停" : "開始計時") { timerRunning.toggle() }
            Button("重設") { secondsLeft = 300; timerRunning = false }
        }
    }

    private var autoSummary: [String] {
        let a = store.analyses
        let shrink = a.filter { $0.isPullbackCandidate && $0.pullbackVolume == .shrinking }.map(\.name)
        let expand = a.filter { $0.isPullbackCandidate && $0.pullbackVolume == .expanding }.map(\.name)
        let longs = a.filter { $0.signal930 == .long }.map(\.name)
        let theme = store.sectorReport.map { $0.isThemeDay ? "有族群性：\($0.mainThemes.map(\.industry).joined(separator: "、"))" : "沒有族群性（散戶盤）" } ?? "無資料"
        return [
            "拉回量縮：\(shrink.isEmpty ? "無" : shrink.joined(separator: "、"))；拉回量增：\(expand.isEmpty ? "無" : expand.joined(separator: "、"))",
            "9:30 長紅帶量（做多訊號）：\(longs.isEmpty ? "無" : longs.joined(separator: "、"))",
            "族群：\(theme)",
            "今日持倉 \(store.positions.count) 筆"
        ]
    }

    private func question(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 60)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
    }

    private var historyList: some View {
        Card(title: "過往復盤", systemImage: "clock.arrow.circlepath", tint: .gray) {
            let entries = store.journal.values.sorted { $0.dateKey > $1.dateKey }
            if entries.isEmpty { Text("尚無紀錄").foregroundStyle(.secondary) }
            ForEach(entries) { e in
                DisclosureGroup(TaipeiClock.displayDate(e.dateKey)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("拉回量：\(e.pullbackVolumeNote)")
                        Text("9:30 K：\(e.bar930Note)")
                        Text("族群：\(e.sectorNote)")
                        Text("少犯的錯：\(e.mistakeToAvoid)")
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
