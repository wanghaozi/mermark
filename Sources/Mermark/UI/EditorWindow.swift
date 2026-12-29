import AppKit
import SwiftUI

@MainActor
private final class CursorState: ObservableObject {
    @Published var position = CursorPosition()
}

@MainActor
private final class EditorWindowModel: ObservableObject {
    let analysis = DocumentAnalysis()
    let cursorState = CursorState()
    let editorScrollController = EditorScrollController()
}

struct EditorWindow: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?
    @ObservedObject var fontManager: FontManager
    @ObservedObject var recentDocuments: RecentDocumentsStore

    @EnvironmentObject private var layoutStore: WindowLayoutStore
    @EnvironmentObject private var themeManager: ThemeManager
    @StateObject private var model = EditorWindowModel()
    @State private var headingNavigationRequest: HeadingNavigationRequest?
    @State private var showThemePopover = false
    @StateObject private var previewController = PreviewController()

    private var activeTheme: AppTheme {
        themeManager.activeTheme
    }

    private var fileName: String {
        fileURL?.lastPathComponent ?? "未命名.md"
    }

    private var baseDirectory: URL? {
        fileURL?.deletingLastPathComponent()
    }

    var body: some View {
        editorInterface
        .frame(minWidth: 760, minHeight: 520)
        .allowsHitTesting(previewController.diagramOverlay == nil)
        .accessibilityHidden(previewController.diagramOverlay != nil)
        .overlay {
            if let viewer = previewController.diagramOverlay {
                DiagramOverlayView(controller: viewer)
                    .id(ObjectIdentifier(viewer))
            }
        }
        .background {
            WindowAccessor(preferredColorScheme: themeManager.preferredColorScheme) { window in
                guard let window else { return }
                WindowLayoutStore.shared.applyLastLayoutToWindow(window)
            }
        }
        .preferredColorScheme(themeManager.preferredColorScheme)
        .navigationTitle(fileName)
        .focusedSceneValue(\.editorCommandsAvailable, previewController.diagramOverlay == nil)
        .onAppear {
            rememberFileIfNeeded()
            model.analysis.observe(text: document.text, changeID: document.changeID)
        }
        .onChange(of: document.changeID) { _ in
            model.analysis.observe(text: document.text, changeID: document.changeID)
        }
        .onDisappear { model.analysis.cancel() }
        .onChange(of: fileURL) { _ in
            rememberFileIfNeeded()
        }
    }

    private var editorInterface: some View {
        VStack(spacing: 0) {
            HSplitView {
                if layoutStore.showSidebar {
                    EditorSidebarView(
                        analysis: model.analysis,
                        theme: activeTheme,
                        sidebarFontSize: fontManager.sidebarFontSize,
                        fileName: fileName,
                        fileURL: fileURL,
                        onNavigate: requestHeadingNavigation(to:)
                    )
                    .frame(minWidth: 176, idealWidth: 206, maxWidth: 480)
                }

                content
                    .layoutPriority(1)
            }

            Divider()
            EditorStatusBar(
                analysis: model.analysis,
                cursorState: model.cursorState,
                theme: activeTheme,
                showsCursorPosition: layoutStore.viewMode != .preview,
                onOpenThemePicker: { showThemePopover.toggle() }
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    HomeWindowController.shared.show()
                } label: {
                    Label("首页", systemImage: "house")
                }
                .accessibilityLabel("首页")
                .help("打开首页")

                Button {
                    layoutStore.showSidebar.toggle()
                } label: {
                    Label("侧栏", systemImage: "sidebar.left")
                }
                .help(layoutStore.showSidebar ? "隐藏侧栏（⌘L）" : "显示侧栏（⌘L）")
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
                .frame(width: 108)
                .controlSize(.small)

                if layoutStore.viewMode != .preview {
                    lineWrappingControl
                }

                if layoutStore.viewMode != .editor {
                    Button {
                        previewController.showFind()
                    } label: {
                        Label("查找", systemImage: "magnifyingglass")
                    }
                    .help("在预览页查找（⌘F）")
                }

                themePickerButton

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
            MarkdownEditorView(
                document: $document,
                analysis: model.analysis,
                cursor: Binding(
                    get: { model.cursorState.position },
                    set: { model.cursorState.position = $0 }
                ),
                scrollRequest: $headingNavigationRequest,
                scrollController: model.editorScrollController,
                fontSize: fontManager.editorFontSize,
                lineWrappingEnabled: layoutStore.isLineWrappingEnabled,
                isScrollSyncEnabled: layoutStore.viewMode == .split,
                theme: activeTheme,
                onSourceScroll: { position in
                    guard layoutStore.viewMode == .split else { return }
                    previewController.scrollToSourcePosition(position)
                }
            )
        }
    }

    private var lineWrappingControl: some View {
        Toggle(isOn: $layoutStore.isLineWrappingEnabled) {
            Label("自动换行", systemImage: "text.word.spacing")
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .help(layoutStore.isLineWrappingEnabled ? "关闭自动换行" : "开启自动换行")
        .accessibilityValue(layoutStore.isLineWrappingEnabled ? "已开启" : "已关闭")
    }

    private var themePickerButton: some View {
        Button {
            showThemePopover.toggle()
        } label: {
            Label("皮肤", systemImage: "paintpalette")
        }
        .help("切换皮肤与外观（\(activeTheme.name)）")
        .accessibilityLabel("切换皮肤")
        .accessibilityValue(activeTheme.name)
        .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
            ThemePickerPopover()
                .environmentObject(themeManager)
        }
    }

    private var preview: some View {
        VStack(spacing: 0) {
            PreviewWebView(
                document: document,
                baseDirectory: baseDirectory,
                fontSize: fontManager.editorFontSize,
                theme: activeTheme,
                mermaidStyle: themeManager.mermaidStyle,
                isThemePreview: themeManager.isPreviewing,
                controller: previewController,
                isScrollSyncEnabled: layoutStore.viewMode == .split,
                onSourceScroll: { position in
                    guard layoutStore.viewMode == .split else { return }
                    model.editorScrollController.scroll(to: position)
                }
            )
        }
    }

    private func requestHeadingNavigation(to item: OutlineItem) {
        guard model.analysis.snapshot.revision == model.analysis.revision else { return }
        let request = HeadingNavigationRequest(line: item.line, title: item.title)
        DispatchQueue.main.async {
            headingNavigationRequest = request
            previewController.scrollToHeading(line: item.line, title: item.title)
        }
    }

    private var exportBaseName: String {
        let candidate = fileURL?.deletingPathExtension().lastPathComponent ?? "Mermark Document"
        return candidate.isEmpty ? "Mermark Document" : candidate
    }
}

