import AppKit
import SwiftUI

@main
struct EditorLifecycleCheck {
    @MainActor private final class Editor: NSTextView {
        let history = UndoManager()
        override var undoManager: UndoManager? { history }
    }
    @MainActor
    private final class Model {
        var document = MarkdownDocument(text: "原文")
        var cursor = CursorPosition()
    }

    @MainActor
    static func main() async {
        _ = NSApplication.shared
        let model = Model()
        let analysis = DocumentAnalysis()
        let parent = MarkdownEditorView(
            document: Binding(get: { model.document }, set: { model.document = $0 }),
            analysis: analysis,
            cursor: Binding(get: { model.cursor }, set: { model.cursor = $0 }),
            scrollRequest: .constant(nil), sourceScrollRequest: .constant(nil),
            fontSize: 13, lineWrappingEnabled: true, isScrollSyncEnabled: false
        )
        let editor = parent.makeCoordinator()
        let view = Editor(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        view.allowsUndo = true
        view.string = model.document.text
        editor.attach(view)
        let note = Notification(name: NSText.didChangeNotification, object: view)
        view.setMarkedText("拼", selectedRange: NSRange(location: 1, length: 0),
                           replacementRange: NSRange(location: 2, length: 0))
        editor.textDidChange(note)
        precondition(model.document.text == "原文")
        model.document = MarkdownDocument(text: "# 外部文稿\n新的内容")
        view.insertText("拼", replacementRange: view.markedRange())
        precondition(model.document.text == "# 外部文稿\n新的内容", "old composition overwrote external revision")
        precondition(view.string == model.document.text)
        view.breakUndoCoalescing()
        // A real key event ends before the next undo command.
        try? await Task.sleep(for: .milliseconds(30))
        view.history.undo()
        precondition(view.string == "原文拼", "conflict recovery returned \(view.string)")
        view.history.redo()
        precondition(view.string == "# 外部文稿\n新的内容", "redo must restore the incoming document")
        view.setSelectedRange(NSRange(location: view.textStorage!.length, length: 0))
        editor.updateCursor()
        precondition(model.cursor == CursorPosition(line: 2, column: 5))
        let rev = analysis.revision
        for i in 0..<100 {
            view.setSelectedRange(NSRange(location: i % 3, length: 0))
            editor.updateCursor()
        }
        precondition(analysis.revision == rev)
        view.insertText("测", replacementRange: NSRange(location: 0, length: 0))
        precondition(model.document.text == "测# 外部文稿\n新的内容")
        editor.detach()
        let before = NSAttributedString(attributedString: view.textStorage!)
        try? await Task.sleep(for: .milliseconds(160))
        precondition(view.textStorage!.isEqual(to: before), "detached editor accepted a late patch")
        precondition(view.delegate == nil && view.textStorage?.delegate == nil)
        print("Editor lifecycle checks passed.")
    }
}
