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

    init(text: String = "") {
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
}
