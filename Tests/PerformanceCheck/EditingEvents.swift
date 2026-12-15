#if USE_HIGHLIGHT_SCANNER
import AppKit
import SwiftUI

@MainActor
private final class EditingModel {
    var document: MarkdownDocument
    var cursor = CursorPosition()

    init(text: String) { document = MarkdownDocument(text: text) }
}

/// Measure a real NSTextView delegate and an in-memory Binding, without a
/// window. Do not include the pause between keystrokes or asynchronous work.
@MainActor
func editingEvents(_ fixture: Fixture, count: Int, warmups: Int) throws -> [Measurement] {
    let model = EditingModel(text: fixture.text)
    let analysis = DocumentAnalysis()
    let parent = MarkdownEditorView(
        document: Binding(get: { model.document }, set: { model.document = $0 }),
        analysis: analysis,
        cursor: Binding(get: { model.cursor }, set: { model.cursor = $0 }),
        scrollRequest: .constant(nil), sourceScrollRequest: .constant(nil),
        fontSize: 22, lineWrappingEnabled: true, isScrollSyncEnabled: false
    )
    let coordinator = parent.makeCoordinator()
    let scrollView = parent.makeEditor(coordinator: coordinator, colorScheme: .light)
    defer {
        MarkdownEditorView.dismantleNSView(scrollView, coordinator: coordinator)
        analysis.cancel()
    }
    scrollView.setFrameSize(NSSize(width: 640, height: 480))
    guard let view = coordinator.textView else { throw BenchmarkError.invalid("No editor") }
    view.setSelectedRange(NSRange(location: view.textStorage!.length, length: 0))
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))

    let startLength = view.textStorage!.length
    var samples: [Double] = []
    for n in -warmups..<count {
        let start = now()
        view.insertText("测", replacementRange: view.selectedRange())
        let duration = elapsed(since: start)
        if n >= 0 { samples.append(duration) }
        guard view.selectedRange() == NSRange(location: startLength + n + warmups + 1, length: 0),
              model.cursor.line == fixture.lines else {
            throw BenchmarkError.invalid("Cursor did not follow insertion")
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.04))
    }
    guard model.document.text == fixture.text + String(repeating: "测", count: count + warmups),
          view.string == model.document.text else {
        throw BenchmarkError.invalid("Editor binding did not receive the latest inserted text")
    }
    return [Measurement(fixture, "editor.insertText.sync", warmups: warmups, ms: samples)]
}
#endif
