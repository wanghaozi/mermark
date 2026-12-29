import AppKit
import SwiftUI

@main
struct MermarkApp: App {
    @NSApplicationDelegateAdaptor(MermarkApplicationDelegate.self) private var appDelegate
    @StateObject private var fontManager = FontManager.shared
    @StateObject private var layoutStore = WindowLayoutStore.shared
    @StateObject private var themeManager = ThemeManager.shared
    @StateObject private var recentDocuments = RecentDocumentsStore.shared
    @StateObject private var updateManager = UpdateManager.shared

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            EditorWindow(
                document: file.$document,
                fileURL: file.fileURL,
                fontManager: fontManager,
                recentDocuments: recentDocuments
            )
            .environmentObject(layoutStore)
            .environmentObject(themeManager)
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            EditorCommands(layoutStore: layoutStore)

            CommandMenu("皮肤") {
                ForEach(ThemeMode.allCases) { mode in
                    Button {
                        themeManager.themeMode = mode
                    } label: {
                        if themeManager.themeMode == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Text(mode.title)
                        }
                    }
                }

                Divider()

                Button("切换浅色 / 深色") {
                    themeManager.toggleLightDark()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])

                Divider()

                Section("浅色皮肤") {
                    ForEach(AppTheme.lightThemes) { theme in
                        Button {
                            themeManager.selectTheme(theme.id)
                        } label: {
                            let label = theme.isGitHubCompatible ? "\(theme.name)（兼容基线）" : theme.name
                            if themeManager.lightThemeID == theme.id {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                }

                Divider()

                Section("深色皮肤") {
                    ForEach(AppTheme.darkThemes) { theme in
                        Button {
                            themeManager.selectTheme(theme.id)
                        } label: {
                            let label = theme.isGitHubCompatible ? "\(theme.name)（兼容基线）" : theme.name
                            if themeManager.darkThemeID == theme.id {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                }

                Divider()

                Section("Mermaid 图表风格") {
                    ForEach(MermaidDiagramStyle.allCases) { style in
                        Button {
                            themeManager.mermaidStyle = style
                        } label: {
                            if themeManager.mermaidStyle == style {
                                Label(style.title, systemImage: "checkmark")
                            } else {
                                Text(style.title)
                            }
                        }
                    }
                }
            }

            CommandGroup(replacing: .appInfo) {
                Button("关于 Mermark") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationVersion: updateManager.currentVersionString,
                        .version: updateManager.aboutVersionField
                    ])
                }
                Button("检查更新…") {
                    Task { @MainActor in
                        await updateManager.checkForUpdatesManually(presentAlerts: true)
                    }
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("新建文档") {
                    HomeWindowController.shared.prepareForExplicitNewDocument()
                    NSDocumentController.shared.newDocument(nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Link("Mermark 使用文档", destination: UpdateManager.readmeURL)
                Link("版本发布记录", destination: UpdateManager.releasesPageURL)
                Link("反馈问题 (GitHub Issues)", destination: UpdateManager.issuesURL)
                Divider()
                Link("GitHub Flavored Markdown 规范", destination: URL(string: "https://github.github.com/gfm/")!)
                Link("Mermaid 语法参考", destination: URL(string: "https://mermaid.js.org/intro/")!)
            }

            CommandGroup(replacing: .textFormatting) {
                Menu("字体大小") {
                    Shortcut("放大", key: "+", modifiers: .command) {
                        fontManager.increaseFontSize()
                    }
                    Shortcut("缩小", key: "-", modifiers: .command) {
                        fontManager.decreaseFontSize()
                    }
                    Divider()
                    Shortcut("重置", key: "0", modifiers: .command) {
                        fontManager.resetFontSize()
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(fontManager)
                .environmentObject(themeManager)
                .environmentObject(updateManager)
        }
    }
}

@MainActor
private final class MermarkApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        HomeWindowController.shared.show()
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UpdateManager.shared.onPresentUpdate = { update in
            UpdateWindowController.shared.show(update: update)
        }

        DispatchQueue.main.async {
            HomeWindowController.shared.showOnLaunchIfNeeded()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            Task { @MainActor in
                await UpdateManager.shared.checkForUpdatesOnLaunchIfNeeded()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            HomeWindowController.shared.show()
        }
        return false
    }
}

private struct Shortcut: View {
    let title: String
    let key: String
    let modifiers: EventModifiers
    let action: () -> Void

    init(_ title: String, key: String, modifiers: EventModifiers, action: @escaping () -> Void) {
        self.title = title
        self.key = key
        self.modifiers = modifiers
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: modifiers)
    }
}
