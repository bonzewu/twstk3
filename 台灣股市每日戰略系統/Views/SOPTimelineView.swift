import SwiftUI

/// 對應流程圖的 SOP 十步驟時間軸
struct SOPTimelineView: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("當沖第七年・開盤二十五分鐘 SOP").font(.largeTitle.bold())
                Text("9:05 到 9:30，才是真正決定今天賺不賺的關鍵").font(.title3).foregroundStyle(.secondary)
                ForEach(SOPStage.allCases) { stage in
                    StageRow(stage: stage, isCurrent: store.currentStage == stage)
                }
            }
            .padding(20)
        }
        .navigationTitle("SOP 流程圖")
    }
}

struct StageRow: View {
    let stage: SOPStage
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack {
                Text("\(stage.rawValue)")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(stage.color, in: Circle())
                Text(stage.timeLabel)
                    .font(.headline.monospacedDigit())
                    .multilineTextAlignment(.center)
            }
            .frame(width: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text(stage.title).font(.title3.bold())
                ForEach(stage.checklist, id: \.self) { item in
                    Label(item, systemImage: "checkmark.square").font(.callout)
                }
            }
            Spacer()
            StickyNote(text: stage.note)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(stage.color.opacity(isCurrent ? 0.18 : 0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(stage.color, lineWidth: isCurrent ? 3 : 1))
        .overlay(alignment: .topTrailing) {
            if isCurrent { TagChip(text: "進行中", color: stage.color).padding(6) }
        }
    }
}
