import SwiftUI

struct SettingsView: View {
    @AppStorage("previewDebounceMilliseconds") private var previewDebounceMilliseconds = 150.0
    @EnvironmentObject private var fontManager: FontManager
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var updateManager: UpdateManager
    @State private var showingThirdPartyNotices = false

    var body: some View {
        Form {
            Section("外观与皮肤") {
                Picker("外观模式", selection: $themeManager.themeMode) {
                    ForEach(ThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("浅色皮肤", selection: $themeManager.lightThemeID) {
                    ForEach(AppTheme.lightThemes) { theme in
                        themeOptionRow(theme)
                            .tag(theme.id)
                    }
                }

                Picker("深色皮肤", selection: $themeManager.darkThemeID) {
                    ForEach(AppTheme.darkThemes) { theme in
                        themeOptionRow(theme)
                            .tag(theme.id)
                    }
                }

                Picker("Mermaid 图表", selection: $themeManager.mermaidStyle) {
                    ForEach(MermaidDiagramStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Text("GitHub 浅色 / GitHub 深色为官方渲染兼容基线；其余皮肤用于本地沉浸阅读与编辑。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("字体") {
                HStack {
                    Text("编辑与预览")
                        .frame(width: 74, alignment: .leading)
                    Slider(value: $fontManager.editorFontSize, in: 8...32, step: 1)
                    Text("\(Int(fontManager.editorFontSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    Button("放大") { fontManager.increaseFontSize() }
                        .keyboardShortcut("+", modifiers: .command)
                    Button("缩小") { fontManager.decreaseFontSize() }
                        .keyboardShortcut("-", modifiers: .command)
                    Button("重置") { fontManager.resetFontSize() }
                        .keyboardShortcut("0", modifiers: .command)
                    Spacer()
                }

                HStack {
                    Text("侧边栏")
                        .frame(width: 74, alignment: .leading)
                    Slider(value: $fontManager.sidebarFontSize, in: FontManager.sidebarFontSizeRange, step: 1)
                    Text("\(Int(fontManager.sidebarFontSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack {
                    Text("控制大纲列表与文档信息栏的字号。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复默认") {
                        fontManager.resetSidebarFontSize()
                    }
                    .controlSize(.small)
                    .disabled(abs(fontManager.sidebarFontSize - FontManager.defaultSidebarFontSize) < 0.01)
                }
            }

            Section("预览") {
                HStack {
                    Text("刷新延迟")
                    Slider(value: $previewDebounceMilliseconds, in: 80...600, step: 10)
                    Text("\(Int(previewDebounceMilliseconds)) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
            }

            Section("软件更新") {
                LabeledContent("当前版本", value: versionDisplayString)

                Toggle("启动时自动检查更新", isOn: $updateManager.automaticChecksEnabled)

                HStack(spacing: 10) {
                    Button("立即检查更新") {
                        Task { @MainActor in
                            await updateManager.checkForUpdatesManually(presentAlerts: false)
                        }
                    }
                    .disabled(updateManager.status == .checking)

                    updateStatusView

                    Spacer()

                    Link("发布页", destination: UpdateManager.releasesPageURL)
                        .font(.caption)
                }

                Text("仅检查 GitHub Releases 最新版本号与更新说明，不上传任何文档或统计信息。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("兼容组件") {
                LabeledContent("Markdown", value: "markdown-it 14.1.0")
                LabeledContent("Mermaid", value: "11.17.0")
                LabeledContent("GitHub CSS", value: "5.9.0")
                LabeledContent("项目许可", value: "MITNC-1.1 (Source-Available)")
                Button("开源许可与第三方声明") {
                    showingThirdPartyNotices = true
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .preferredColorScheme(themeManager.preferredColorScheme)
        .padding()
        .sheet(isPresented: $showingThirdPartyNotices) {
            ThirdPartyNoticesSheet(content: loadThirdPartyNotices())
                .preferredColorScheme(themeManager.preferredColorScheme)
        }
    }

    private var versionDisplayString: String {
        let version = updateManager.currentVersionString
        let build = updateManager.currentBuildString
        if build.isEmpty {
            return "v\(version)"
        }
        return "v\(version) (\(build))"
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateManager.status {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在检查…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case let .upToDate(latestVersion):
            Text("已是最新版（v\(latestVersion)）")
                .font(.caption)
                .foregroundStyle(.secondary)
        case let .available(info):
            HStack(spacing: 6) {
                Text("发现新版 v\(info.latestVersion)")
                    .font(.caption)
                    .foregroundStyle(.tint)
                Button("查看更新") {
                    UpdateWindowController.shared.show(update: info)
                }
                .controlSize(.small)
            }
        case let .failed(message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(1)
                .help(message)
        }
    }

    private func loadThirdPartyNotices() -> String {
        guard let url = AppResources.url(
            forResource: "THIRD_PARTY_NOTICES",
            withExtension: "md",
            subdirectory: "Resources"
        ),
        let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "未找到内置的 THIRD_PARTY_NOTICES.md 文件，请前往 GitHub 仓库查看完整声明。"
        }
        return text
    }

    private func themeOptionRow(_ theme: AppTheme) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(theme.accent.color)
                .frame(width: 8, height: 8)
            Text(theme.name)
            Text(theme.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ThirdPartyNoticesSheet: View {
    let content: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("开源许可与第三方声明")
                    .font(.headline)
                Spacer()
                Button("关闭") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            ScrollView {
                Text(content)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(16)
        .frame(width: 560, height: 440)
    }
}
