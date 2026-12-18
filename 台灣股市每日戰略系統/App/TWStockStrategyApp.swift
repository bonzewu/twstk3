import SwiftUI

@main
struct TWStockStrategyApp: App {
    @StateObject private var store = StrategyStore()

    var body: some Scene {
        WindowGroup("台灣股市每日戰略系統") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1100, minHeight: 720)
                .task { await store.bootstrap() }
        }
        .commands {
            CommandGroup(after: .toolbar) {
                Button("重新整理全部資料") { Task { await store.refreshAll() } }
                    .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}
