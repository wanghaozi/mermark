import AppKit
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @Binding var document: MarkdownDocument
    @Environment(\.colorScheme) private var colorScheme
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
        makeEditor(coordinator: context.coordinator, colorScheme: colorScheme)
    }

    func makeEditor(coordinator: Coordinator, colorScheme: ColorScheme) -> NSScrollView {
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
        textView.textColor = .textColor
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
        coordinator.attach(textView)
        coordinator.currentFontSize = fontSize
        coordinator.colorScheme = colorScheme
        coordinator.lineWrappingEnabled = lineWrappingEnabled
        coordinator.configureLineWrapping(lineWrappingEnabled, in: scrollView)
        coordinator.observeScrollView(scrollView)

        coordinator.scheduleHighlight(text: document.text, full: true)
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

        if !textView.hasMarkedText(),
           context.coordinator.colorScheme != colorScheme || abs(context.coordinator.currentFontSize - fontSize) > 0.01 {
            context.coordinator.currentFontSize = fontSize
            context.coordinator.colorScheme = colorScheme
            textView.font = .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
            context.coordinator.scheduleHighlight(text: document.text, full: true)
        }

        // NSTextView includes an IME's marked composition in its temporary
        // string. Do not replace that text from SwiftUI while the composition
        // is active, or the input method loses its marked range and candidate
        // window state.
        context.coordinator.syncDocument()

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
        private var scanner = HighlightScanner()
        private var dirtyRange: NSRange?
        private var highlightTask: Task<Void, Never>?
        private var scrollBoundsObserver: NSObjectProtocol?
        private var scrollReportScheduled = false
        private var isApplyingSourceScroll = false
        var lastHandledRequestID: UUID?
        var lastHandledSourceScrollRequestID: UUID?
        var currentFontSize: Double = 13
        var colorScheme: ColorScheme?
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
            highlightTask?.cancel()
            textView?.textStorage?.delegate = nil
            textView?.delegate = nil
            textView = nil
        }

        func syncDocument() {
            guard let textView, !textView.hasMarkedText(), displayedChangeID != parent.document.changeID else { return }
            let doc = parent.document
            let selection = textView.selectedRange()
            displayedChangeID = doc.changeID
            parent.analysis.observe(text: doc.text, changeID: doc.changeID)
            textView.string = doc.text
            textView.setSelectedRange(NSRange(location: min(selection.location, lines.length), length: 0))
            scheduleHighlight(text: doc.text, full: true)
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
            // Invalidate immediately, including while the IME has marked text.
            highlightTask?.cancel()
            if let prior = dirtyRange {
                let start = min(prior.location, editedRange.location)
                let end = max(NSMaxRange(editedRange), NSMaxRange(prior) + delta)
                dirtyRange = NSRange(location: start, length: end - start)
            } else {
                dirtyRange = editedRange
            }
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

            // A document reload may arrive while the IME owns the marked range.
            // Do not overwrite the newer file with the stale editor buffer.
            guard displayedChangeID == parent.document.changeID else {
                let draft = textView.string
                syncDocument()
                let incomingID = displayedChangeID
                // Register in the next event, outside AppKit's IME undo group.
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self, let textView, self.textView === textView,
                          self.displayedChangeID == incomingID, let undo = textView.undoManager,
                          draft != self.parent.document.text else { return }
                    textView.breakUndoCoalescing()
                    self.registerDraft(draft, with: undo)
                }
                return
            }
            var updated = parent.document
            updated.text = textView.string
            displayedChangeID = updated.changeID
            parent.analysis.observe(text: updated.text, changeID: updated.changeID)
            parent.document = updated
            updateCursor()

            scheduleHighlight(text: updated.text)
        }

        // A draft is a whole-document replacement. Using insertText here
        // would coalesce its inverse with the previous input method edit.
        private func registerDraft(_ draft: String, with undo: UndoManager) {
            undo.registerUndo(withTarget: self) { editor in
                guard let view = editor.textView, let manager = view.undoManager,
                      !view.hasMarkedText() else { return }
                var doc = editor.parent.document
                editor.registerDraft(doc.text, with: manager)
                doc.text = draft
                editor.parent.document = doc
                editor.syncDocument()
            }
            undo.setActionName("恢复组字时的文稿")
        }

        func scheduleHighlight(text: String, full: Bool = false) {
            guard let view = textView, !view.hasMarkedText() else { return }
            highlightTask?.cancel()
            if full || dirtyRange == nil {
                dirtyRange = NSRange(location: 0, length: lines.length)
            }
            guard let edit = dirtyRange else { return }
            let revision = parent.analysis.revision
            var priorityOffset = min(view.selectedRange().location, max(0, lines.length - 1))
            if full, view.window != nil, !view.visibleRect.isEmpty,
               let layout = view.layoutManager, let container = view.textContainer {
                let visible = layout.glyphRange(forBoundingRectWithoutAdditionalLayout: view.visibleRect, in: container)
                if visible.length > 0 { priorityOffset = layout.characterIndexForGlyph(at: visible.location) }
            }
            highlightTask = Task.detached(priority: .userInitiated) { [weak self, scanner] in
                if !full { try? await Task.sleep(for: .milliseconds(60)) }
                guard !Task.isCancelled else { return }
                var next = scanner
                var patch = next.scan(text: text, dirtyRange: edit, revision: revision)
                guard !Task.isCancelled else { return }
                if let first = patch.batches.firstIndex(where: { NSLocationInRange(priorityOffset, $0.range) }) {
                    patch.batches.swapAt(0, first)
                }
                for batch in patch.batches {
                    guard !Task.isCancelled, await self?.apply(batch, covering: patch.range) == true else { return }
                    await Task.yield()
                }
                await self?.finishHighlight(next, revision: revision)
            }
        }

        private func apply(_ batch: HighlightPatch.Batch, covering range: NSRange) -> Bool {
            guard !Task.isCancelled, let textView, !textView.hasMarkedText(),
                  displayedChangeID == parent.document.changeID else { return false }
            // If a new edit interrupts this patch, repaint the entire affected
            // region before accepting the scanner as the next incremental base.
            dirtyRange = range
            return MarkdownSyntaxHighlighter.apply(
                batch, to: textView, revision: parent.analysis.revision, baseFontSize: currentFontSize
            )
        }

        private func finishHighlight(_ next: HighlightScanner, revision: UInt64) {
            guard !Task.isCancelled, let textView, !textView.hasMarkedText(),
                  revision == parent.analysis.revision else { return }
            scanner = next
            dirtyRange = nil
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
