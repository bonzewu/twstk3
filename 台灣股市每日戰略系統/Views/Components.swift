import SwiftUI

/// 台股慣例：漲紅跌綠
func trendColor(_ value: Double?) -> Color {
    guard let value else { return .secondary }
    if value > 0 { return .red }
    if value < 0 { return .green }
    return .primary
}

struct PercentText: View {
    let value: Double?
    var font: Font = .body.monospacedDigit()

    var body: some View {
        Text(value.map(\.pctString) ?? "—")
            .font(font)
            .foregroundStyle(trendColor(value))
    }
}

struct TagChip: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

extension PreMarketTag {
    var color: Color {
        switch self {
        case .dayTradeCandidate: return .orange
        case .dumpedYesterday: return .purple
        case .bigPlayerYesterday: return .blue
        }
    }
}

extension Verdict {
    var color: Color {
        switch self {
        case .entryReady: return .red
        case .waitingEntry: return .orange
        case .watching: return .blue
        case .noNewEntry: return .gray
        case .skipped: return .gray
        case .removed: return .green
        }
    }
}

struct GateBadge: View {
    let title: String
    let passed: Bool

    var body: some View {
        Label(title, systemImage: passed ? "checkmark.circle.fill" : "xmark.circle")
            .foregroundStyle(passed ? Color.red : Color.secondary)
            .font(.callout)
    }
}

/// 卡片容器
struct Card<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var tint: Color = .accentColor
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(tint) }
                Text(title).font(.headline)
                Spacer()
            }
            content
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.35), lineWidth: 1))
    }
}

/// 便利貼風格的提示
struct StickyNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(10)
            .frame(maxWidth: 170)
            .background(Color.yellow.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// 默念橫幅（SOP 第 10 步）
struct MantraBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "quote.opening")
            Text(SOPStage.mantraText)
                .font(.callout.weight(.bold))
                .foregroundStyle(.red)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.5)))
    }
}

/// 空狀態
struct EmptyHint: View {
    let text: String
    var systemImage = "tray"

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }
}
