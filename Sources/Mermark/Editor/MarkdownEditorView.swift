import AppKit
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @Binding var text: String
    @Binding var cursor: CursorPosition
    @Binding var scrollToLine: Int?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let initialEditorSize = NSSize(width: 640, height: 480)
        let textView = NSTextView(frame: NSRect(origin: .zero, size: initialEditorSize))
        textView.delegate = context.coordinator
        textView.string = text
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 18, height: 16)
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = NSColor(srgbRed: 0.14, green: 0.16, blue: 0.18, alpha: 1)
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(
            width: initialEditorSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.layoutManager?.allowsNonContiguousLayout = true

        scrollView.documentView = textView
        context.coordinator.textView = textView

        MarkdownSyntaxHighlighter.apply(to: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        if textView.string != text {
            let selection = textView.selectedRange()
            textView.string = text
            textView.setSelectedRange(
                NSRange(
                    location: min(selection.location, (text as NSString).length),
                    length: 0
                )
            )
            MarkdownSyntaxHighlighter.apply(to: textView)
        }

        if let line = scrollToLine {
            context.coordinator.scroll(toLine: line)
            DispatchQueue.main.async {
                scrollToLine = nil
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditorView
        weak var textView: NSTextView?
        private var highlightWorkItem: DispatchWorkItem?

        init(parent: MarkdownEditorView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            parent.text = textView.string
            updateCursor()

            highlightWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak textView] in
                guard let textView else { return }
                MarkdownSyntaxHighlighter.apply(to: textView)
            }
            highlightWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: workItem)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateCursor()
        }

        func updateCursor() {
            guard let textView else { return }
            let location = min(textView.selectedRange().location, (textView.string as NSString).length)
            let prefix = (textView.string as NSString).substring(to: location)
            let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
            parent.cursor = CursorPosition(
                line: max(1, lines.count),
                column: (lines.last?.count ?? 0) + 1
            )
        }

        func scroll(toLine line: Int) {
            guard let textView, line > 0 else { return }
            let string = textView.string as NSString
            var currentLine = 1
            var index = 0

            while currentLine < line, index < string.length {
                let range = string.lineRange(for: NSRange(location: index, length: 0))
                index = NSMaxRange(range)
                currentLine += 1
            }

            let safeIndex = min(index, string.length)
            textView.setSelectedRange(NSRange(location: safeIndex, length: 0))
            textView.scrollRangeToVisible(NSRange(location: safeIndex, length: 0))
            textView.window?.makeFirstResponder(textView)
            updateCursor()
        }
    }
}
