import AppKit
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @Binding var document: MarkdownDocument
    let analysis: DocumentAnalysis
    @Binding var cursor: CursorPosition
    @Binding var scrollRequest: HeadingNavigationRequest?
    @Binding var sourceScrollRequest: SourceScrollRequest?
    var fontSize: Double
    var lineWrappingEnabled: Bool
    var isScrollSyncEnabled: Bool
    var onSourceScroll: ((SourceScrollPosition) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let initialEditorSize = NSSize(width: 640, height: 480)
        let textView = NSTextView(frame: NSRect(origin: .zero, size: initialEditorSize))
        textView.string = document.text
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
        textView.font = .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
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
        context.coordinator.attach(textView)
        context.coordinator.currentFontSize = fontSize
        context.coordinator.lineWrappingEnabled = lineWrappingEnabled
        context.coordinator.configureLineWrapping(lineWrappingEnabled, in: scrollView)
        context.coordinator.observeScrollView(scrollView)

        MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: fontSize)
        return scrollView
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObservingScrollView()
        coordinator.detach()
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        if context.coordinator.lineWrappingEnabled != lineWrappingEnabled {
            context.coordinator.configureLineWrapping(lineWrappingEnabled, in: scrollView)
        }

        if abs(context.coordinator.currentFontSize - fontSize) > 0.01 {
            context.coordinator.currentFontSize = fontSize
            textView.font = .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
            MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: fontSize)
        }

        // NSTextView includes an IME's marked composition in its temporary
        // string. Do not replace that text from SwiftUI while the composition
        // is active, or the input method loses its marked range and candidate
        // window state.
        if !textView.hasMarkedText(), context.coordinator.displayedChangeID != document.changeID {
            let selection = textView.selectedRange()
            context.coordinator.displayedChangeID = document.changeID
            analysis.observe(text: document.text, changeID: document.changeID)
            textView.string = document.text
            textView.setSelectedRange(
                NSRange(
                    location: min(selection.location, (document.text as NSString).length),
                    length: 0
                )
            )
            MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: fontSize)
        }

        if let request = scrollRequest,
           request.id != context.coordinator.lastHandledRequestID {
            context.coordinator.lastHandledRequestID = request.id
            context.coordinator.scroll(toLine: request.line)
        }

        if let request = sourceScrollRequest,
           request.id != context.coordinator.lastHandledSourceScrollRequestID {
            context.coordinator.lastHandledSourceScrollRequestID = request.id
            context.coordinator.scroll(toSourcePosition: request.position)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, @preconcurrency NSTextStorageDelegate {
        var parent: MarkdownEditorView
        var displayedChangeID: UUID?
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        private var lines = LineIndex("")
        private var highlightWorkItem: DispatchWorkItem?
        private var scrollBoundsObserver: NSObjectProtocol?
        private var scrollReportScheduled = false
        private var isApplyingSourceScroll = false
        var lastHandledRequestID: UUID?
        var lastHandledSourceScrollRequestID: UUID?
        var currentFontSize: Double = 13
        var lineWrappingEnabled = true

        init(parent: MarkdownEditorView) {
            self.parent = parent
        }

        func attach(_ view: NSTextView) {
            textView = view
            displayedChangeID = parent.document.changeID
            parent.analysis.observe(text: parent.document.text, changeID: parent.document.changeID)
            lines = LineIndex(view.string as NSString)
            view.textStorage?.delegate = self
            view.delegate = self
        }

        func detach() {
            highlightWorkItem?.cancel()
            textView?.textStorage?.delegate = nil
            textView?.delegate = nil
            textView = nil
        }

        // Covers typing, undo, IME composition and programmatic replacements.
        // Attribute-only edits from syntax highlighting must not reindex.
        func textStorage(
            _ textStorage: NSTextStorage,
            didProcessEditing editedMask: NSTextStorageEditActions,
            range editedRange: NSRange,
            changeInLength delta: Int
        ) {
            guard editedMask.contains(.editedCharacters) else { return }
            lines.update(editedRange: editedRange, changeInLength: delta, in: textStorage.mutableString)
        }

        func observeScrollView(_ scrollView: NSScrollView) {
            stopObservingScrollView()
            self.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollBoundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleSourceScrollReport()
                }
            }
        }

        func stopObservingScrollView() {
            if let scrollBoundsObserver {
                NotificationCenter.default.removeObserver(scrollBoundsObserver)
            }
            scrollBoundsObserver = nil
            scrollView = nil
        }

        func configureLineWrapping(_ enabled: Bool, in scrollView: NSScrollView) {
            guard let textView else { return }
            lineWrappingEnabled = enabled
            scrollView.hasHorizontalScroller = !enabled
            textView.isHorizontallyResizable = !enabled
            textView.autoresizingMask = enabled ? [.width] : []

            guard let textContainer = textView.textContainer else { return }
            textContainer.widthTracksTextView = enabled
            if enabled {
                let availableWidth = scrollView.contentView.bounds.width
                let width = availableWidth > 0
                    ? availableWidth
                    : max(textView.bounds.width, 1)
                textContainer.containerSize = NSSize(
                    width: width,
                    height: CGFloat.greatestFiniteMagnitude
                )

                if availableWidth > 0, abs(textView.frame.width - width) > 0.5 {
                    textView.setFrameSize(
                        NSSize(width: width, height: textView.frame.height)
                    )
                }

                var origin = scrollView.contentView.bounds.origin
                origin.x = 0
                scrollView.contentView.setBoundsOrigin(origin)
            } else {
                textContainer.containerSize = NSSize(
                    width: CGFloat.greatestFiniteMagnitude,
                    height: CGFloat.greatestFiniteMagnitude
                )
                let minimumWidth = max(
                    scrollView.contentView.bounds.width,
                    textView.frame.width
                )
                if textView.frame.width < minimumWidth {
                    textView.setFrameSize(
                        NSSize(width: minimumWidth, height: textView.frame.height)
                    )
                }
            }

            textView.needsLayout = true
            textView.layoutSubtreeIfNeeded()
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }

            // During Chinese/Japanese/Korean input, the text view is still
            // composing a marked string. Publishing it and re-highlighting
            // the whole storage at this point interrupts the IME composition.
            guard !textView.hasMarkedText() else {
                updateCursor()
                return
            }

            var updated = parent.document
            updated.text = textView.string
            displayedChangeID = updated.changeID
            parent.analysis.observe(text: updated.text, changeID: updated.changeID)
            parent.document = updated
            updateCursor()

            highlightWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak textView, weak self] in
                guard let textView, let self else { return }
                MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: self.parent.fontSize)
            }
            highlightWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: workItem)
        }

        private func scheduleSourceScrollReport() {
            guard parent.isScrollSyncEnabled,
                  parent.onSourceScroll != nil,
                  !isApplyingSourceScroll,
                  !scrollReportScheduled
            else { return }

            scrollReportScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scrollReportScheduled = false
                self.reportSourceScrollPosition()
            }
        }

        private func reportSourceScrollPosition() {
            guard parent.isScrollSyncEnabled,
                  !isApplyingSourceScroll,
                  let position = currentSourceScrollPosition()
            else { return }
            parent.onSourceScroll?(position)
        }

        private func currentSourceScrollPosition() -> SourceScrollPosition? {
            guard let textView,
                  let scrollView,
                  let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager
            else { return nil }

            let source = textView.string as NSString
            guard source.length > 0 else {
                return SourceScrollPosition(line: 1)
            }

            layoutManager.ensureLayout(for: textContainer)
            let clipView = scrollView.contentView
            let documentY = max(
                0,
                clipView.bounds.minY - textView.textContainerOrigin.y
            )
            let glyphRange = layoutManager.glyphRange(
                forBoundingRect: NSRect(
                    x: 0,
                    y: documentY,
                    width: max(textContainer.size.width, 1),
                    height: 1
                ),
                in: textContainer
            )
            let glyphIndex = min(
                max(glyphRange.location, 0),
                layoutManager.numberOfGlyphs
            )
            let characterIndex = min(
                layoutManager.characterIndexForGlyph(at: glyphIndex),
                source.length
            )
            let lineRange = source.lineRange(
                for: NSRange(location: characterIndex, length: 0)
            )
            let line = lines.line(atUTF16: lineRange.location)
            let lineGlyphRange = layoutManager.glyphRange(
                forCharacterRange: lineRange,
                actualCharacterRange: nil
            )
            let lineRect = layoutManager.boundingRect(
                forGlyphRange: lineGlyphRange,
                in: textContainer
            )
            let lineY = lineRect.minY + textView.textContainerOrigin.y
            let lineHeight = max(lineRect.height, 1)
            let fraction = (clipView.bounds.minY - lineY) / lineHeight

            return SourceScrollPosition(line: line, fraction: fraction)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateCursor()
        }

        func updateCursor() {
            guard let textView, let text = textView.textStorage?.mutableString else { return }
            let cursor = lines.position(atUTF16: textView.selectedRange().location, in: text)
            if parent.cursor != cursor { parent.cursor = cursor }
        }

        func scroll(toLine line: Int) {
            guard let textView, line > 0 else { return }
            let string = textView.string as NSString
            let currentLine = min(line, lines.lineCount)
            let safeIndex = lines.start(ofLine: currentLine)
            let lineRange = string.lineRange(for: NSRange(location: safeIndex, length: 0))
            textView.setSelectedRange(NSRange(location: safeIndex, length: 0))

            scroll(
                toSourcePosition: SourceScrollPosition(line: currentLine),
                lineRange: lineRange,
                highlight: true
            )
        }

        func scroll(toSourcePosition position: SourceScrollPosition) {
            guard let textView else { return }
            let string = textView.string as NSString
            guard string.length > 0 else { return }

            let currentLine = min(position.line, lines.lineCount)
            let safeIndex = lines.start(ofLine: currentLine)
            let lineRange = string.lineRange(for: NSRange(location: safeIndex, length: 0))
            scroll(
                toSourcePosition: SourceScrollPosition(
                    line: currentLine,
                    fraction: position.fraction
                ),
                lineRange: lineRange,
                highlight: false
            )
        }

        private func scroll(
            toSourcePosition position: SourceScrollPosition,
            lineRange: NSRange,
            highlight: Bool
        ) {
            guard let textView else { return }

            // Match the preview's `scroll-margin-top`: place the source line
            // near the top of the editor instead of merely making it visible.
            if let textContainer = textView.textContainer,
               let layoutManager = textView.layoutManager,
               let scrollView = textView.enclosingScrollView {
                layoutManager.ensureLayout(for: textContainer)
                let glyphRange = layoutManager.glyphRange(
                    forCharacterRange: lineRange,
                    actualCharacterRange: nil
                )
                let lineRect = layoutManager.boundingRect(
                    forGlyphRange: glyphRange,
                    in: textContainer
                )
                let documentLineY = lineRect.minY + textView.textContainerOrigin.y
                let clipView = scrollView.contentView
                let lineHeight = max(lineRect.height, 1)
                let documentPositionY = documentLineY + lineHeight * position.fraction
                let topPadding: CGFloat = 24
                let requiredDocumentHeight =
                    documentPositionY - topPadding + clipView.bounds.height
                if requiredDocumentHeight > textView.bounds.height {
                    // The preview has bottom padding, so even its last
                    // heading can reach the same top position. Keep enough
                    // blank editor space to make that possible here too.
                    let expandedHeight = ceil(requiredDocumentHeight)
                    textView.minSize = NSSize(width: 0, height: expandedHeight)
                    textView.setFrameSize(
                        NSSize(width: textView.frame.width, height: expandedHeight)
                    )
                }
                let maximumY = max(0, textView.bounds.height - clipView.bounds.height)
                let targetY = min(
                    max(0, documentPositionY - topPadding),
                    maximumY
                )
                let targetOrigin = NSPoint(
                    x: clipView.bounds.origin.x,
                    y: targetY
                )

                isApplyingSourceScroll = true
                if highlight {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.18
                        context.timingFunction = CAMediaTimingFunction(
                            name: .easeInEaseOut
                        )
                        clipView.animator().setBoundsOrigin(targetOrigin)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                        [weak self] in
                        self?.isApplyingSourceScroll = false
                    }
                } else {
                    clipView.setBoundsOrigin(targetOrigin)
                    DispatchQueue.main.async { [weak self] in
                        self?.isApplyingSourceScroll = false
                    }
                }
            } else {
                textView.scrollRangeToVisible(lineRange)
            }

            if highlight {
                // Give the source heading the same momentary visual emphasis as
                // the selected outline row, without leaving text selected.
                textView.showFindIndicator(for: lineRange)
                updateCursor()
            }
        }
    }
}
