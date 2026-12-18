import SwiftUI

/// 自選股與偏好設定
struct SettingsView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var input = ""

    var body: some View {
        Form {
            Section("自選股") {
                HStack {
                    TextField("輸入股票代號（可用逗號或空白分隔，例：2330, 2454）", text: $input)
                        .onSubmit(add)
                    Button("加入", action: add)
                }
                ForEach(store.watchlist, id: \.self) { code in
                    HStack {
                        Text(code).monospacedDigit()
                        Text(store.name(for: code))
                        Spacer()
                        Button(role: .destructive) { store.removeFromWatchlist(code) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Text("盤中監控會自動加入：自選股 + 昨日漲幅前 20 名 + 當沖推薦（最多 40 檔）")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("通知") {
                Toggle("SOP 階段切換時發送通知", isOn: $store.notificationsEnabled)
            }
            Section("資料") {
                LabeledContent("資料夾", value: store.persistence.dataDirectory.path)
                Text("資料來源：臺灣證券交易所（盤後 MI_INDEX、MIS 即時報價、OpenAPI 產業別）、Yahoo Finance（5 分 K、日 K、美股指數）。台指期夜盤請手動輸入。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 360)
        .navigationTitle("自選股設定")
    }

    private func add() {
        store.addToWatchlist(input)
        input = ""
    }
}
