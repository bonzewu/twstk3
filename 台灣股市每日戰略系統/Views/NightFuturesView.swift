import SwiftUI

/// SOP 第 0 步：手動輸入台指期夜盤，按「執行」後連動更新
struct NightFuturesView: View {
    @EnvironmentObject private var store: StrategyStore
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("⓪ 輸入台指期夜盤").font(.title.bold())
                    Spacer()
                    StickyNote(text: SOPStage.nightFutures.note)
                }
                inputCard
                resultCard
                RecommendationList(title: "【當沖】早盤推薦（連動結果）", picks: store.dayTradePicks, tint: .red)
            }
            .padding(20)
        }
        .navigationTitle("台指期夜盤")
        .onAppear { prefillReference() }
    }

    // MARK: 輸入區

    private var inputCard: some View {
        Card(title: "台指期夜盤數字", systemImage: "moon.stars", tint: .indigo) {
            Picker("輸入方式", selection: $store.nightFuturesMode) {
                ForEach(NightFuturesMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 420)
            .onChange(of: store.nightFuturesMode) { _ in prefillReference() }

            HStack(spacing: 12) {
                Text(store.nightFuturesMode.rawValue).frame(width: 100, alignment: .leading)
                TextField(store.nightFuturesMode.placeholder, text: $store.nightFuturesDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .focused($focused)
                    .onSubmit { store.applyNightFutures() }
                    .accessibilityIdentifier("nightFuturesInput")
            }

            if store.nightFuturesMode.needsReference {
                HStack(spacing: 12) {
                    Text("日盤收盤基準").frame(width: 100, alignment: .leading)
                    TextField("例：23130", text: $store.nightFuturesReferenceDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                    if let suggested = store.suggestedNightFuturesReference {
                        Button("帶入加權指數收盤 \(String(format: "%.0f", suggested))") {
                            store.nightFuturesReferenceDraft = String(format: "%.0f", suggested)
                        }
                        .buttonStyle(.link)
                    }
                }
                Text("用來把點數／點位換算成漲跌幅。預設帶入加權指數最近一日收盤，若有台指期日盤收盤價請改填。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    focused = false
                    store.applyNightFutures()
                } label: {
                    Label("執行", systemImage: "play.fill").frame(minWidth: 80)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command])
                .accessibilityIdentifier("nightFuturesExecute")

                Button("清除") { store.clearNightFutures() }
                    .disabled(store.appliedNightFutures == nil && store.nightFuturesDraft.isEmpty)

                if let status = store.nightFuturesStatus {
                    Text(status).font(.callout)
                        .foregroundStyle(status.hasPrefix("❌") ? Color.red : Color.secondary)
                }
            }
            Text("輸入完按「執行」才會生效；沒有輸入就執行，會維持原本的輸出（只參考美股）。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: 連動結果

    private var resultCard: some View {
        let mood = store.mood
        return Card(title: "連動結果", systemImage: "arrow.triangle.branch",
                    tint: mood.tone == .bearish ? .green : (mood.tone == .bullish ? .red : .gray)) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("台指期夜盤").foregroundStyle(.secondary)
                    if let applied = store.appliedNightFutures {
                        HStack {
                            PercentText(value: applied.percent, font: .headline.monospacedDigit())
                            Text(applied.summary).font(.caption).foregroundStyle(.secondary)
                            Text("（\(TaipeiClock.timeString(applied.appliedAt)) 套用）").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("未輸入").foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    Text("美股平均").foregroundStyle(.secondary)
                    let avg = mood.usIndices.isEmpty ? nil
                        : mood.usIndices.map(\.changePercent).reduce(0, +) / Double(mood.usIndices.count)
                    PercentText(value: avg)
                }
                GridRow {
                    Text("情緒底色").foregroundStyle(.secondary)
                    Text(mood.tone.rawValue).font(.headline)
                }
                GridRow {
                    Text("應對").foregroundStyle(.secondary)
                    Text(mood.advice).font(.callout)
                }
                GridRow {
                    Text("當沖推薦").foregroundStyle(.secondary)
                    Text("\(store.dayTradePicks.count) 檔\(mood.tone == .bearish ? "（偏空：子彈留多一點，只推 2 檔）" : "")")
                }
            }
            Text("「今日總覽」「① 盤前標記」「每日報告」都已同步更新。").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// 點數／點位模式且基準為空時，自動帶入加權指數收盤
    private func prefillReference() {
        guard store.nightFuturesMode.needsReference, store.nightFuturesReferenceDraft.isEmpty,
              let suggested = store.suggestedNightFuturesReference else { return }
        store.nightFuturesReferenceDraft = String(format: "%.0f", suggested)
    }
}