private struct EditorSidebarView: View {
    @ObservedObject var analysis: DocumentAnalysis
    @EnvironmentObject private var layoutStore: WindowLayoutStore
    @State private var selectedHeadingID: String?

    let theme: AppTheme
    let sidebarFontSize: Double
    let fileName: String
    let fileURL: URL?
    let onNavigate: (OutlineItem) -> Void

    private var baseFontSize: CGFloat {
        CGFloat(sidebarFontSize)
    }

    private var outline: [OutlineItem] {
        analysis.snapshot.headings
    }

    private var outlineTitleColor: Color {
        theme.outlineTitle.color
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("侧栏", selection: $layoutStore.sidebarSection) {
                ForEach(SidebarSection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            if layoutStore.sidebarSection == .outline {
                if outline.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "list.bullet.indent")
                            .font(.system(size: baseFontSize + 11))
                            .foregroundStyle(.tertiary)
                        Text("没有标题")
                            .font(.system(size: baseFontSize + 1, weight: .semibold))
                        Text("使用 # 到 ###### 创建文档大纲")
                            .font(.system(size: max(10, baseFontSize - 2)))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(outline) { item in
                                OutlineRowView(
                                    item: item,
                                    isSelected: selectedHeadingID == item.id,
                                    fontSize: baseFontSize,
                                    titleColor: outlineTitleColor,
                                    accentColor: theme.accent.color
                                ) {
                                    guard analysis.snapshot.revision == analysis.revision else { return }
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        selectedHeadingID = item.id
                                    }
                                    onNavigate(item)
                                }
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
                        .font(.system(size: baseFontSize + 1, weight: .semibold))
                        .lineLimit(1)
                    if let fileURL {
                        Text(fileURL.path)
                            .font(.system(size: max(10, baseFontSize - 2)))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } else {
                        Text("保存后即可解析相对图片和文档链接。")
                            .font(.system(size: max(10, baseFontSize - 2)))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    Group {
                        LabeledContent("编码", value: "UTF-8 · LF")
                        LabeledContent("字符", value: "\(analysis.snapshot.characterCount)")
                        LabeledContent("词数", value: "\(analysis.snapshot.wordCount)")
                        LabeledContent("标题", value: "\(outline.count)")
                    }
                    .font(.system(size: baseFontSize))
                    Spacer()
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.sidebarBackground.color)
    }
}

private struct OutlineRowView: View {
    let item: OutlineItem
    let isSelected: Bool
    let fontSize: CGFloat
    let titleColor: Color
    let accentColor: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let indentation = CGFloat(item.level - 1) * 16 + 5
        let titleWeight: Font.Weight = item.level == 1 ? .semibold : (isSelected ? .medium : .regular)

        Button(action: action) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(isSelected ? accentColor : Color.clear)
                    .frame(width: 3)

                Text(item.title)
                    .font(.system(size: fontSize, weight: titleWeight))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.leading, indentation)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: max(26, fontSize + 17), alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        isSelected
                            ? accentColor.opacity(0.14)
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
            isHovered = isHovering
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct EditorStatusBar: View {
    @ObservedObject var analysis: DocumentAnalysis
    @ObservedObject var cursorState: CursorState
    let theme: AppTheme
    let showsCursorPosition: Bool
    let onOpenThemePicker: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text("\(analysis.snapshot.characterCount) 字符")
            if showsCursorPosition {
                Text("行 \(cursorState.position.line)，列 \(cursorState.position.column)")
            }
            Spacer()

            Button(action: onOpenThemePicker) {
                HStack(spacing: 5) {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 10))
                    Text(theme.name)
                    if theme.isGitHubCompatible {
                        Text("· GitHub 兼容")
                            .opacity(0.8)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(theme.hover.color.opacity(0.75), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(theme.border.color.opacity(0.65), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .help("点击切换皮肤")
        }
        .font(.caption2)
        .foregroundStyle(theme.mutedText.color)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(theme.statusBarBackground.color)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let preferredColorScheme: ColorScheme?
    let onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            applyAppearance(to: view.window)
            onResolve(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            applyAppearance(to: nsView.window)
        }
    }

    private func applyAppearance(to window: NSWindow?) {
        guard let window else { return }
        let target: NSAppearance?
        switch preferredColorScheme {
        case .light:
            target = NSAppearance(named: .aqua)
        case .dark:
            target = NSAppearance(named: .darkAqua)
        case nil:
            target = nil
        @unknown default:
            target = nil
        }
        if window.appearance?.name != target?.name {
            window.appearance = target
        }
    }
}
