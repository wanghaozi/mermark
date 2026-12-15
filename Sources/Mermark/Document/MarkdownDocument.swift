import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let mermarkMarkdown = UTType(
        importedAs: "net.daringfireball.markdown",
        conformingTo: .plainText
    )
}

struct MarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.mermarkMarkdown, .plainText]
    }

    static var writableContentTypes: [UTType] {
        [.mermarkMarkdown]
    }

    // A new file read and an undo can both replace the entire document.
    // Compare the token on view updates instead of comparing large strings.
    private(set) var changeID = UUID()
    var text: String {
        didSet { changeID = UUID() }
    }

    init(text: String = MarkdownDocument.welcomeDocument) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }

        if let decoded = String(data: data, encoding: .utf8) {
            text = decoded
        } else if let decoded = String(data: data, encoding: .unicode) {
            text = decoded
        } else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard let data = text.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return FileWrapper(regularFileWithContents: data)
    }

    static let welcomeDocument = #"""
    # Mermark

    一款原生、离线优先的 macOS Markdown 编辑器。

    - GitHub Flavored Markdown 风格预览
    - Mermaid 实时绘图
    - 编辑、分栏和阅读三种模式

    ## Mermaid 示例

    ```mermaid
    flowchart LR
        A[Markdown] --> B[cmark / GFM]
        B --> C[安全 HTML]
        C --> D[GitHub 风格预览]
    ```

    ## GFM 示例

    | 功能 | 状态 |
    | --- | --- |
    | 表格 | ✅ |
    | 任务列表 | ✅ |
    | Mermaid | ✅ |

    - [x] 创建应用骨架
    - [x] 实现实时预览
    - [ ] 写下你的第一篇文档
    """#
}
