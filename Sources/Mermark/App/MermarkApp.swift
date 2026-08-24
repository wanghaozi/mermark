import SwiftUI

@main
struct MermarkApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            EditorWindow(
                document: file.$document,
                fileURL: file.fileURL
            )
        }
        .commands {
            CommandGroup(replacing: .help) {
                Link("Mermark 使用说明", destination: URL(string: "https://github.github.com/gfm/")!)
                Link("Mermaid 语法参考", destination: URL(string: "https://mermaid.js.org/intro/")!)
            }
        }

        Settings {
            SettingsView()
        }
    }
}
