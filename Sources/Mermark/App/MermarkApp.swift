import AppKit
import SwiftUI

@main
struct MermarkApp: App {
    @NSApplicationDelegateAdaptor(MermarkApplicationDelegate.self) private var appDelegate
    @StateObject private var fontManager = FontManager.shared
    @StateObject private var layoutStore = WindowLayoutStore.shared
    @StateObject private var recentDocuments = RecentDocumentsStore.shared

    var body: some Scene {
        WindowGroup("Mermark") {
            HomeView()
                .environmentObject(recentDocuments)
                .frame(minWidth: 760, minHeight: 520)
        }

        DocumentGroup(newDocument: MarkdownDocument()) { file in
            EditorWindow(
                document: file.$document,
                fileURL: file.fileURL,
                fontManager: fontManager,
                recentDocuments: recentDocuments
            )
            .environmentObject(layoutStore)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建文档") {
                    NSDocumentController.shared.newDocument(nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Link("Mermark 使用说明", destination: URL(string: "https://github.github.com/gfm/")!)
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
        }
    }
}

private final class MermarkApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // The custom HomeView is the app's launch surface. DocumentGroup still
        // handles files opened from Finder and from the recent-file list.
        false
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
