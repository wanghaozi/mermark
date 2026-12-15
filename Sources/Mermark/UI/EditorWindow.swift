import AppKit
import SwiftUI

struct EditorWindow: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?
    @ObservedObject var fontManager: FontManager
    @ObservedObject var recentDocuments: RecentDocumentsStore

    @EnvironmentObject private var layoutStore: WindowLayoutStore
    @StateObject private var analysis = DocumentAnalysis()
    @State private var cursor = CursorPosition()
    @State private var headingNavigationRequest: HeadingNavigationRequest?
    @State private var editorScrollRequest: SourceScrollRequest?
    @State private var selectedHeadingID: String?
    @State private var hoveredHeadingID: String?
    @StateObject private var previewController = PreviewController()

    private var outline: [OutlineItem] {
        analysis.snapshot.headings
    }

    private var fileName: String {
        fileURL?.lastPathComponent ?? "未命名.md"
    }

    private var baseDirectory: URL? {
        fileURL?.deletingLastPathComponent()
    }

    private var wordCount: Int {
        analysis.snapshot.wordCount
    }

    var body: some View {
        editorInterface
        .frame(minWidth: 760, minHeight: 520)
        .background {
            WindowAccessor { window in
                guard let window else { return }
                WindowLayoutStore.shared.applyLastLayoutToWindow(window)
            }
        }
        .navigationTitle(fileName)
        .onAppear {
            rememberFileIfNeeded()
            analysis.observe(text: document.text, changeID: document.changeID)
        }
        .onChange(of: document.changeID) { _ in
            analysis.observe(text: document.text, changeID: document.changeID)
        }
        .onDisappear { analysis.cancel() }
        .onChange(of: fileURL) { _ in
            rememberFileIfNeeded()
        }
    }

    private var editorInterface: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if layoutStore.showSidebar {
                    sidebar
                        .frame(minWidth: 176, idealWidth: 206, maxWidth: 260)
                    Divider()
                }

                content
            }

            Divider()
            statusBar
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    layoutStore.showSidebar.toggle()
                } label: {
                    Label("侧栏", systemImage: "sidebar.left")
                }
                .help(layoutStore.showSidebar ? "隐藏侧栏" : "显示侧栏")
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
                Picker("视图", selection: $layoutStore.viewMode) {
                    ForEach(EditorViewMode.allCases) { mode in
                        Image(systemName: mode.symbol)
                            .tag(mode)
                            .help(mode.title)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 126)

                if layoutStore.viewMode != .editor {
                    Button {
                        previewController.showFind()
                    } label: {
                        Label("查找", systemImage: "magnifyingglass")
                    }
                    .help("在预览页查找（⌘F）")
                }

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

    private func rememberFileIfNeeded() {
        guard let fileURL else { return }
        recentDocuments.record(url: fileURL)
    }

    @ViewBuilder
    private var content: some View {
        switch layoutStore.viewMode {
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
            editorPaneHeader
            MarkdownEditorView(
                document: $document,
                analysis: analysis,
                cursor: $cursor,
                scrollRequest: $headingNavigationRequest,
                sourceScrollRequest: $editorScrollRequest,
                fontSize: fontManager.editorFontSize,
                lineWrappingEnabled: layoutStore.isLineWrappingEnabled,
                isScrollSyncEnabled: layoutStore.viewMode == .split,
                onSourceScroll: { position in
                    guard layoutStore.viewMode == .split else { return }
                    previewController.scrollToSourcePosition(position)
                }
            )
        }
    }

    private var editorPaneHeader: some View {
        HStack(spacing: 8) {
            Text("EDITOR")
                .fontWeight(.semibold)

            Spacer(minLength: 0)

            lineWrappingControl

            Text("Markdown")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var lineWrappingControl: some View {
        Button {
            layoutStore.isLineWrappingEnabled.toggle()
        } label: {
            Label("自动换行", systemImage: "text.word.spacing")
                .font(.caption2.weight(.medium))
                .foregroundStyle(
                    layoutStore.isLineWrappingEnabled
                        ? Color.accentColor
                        : Color.secondary
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(
                            layoutStore.isLineWrappingEnabled
                                ? Color.accentColor.opacity(0.14)
                                : Color.primary.opacity(0.06)
                        )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(
                            layoutStore.isLineWrappingEnabled
                                ? Color.accentColor.opacity(0.4)
                                : Color.secondary.opacity(0.25),
                            lineWidth: 1
                        )
                }
        }
        .buttonStyle(.plain)
        .help(
            layoutStore.isLineWrappingEnabled
                ? "关闭自动换行"
                : "开启自动换行"
        )
        .accessibilityLabel("自动换行")
        .accessibilityValue(
            layoutStore.isLineWrappingEnabled
                ? "已开启"
                : "已关闭"
        )
        .accessibilityAddTraits(
            layoutStore.isLineWrappingEnabled
                ? .isSelected
                : []
        )
    }

    private var preview: some View {
        VStack(spacing: 0) {
            paneHeader("PREVIEW", trailing: "GFM + Mermaid")
            PreviewWebView(
                markdown: $document.text,
                baseDirectory: baseDirectory,
                fontSize: fontManager.editorFontSize,
                controller: previewController,
                isScrollSyncEnabled: layoutStore.viewMode == .split,
                onSourceScroll: { position in
                    guard layoutStore.viewMode == .split else { return }
                    editorScrollRequest = SourceScrollRequest(position: position)
                }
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
            Picker("侧栏", selection: $layoutStore.sidebarSection) {
                ForEach(SidebarSection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            if layoutStore.sidebarSection == .outline {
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
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(outline) { item in
                                outlineRow(item)
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.automatic)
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

                    LabeledContent("字符", value: "\(analysis.snapshot.characterCount)")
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

    private func requestHeadingNavigation(to item: OutlineItem) {
        guard analysis.snapshot.revision == analysis.revision else { return }
        let request = HeadingNavigationRequest(line: item.line, title: item.title)
        withAnimation(.easeInOut(duration: 0.16)) {
            selectedHeadingID = item.id
        }
        DispatchQueue.main.async {
            headingNavigationRequest = request
            previewController.scrollToHeading(line: item.line, title: item.title)
        }
    }

    private func outlineRow(_ item: OutlineItem) -> some View {
        let isSelected = selectedHeadingID == item.id
        let isHovered = hoveredHeadingID == item.id
        let indentation = CGFloat(max(0, item.level - 1)) * 10 + 5

        return Button {
            requestHeadingNavigation(to: item)
        } label: {
            HStack(spacing: 8) {
                Capsule()
                    .fill(isSelected ? Color.accentColor : Color.clear)
                    .frame(width: 3)

                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.leading, indentation)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.14)
                            : isHovered
                                ? Color.primary.opacity(0.06)
                                : Color.clear
                    )
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .buttonStyle(.plain)
        .help("第 \(item.line) 行")
        .onHover { isHovering in
            hoveredHeadingID = isHovering ? item.id : nil
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeInOut(duration: 0.16), value: selectedHeadingID)
        .animation(.easeInOut(duration: 0.12), value: hoveredHeadingID)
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

private struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onResolve(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
