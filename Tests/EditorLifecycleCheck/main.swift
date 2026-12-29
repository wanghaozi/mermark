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
        var visibleSource: SourceScrollPosition?
        var passedPreviewTarget = false
    }
    @MainActor
    private final class TestWindow: NSWindow {
        let history = UndoManager()
        override var undoManager: UndoManager? { history }
    }

    @MainActor
    static func main() async {
        _ = NSApplication.shared
        precondition(MarkdownDocument().text.isEmpty, "new markdown document should start empty")
        let model = Model()
        let analysis = DocumentAnalysis()
        let parent = MarkdownEditorView(
            document: Binding(get: { model.document }, set: { model.document = $0 }),
            analysis: analysis,
            cursor: Binding(get: { model.cursor }, set: { model.cursor = $0 }),
            scrollRequest: .constant(nil),
            fontSize: 13, lineWrappingEnabled: true, isScrollSyncEnabled: false
        )
        let editor = parent.makeCoordinator()
        let view = Editor(usingTextLayoutManager: true)
        view.setFrameSize(NSSize(width: 640, height: 480))
        view.allowsUndo = true
        view.string = model.document.text
        editor.attach(view)
        precondition(view.history.levelsOfUndo == 100, "default unlimited undo should be bounded to 100")
        let customView = Editor(usingTextLayoutManager: true)
        customView.history.levelsOfUndo = 25
        editor.configureUndoLimit(for: customView)
        precondition(customView.history.levelsOfUndo == 25, "existing non-zero undo limit must be preserved")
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
        await testNativeUndoAndNavigation()
        print("Editor lifecycle checks passed.")
    }

    @MainActor
    private static func testNativeUndoAndNavigation() async {
        let model = Model()
        let leading = String(repeating: "中文、英文和表情 🙂\n", count: 10_000)
        let tail = "## 目标标题\r\n" + leading
        let original = leading + tail
        model.document = MarkdownDocument(text: original)
        let analysis = DocumentAnalysis()
        let scrollController = EditorScrollController()
        let parent = MarkdownEditorView(
            document: Binding(get: { model.document }, set: { model.document = $0 }),
            analysis: analysis,
            cursor: Binding(get: { model.cursor }, set: { model.cursor = $0 }),
            scrollRequest: .constant(nil), scrollController: scrollController,
            fontSize: 13, lineWrappingEnabled: true, isScrollSyncEnabled: true,
            onSourceScroll: { model.visibleSource = $0 }
        )
        let coordinator = parent.makeCoordinator()
        let scroll = parent.makeEditor(coordinator: coordinator, colorScheme: .light)
        let window = TestWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                                styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = scroll
        let view = coordinator.textView!
        window.makeFirstResponder(view)
        defer {
            MarkdownEditorView.dismantleNSView(scroll, coordinator: coordinator)
            analysis.cancel()
        }
        let target = NSRange(location: leading.utf16.count, length: 0)
        coordinator.scroll(toLine: 10_001)
        precondition(view.selectedRange() == target)
        scrollController.scroll(to: SourceScrollPosition(line: 10_001, fraction: 0.5))
        precondition(!window.isVisible && view.textLayoutManager != nil, "navigation switched to TextKit 1")

        // Move the viewport independently after the programmatic jump settles.
        try? await Task.sleep(for: .milliseconds(280))
        let layout = view.textLayoutManager!
        let content = layout.textContentManager!
        let start = content.location(content.documentRange.location, offsetBy: target.location)!
        let frame = layout.textLayoutFragment(for: start)!.layoutFragmentFrame
        let y = frame.midY + view.textContainerOrigin.y
        scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: y))
        layout.textViewportLayoutController.layoutViewport()
        try? await Task.sleep(for: .milliseconds(60))
        precondition(model.visibleSource?.line == 10_001)
        precondition(abs((model.visibleSource?.fraction ?? 0) - 0.5) < 0.1)

        let nextTitle = SourceScrollPosition(line: 10_002, fraction: 0.5)
        let nextOffset = target.location + "## 目标标题\r\n".utf16.count
        let nextStart = content.location(content.documentRange.location, offsetBy: nextOffset)!
        layout.ensureLayout(for: NSTextRange(location: nextStart))
        let nextFrame = layout.textLayoutFragment(for: nextStart)!.layoutFragmentFrame
        let expectedY = nextFrame.midY + view.textContainerOrigin.y - 24
        let clipView = scroll.contentView
        let observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
        ) { [weak clipView] _ in
            MainActor.assumeIsolated {
                if let clipView, clipView.bounds.minY > expectedY + nextFrame.height {
                    model.passedPreviewTarget = true
                }
            }
        }
        scrollController.scroll(to: SourceScrollPosition(line: 10_010))
        scrollController.scroll(to: nextTitle)
        try? await Task.sleep(for: .milliseconds(45))
        NotificationCenter.default.removeObserver(observer)
        precondition(!model.passedPreviewTarget && abs(clipView.bounds.minY - expectedY) < 1,
                     "Only the newest preview position should drive the editor")

        let insertion = "中文 🙂 e\u{301}\r\n新的一行\n"
        let edited = leading + insertion + tail
        view.insertText(insertion, replacementRange: target)
        precondition(Data(model.document.text.utf8) == Data(edited.utf8))
        view.breakUndoCoalescing()
        try? await Task.sleep(for: .milliseconds(30))
        window.history.undo()
        precondition(Data(view.string.utf8) == Data(original.utf8) && view.selectedRange() == target)
        precondition(Data(model.document.text.utf8) == Data(original.utf8), "undo must update the file document")
        precondition(model.cursor == CursorPosition(line: 10_001, column: 1))
        window.history.redo()
        precondition(Data(view.string.utf8) == Data(edited.utf8) && Data(model.document.text.utf8) == Data(edited.utf8))
        precondition(view.selectedRange().location == target.location + insertion.utf16.count)
        precondition(view.textLayoutManager != nil, "undo or redo switched to TextKit 1")
    }
}
