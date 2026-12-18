import SwiftUI

/// 今日總覽：目前階段、情緒底色、可進場清單與推薦
struct DashboardView: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                MantraBanner()
                currentStageCard
                HStack(alignment: .top, spacing: 16) {
                    MoodCard()
                    entryCard
                }
                HStack(alignment: .top, spacing: 16) {
                    RecommendationList(title: "【當沖】早盤推薦", picks: store.dayTradePicks, tint: .red)
                    RecommendationList(title: "【短線】早盤推薦", picks: store.swingPicks, tint: .blue)
                }
            }
            .padding(20)
        }
        .navigationTitle("今日總覽")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading) {
                Text("當沖第七年・開盤二十五分鐘 SOP").font(.title.bold())
                Text("9:05 到 9:30，才是真正決定今天賺不賺的關鍵").foregroundStyle(.secondary)
            }
            Spacer()
            if let idx = store.indexQuote {
                VStack(alignment: .trailing) {
                    Text("加權指數 \(idx.last, specifier: "%.2f")").font(.title3.monospacedDigit())
                    PercentText(value: idx.changePercent, font: .headline.monospacedDigit())
                }
            }
        }
    }

    private var currentStageCard: some View {
        let stage = store.currentStage
        return Card(title: stage.map { "目前階段：\($0.rawValue). \($0.timeLabel)  \($0.title)" } ?? "目前非盤前 / 盤中時段",
                    systemImage: "clock", tint: stage?.color ?? .gray) {
            if let stage {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(stage.checklist, id: \.self) { item in
                            Label(item, systemImage: "checkmark.square").font(.callout)
                        }
                    }
                    Spacer()
                    StickyNote(text: stage.note)
                }
                if TaipeiClock.minuteOfDay(store.now) < TaipeiClock.hm(9, 35) {
                    Label("還沒到 9:35，手不要碰滑鼠下單", systemImage: "hand.raised.fill")
                        .foregroundStyle(.red).font(.headline)
                } else if TaipeiClock.minuteOfDay(store.now) >= TaipeiClock.hm(10, 0) {
                    Label("10:00 之後：已進場守均價線；沒進場的今天不進", systemImage: "hand.raised")
                        .foregroundStyle(.orange).font(.headline)
                }
            } else {
                Text("盤前 8:30 開始依 SOP 運作。現在可以查看昨日標記、推薦清單，或到「收盤復盤」寫下今天的三件事。")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var entryCard: some View {
        let ready = store.analyses.filter { if case .entryReady = $0.verdict { return true } else { return false } }
        let waiting = store.analyses.filter { if case .waitingEntry = $0.verdict { return true } else { return false } }
        return Card(title: "三關檢查結果", systemImage: "checklist", tint: .red) {
            if ready.isEmpty && waiting.isEmpty {
                Text("目前沒有通過或等待進場的標的。當沖不是天天做，是天天等。").foregroundStyle(.secondary)
            }
            ForEach(ready + waiting) { a in
                HStack {
                    TagChip(text: a.verdict.label, color: a.verdict.color)
                    Text("\(a.code) \(a.name)").font(.headline)
                    PercentText(value: a.currentPercent)
                    Spacer()
                    Text(a.verdict.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 8:45 情緒底色卡片
struct MoodCard: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        let mood = store.mood
        Card(title: "8:45 情緒底色：\(mood.tone.rawValue)", systemImage: "thermometer.medium",
             tint: mood.tone == .bearish ? .green : (mood.tone == .bullish ? .red : .gray)) {
            HStack {
                Text("台指期夜盤")
                if let applied = store.appliedNightFutures {
                    PercentText(value: applied.percent)
                    Text(applied.summary).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("未輸入（請至「⓪ 台指期夜盤」輸入後按執行）").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            ForEach(mood.usIndices) { idx in
                HStack {
                    Text(idx.name)
                    Spacer()
                    Text(String(format: "%.2f", idx.close)).monospacedDigit()
                    PercentText(value: idx.changePercent).frame(width: 80, alignment: .trailing)
                }
            }
            Text(mood.advice).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 推薦清單
struct RecommendationList: View {
    @EnvironmentObject private var store: StrategyStore
    let title: String
    let picks: [Recommendation]
    let tint: Color

    var body: some View {
        Card(title: title, systemImage: "star.circle", tint: tint) {
            if picks.isEmpty {
                Text(store.isLoadingDaily ? "計算中…" : "今日無符合條件標的（寧缺勿濫）").foregroundStyle(.secondary)
            }
            ForEach(Array(picks.enumerated()), id: \.element.id) { i, r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(i + 1). \(r.code) \(r.name)").font(.headline)
                        Spacer()
                        if let q = store.liveQuotes[r.code] { PercentText(value: q.changePercent) }
                    }
                    ForEach(r.reasons, id: \.self) { Text("• \($0)").font(.caption) }
                    Text("計畫：\(r.plan)").font(.caption).foregroundStyle(.secondary)
                }
                if i < picks.count - 1 { Divider() }
            }
            Text("僅為技術規則篩選，非投資建議").font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }
}
