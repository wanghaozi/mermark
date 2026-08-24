import AppKit
import SwiftUI

struct EditorWindow: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @State private var viewMode: EditorViewMode = .split
    @State private var showSidebar = true
    @State private var sidebarSelection = "outline"
    @State private var cursor = CursorPosition()
    @State private var selectedHeadingLine: Int?
    @StateObject private var previewController = PreviewController()

    private var outline: [OutlineItem] {
        MarkdownOutlineParser.headings(in: document.text)
    }

    private var fileName: String {
        fileURL?.lastPathComponent ?? "未命名.md"
    }

    private var baseDirectory: URL? {
        fileURL?.deletingLastPathComponent()
    }

    private var wordCount: Int {
        document.text.split { $0.isWhitespace || $0.isPunctuation }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if showSidebar {
                    sidebar
                        .frame(minWidth: 176, idealWidth: 206, maxWidth: 260)
                    Divider()
                }

                content
            }

            Divider()
            statusBar
        }
        .frame(minWidth: 760, minHeight: 520)
        .navigationTitle(fileName)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    showSidebar.toggle()
                } label: {
                    Label("侧栏", systemImage: "sidebar.left")
                }
                .help(showSidebar ? "隐藏侧栏" : "显示侧栏")
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("GitHub compatible")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Picker("视图", selection: $viewMode) {
                    ForEach(EditorViewMode.allCases) { mode in
                        Image(systemName: mode.symbol)
                            .tag(mode)
                            .help(mode.title)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 126)

                Menu {
                    Button("导出 HTML…") {
                        previewController.exportHTML(suggestedName: exportBaseName)
                    }
                    Button("导出 PDF…") {
                        previewController.exportPDF(suggestedName: exportBaseName)
                    }
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewMode {
        case .editor:
            editor
        case .split:
            HSplitView {
                editor
                    .frame(minWidth: 310)
                preview
                    .frame(minWidth: 360)
            }
        case .preview:
            preview
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            paneHeader("EDITOR", trailing: "Markdown")
            MarkdownEditorView(
                text: $document.text,
                cursor: $cursor,
                scrollToLine: $selectedHeadingLine
            )
        }
    }

    private var preview: some View {
        VStack(spacing: 0) {
            paneHeader("PREVIEW", trailing: "GFM + Mermaid")
            PreviewWebView(
                markdown: $document.text,
                baseDirectory: baseDirectory,
                controller: previewController
            )
            // FileDocument is created with an empty placeholder before the
            // file bytes arrive. Recreate the web view exactly once when that
            // placeholder becomes real content so its initial coordinator is
            // seeded from the loaded document.
            .id(document.text.isEmpty)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            Picker("侧栏", selection: $sidebarSelection) {
                Text("大纲").tag("outline")
                Text("文档").tag("document")
            }
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            if sidebarSelection == "outline" {
                if outline.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "list.bullet.indent")
                            .font(.title)
                            .foregroundStyle(.tertiary)
                        Text("没有标题")
                            .font(.headline)
                        Text("使用 # 到 ###### 创建文档大纲")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding()
                } else {
                    List(outline) { item in
                        Button {
                            selectedHeadingLine = item.line
                            previewController.scrollToHeading(title: item.title)
                        } label: {
                            Text(item.title)
                                .lineLimit(1)
                                .padding(.leading, CGFloat(max(0, item.level - 1)) * 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .help("第 \(item.line) 行")
                    }
                    .listStyle(.sidebar)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Label(fileName, systemImage: "doc.text")
                        .font(.headline)
                        .lineLimit(1)
                    if let fileURL {
                        Text(fileURL.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } else {
                        Text("保存后即可解析相对图片和文档链接。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    LabeledContent("字符", value: "\(document.text.count)")
                    LabeledContent("词数", value: "\(wordCount)")
                    LabeledContent("标题", value: "\(outline.count)")
                    Spacer()
                }
                .padding(14)
            }
        }
        .background(.bar)
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            Text("UTF-8")
            Text("LF")
            Text("\(wordCount) words")
            Text("Ln \(cursor.line), Col \(cursor.column)")
            Spacer()
            Label("Mermaid Ready", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 27)
        .background(.bar)
    }

    private func paneHeader(_ title: String, trailing: String) -> some View {
        HStack {
            Text(title)
                .fontWeight(.semibold)
            Spacer()
            Text(trailing)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var exportBaseName: String {
        let candidate = fileURL?.deletingPathExtension().lastPathComponent ?? "Mermark Document"
        return candidate.isEmpty ? "Mermark Document" : candidate
    }
}
