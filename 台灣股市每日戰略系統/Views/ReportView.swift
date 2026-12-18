import SwiftUI
import AppKit

/// SOP 第 11 步：每日開盤型態、成交量變化、交易復盤與早盤推薦
struct ReportView: View {
    @EnvironmentObject private var store: StrategyStore
    @State private var exportedURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("每日戰略報告").font(.title.bold())
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.reportMarkdown, forType: .string)
                } label: { Label("複製 Markdown", systemImage: "doc.on.doc") }
                Button {
                    exportedURL = store.exportReport()
                    if let exportedURL { NSWorkspace.shared.activateFileViewerSelecting([exportedURL]) }
                } label: { Label("輸出 .md 檔", systemImage: "square.and.arrow.down") }
            }
            .padding(20)
            Divider()
            ScrollView {
                Text(attributed)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
        }
        .navigationTitle("每日報告")
    }

    /// 以 Markdown 呈現（逐行解析以保留換行）
    private var attributed: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let text = store.reportMarkdown
            .replacingOccurrences(of: "### ", with: "")
            .replacingOccurrences(of: "## ", with: "")
            .replacingOccurrences(of: "# ", with: "")
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
