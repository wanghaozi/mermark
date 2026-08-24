import SwiftUI

@main
struct MermarkApp: App {
    @StateObject private var fontManager = FontManager.shared
    @StateObject private var layoutStore = WindowLayoutStore.shared

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            EditorWindow(
                document: file.$document,
                fileURL: file.fileURL,
                fontManager: fontManager
            )
            .environmentObject(layoutStore)
        }
        .commands {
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
