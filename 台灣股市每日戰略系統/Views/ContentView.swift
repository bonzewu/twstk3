import SwiftUI

/// 側邊欄頁面
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case dashboard = "今日總覽"
    case sop = "SOP 流程圖"
    case nightFutures = "⓪ 台指期夜盤"
    case premarket = "① 盤前標記"
    case monitor = "②–⑥ 盤中監控"
    case sector = "⑦ 族群分析"
    case positions = "⑧ 持倉管理"
    case review = "⑨ 收盤復盤"
    case report = "每日報告與推薦"
    case watchlist = "自選股設定"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .sop: return "list.number"
        case .nightFutures: return "moon.stars"
        case .premarket: return "sunrise"
        case .monitor: return "chart.xyaxis.line"
        case .sector: return "square.grid.3x3"
        case .positions: return "briefcase"
        case .review: return "square.and.pencil"
        case .report: return "doc.richtext"
        case .watchlist: return "star"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var selection: SidebarItem? = .dashboard

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { StatusFooter().padding(10) }
        } detail: {
            VStack(spacing: 0) {
                MessageBar()
                detail(for: selection ?? .dashboard)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Label("重新整理", systemImage: "arrow.clockwise")
                }
                .disabled(store.isLoadingDaily || store.isLoadingIntraday)
                .help("重新抓取盤後、美股、即時報價與 5 分 K（⌘R）")
            }
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .dashboard: DashboardView()
        case .sop: SOPTimelineView()
        case .nightFutures: NightFuturesView()
        case .premarket: PreMarketView()
        case .monitor: IntradayMonitorView()
        case .sector: SectorView()
        case .positions: PositionsView()
        case .review: ReviewView()
        case .report: ReportView()
        case .watchlist: SettingsView()
        }
    }
}

/// 錯誤訊息列
struct MessageBar: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        ForEach(store.messages, id: \.self) { message in
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).font(.callout)
                Spacer()
                Button("關閉") { store.dismissMessage(message) }.buttonStyle(.borderless)
            }
            .padding(8)
            .background(Color.orange.opacity(0.12))
        }
    }
}

/// 側邊欄底部的狀態資訊
struct StatusFooter: View {
    @EnvironmentObject private var store: StrategyStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if store.isLoadingDaily || store.isLoadingIntraday { ProgressView().controlSize(.small) }
                Text("台北 \(TaipeiClock.timeString(store.now))").font(.caption.monospacedDigit())
            }
            if let latest = store.latest {
                Text("盤後資料：\(TaipeiClock.displayDate(latest.dateKey))").font(.caption2)
            }
            if let t = store.lastLiveUpdate {
                Text("即時報價：\(TaipeiClock.timeString(t))").font(.caption2)
            }
            if let t = store.lastIntradayUpdate {
                Text("5 分 K：\(TaipeiClock.timeString(t))").font(.caption2)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
