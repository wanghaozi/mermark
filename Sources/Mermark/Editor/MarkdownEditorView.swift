import AppKit
import SwiftUI

/// Sends preview positions directly to the mounted AppKit editor.
@MainActor
final class EditorScrollController {
    fileprivate weak var editor: MarkdownEditorView.Coordinator?

    func scroll(to position: SourceScrollPosition) {
        editor?.queueSourceScroll(to: position)
    }
}

struct MarkdownEditorView: NSViewRepresentable {
    @Binding var document: MarkdownDocument
    @Environment(\.colorScheme) private var colorScheme
    let analysis: DocumentAnalysis
    @Binding var cursor: CursorPosition
    @Binding var scrollRequest: HeadingNavigationRequest?
    var scrollController: EditorScrollController? = nil
    var fontSize: Double
    var lineWrappingEnabled: Bool
    var isScrollSyncEnabled: Bool
    var theme: AppTheme = .githubLight
    var onSourceScroll: ((SourceScrollPosition) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        makeEditor(coordinator: context.coordinator, colorScheme: colorScheme)
    }

    func makeEditor(coordinator: Coordinator, colorScheme: ColorScheme) -> NSScrollView {
        let initialEditorSize = NSSize(width: 640, height: 480)
        let scrollView = NSScrollView(frame: NSRect(origin: .zero, size: initialEditorSize))
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = NSTextView(usingTextLayoutManager: true)
        textView.setFrameSize(initialEditorSize)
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
        coordinator.currentFontSize = fontSize
        (textView.textLayoutManager?.textContentManager as? NSTextContentStorage)?.delegate = coordinator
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
        textView.string = document.text

        scrollView.documentView = textView
        coordinator.attach(textView)
        coordinator.colorScheme = colorScheme
        coordinator.applyTheme(theme, to: scrollView, textView: textView)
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
        if context.coordinator.parent.scrollController !== scrollController {
            context.coordinator.connectScrollController(scrollController)
        }
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.configureUndoLimit(for: textView)
        context.coordinator.observeScrollView(scrollView)

        if context.coordinator.lineWrappingEnabled != lineWrappingEnabled {
            context.coordinator.configureLineWrapping(lineWrappingEnabled, in: scrollView)
        }

        let themeChanged = context.coordinator.currentThemeID != theme.id
        if themeChanged {
            context.coordinator.applyTheme(theme, to: scrollView, textView: textView)
        }

        if !textView.hasMarkedText(),
           themeChanged || context.coordinator.colorScheme != colorScheme || abs(context.coordinator.currentFontSize - fontSize) > 0.01 {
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
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate,
                             @preconcurrency NSTextStorageDelegate, @preconcurrency NSTextContentStorageDelegate {
        private static let longParagraphThreshold = 32_768
        private static let defaultUndoLevels = 100
        private static let hanCharacters = CharacterSet(charactersIn: "\u{4E00}"..."\u{9FFF}")
        var parent: MarkdownEditorView
        var displayedChangeID: UUID?
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        private var lines = LineIndex("")
        private var scanner = HighlightScanner()
        private var dirtyRange: NSRange?
        private var pendingHistoryEdit = false
        private var highlightTask: Task<Void, Never>?
        private var scrollBoundsObserver: NSObjectProtocol?
        private var scrollReportScheduled = false
        private var lastReportedScrollY: CGFloat?
        private var lastReportedSourcePosition: SourceScrollPosition?
        private var isApplyingSourceScroll = false
        private var nextSourcePosition: SourceScrollPosition?
        private var sourceScrollScheduled = false
        private weak var scrollController: EditorScrollController?
        var lastHandledRequestID: UUID?
        var currentFontSize: Double = 13
        var colorScheme: ColorScheme?
        var currentThemeID: AppThemeID?
        var lineWrappingEnabled = true

        func applyTheme(_ theme: AppTheme, to scrollView: NSScrollView, textView: NSTextView) {
            currentThemeID = theme.id
            let bg = theme.editorBackground.nsColor
            scrollView.backgroundColor = bg
            textView.backgroundColor = bg
            textView.textColor = theme.syntax.base.nsColor
            textView.insertionPointColor = theme.accent.nsColor
            textView.selectedTextAttributes = [.backgroundColor: theme.editorSelection.nsColor]
        }

        init(parent: MarkdownEditorView) {
            self.parent = parent
        }

        func attach(_ view: NSTextView) {
            textView = view
            connectScrollController(parent.scrollController)
            displayedChangeID = parent.document.changeID
            parent.analysis.observe(text: parent.document.text, changeID: parent.document.changeID)
            lines = LineIndex(view.string as NSString)
            view.textStorage?.delegate = self
            view.delegate = self
            configureUndoLimit(for: view)
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(historyDidChange(_:)),
                               name: .NSUndoManagerDidUndoChange, object: nil)
            center.addObserver(self, selector: #selector(historyDidChange(_:)),
                               name: .NSUndoManagerDidRedoChange, object: nil)
        }

        func configureUndoLimit(for view: NSTextView) {
            if let undo = view.undoManager, undo.levelsOfUndo == 0 {
                undo.levelsOfUndo = Self.defaultUndoLevels
            }
        }

        func detach() {
            highlightTask?.cancel()
            highlightTask = nil
            connectScrollController(nil)
            NotificationCenter.default.removeObserver(self, name: .NSUndoManagerDidUndoChange, object: nil)
            NotificationCenter.default.removeObserver(self, name: .NSUndoManagerDidRedoChange, object: nil)
            pendingHistoryEdit = false
            lines = LineIndex("")
            scanner = HighlightScanner()
            dirtyRange = nil
            nextSourcePosition = nil
            (textView?.textLayoutManager?.textContentManager as? NSTextContentStorage)?.delegate = nil
            textView?.textStorage?.delegate = nil
            textView?.delegate = nil
            textView = nil
        }

        func connectScrollController(_ controller: EditorScrollController?) {
            if scrollController?.editor === self { scrollController?.editor = nil }
            scrollController = controller
            controller?.editor = self
            nextSourcePosition = nil
        }

        func textContentStorage(_ content: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
            guard range.length >= Self.longParagraphThreshold, let source = content.attributedString,
                  (source.string as NSString).rangeOfCharacter(from: Self.hanCharacters, range: range).location != NSNotFound
            else { return nil }

            // An unusually long paragraph with alternating CJK and Latin
            // characters can stall Core Text as it adjusts spacing between
            // font runs. Use one font with both scripts for its layout only.
            let firstFont = source.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
            let bold = firstFont == .monospacedSystemFont(ofSize: currentFontSize, weight: .semibold)
            guard let font = NSFont(name: bold ? "PingFangSC-Semibold" : "PingFangSC-Regular",
                                    size: currentFontSize) else { return nil }
            let paragraph = NSMutableAttributedString(attributedString: source.attributedSubstring(from: range))
            paragraph.addAttribute(.font, value: font, range: NSRange(location: 0, length: range.length))
            return NSTextParagraph(attributedString: paragraph)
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
            if let undo = textView?.undoManager, undo.isUndoing || undo.isRedoing {
                pendingHistoryEdit = true
            }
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
            guard parent.isScrollSyncEnabled else {
                stopObservingScrollView()
                return
            }
            guard self.scrollView !== scrollView || scrollBoundsObserver == nil else { return }
            stopObservingScrollView()
            self.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollBoundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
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
            lastReportedScrollY = nil
            lastReportedSourcePosition = nil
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
        }

        @objc private func historyDidChange(_ notification: Notification) {
            guard pendingHistoryEdit, let textView, let undo = textView.undoManager,
                  notification.object as? UndoManager === undo else { return }
            // TextKit 2 changes the storage on undo without always sending
            // NSText.didChangeNotification. Publish after the group completes.
            textDidChange(notification)
        }

        func textDidChange(_ notification: Notification) {
            pendingHistoryEdit = false
            guard let textView else { return }
            configureUndoLimit(for: textView)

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
                MainActor.assumeIsolated {
                    guard let view = editor.textView, let manager = view.undoManager,
                          !view.hasMarkedText() else { return }
                    var doc = editor.parent.document
                    editor.registerDraft(doc.text, with: manager)
                    doc.text = draft
                    editor.parent.document = doc
                    editor.syncDocument()
                }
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
            if full, view.window != nil, !view.visibleRect.isEmpty {
                if let layout = view.textLayoutManager {
                    if let start = layout.textViewportLayoutController.viewportRange?.location,
                       let content = layout.textContentManager {
                        let offset = content.offset(from: content.documentRange.location, to: start)
                        if offset != NSNotFound { priorityOffset = offset }
                    }
                } else if let layout = view.layoutManager, let container = view.textContainer {
                    let visible = layout.glyphRange(forBoundingRectWithoutAdditionalLayout: view.visibleRect, in: container)
                    if visible.length > 0 { priorityOffset = layout.characterIndexForGlyph(at: visible.location) }
                }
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
                batch, to: textView, revision: parent.analysis.revision, baseFontSize: currentFontSize, theme: parent.theme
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [weak self] in
                guard let self else { return }
                self.scrollReportScheduled = false
                self.reportSourceScrollPosition()
            }
        }

        private func reportSourceScrollPosition() {
            guard parent.isScrollSyncEnabled,
                  !isApplyingSourceScroll,
                  let y = scrollView?.contentView.bounds.minY,
                  lastReportedScrollY.map({ abs($0 - y) >= 0.5 }) ?? true,
                  let position = currentSourceScrollPosition()
            else { return }
            lastReportedScrollY = y
            if let last = lastReportedSourcePosition, last.line == position.line,
               abs(last.fraction - position.fraction) < 0.005 { return }
            lastReportedSourcePosition = position
            parent.onSourceScroll?(position)
        }

        private func currentSourceScrollPosition() -> SourceScrollPosition? {
            guard let textView, let scrollView, let source = textView.textStorage?.mutableString else { return nil }

            guard source.length > 0 else { return SourceScrollPosition(line: 1) }
            let clipView = scrollView.contentView
            let documentY = max(0, clipView.bounds.minY - textView.textContainerOrigin.y)
            if let layout = textView.textLayoutManager {
                guard let content = layout.textContentManager,
                      let viewport = layout.textViewportLayoutController.viewportRange else { return nil }
                // Use the fragments already laid out for this viewport.
                // A point query can ask TextKit for layout during a scroll.
                var fragment: NSTextLayoutFragment?
                layout.enumerateTextLayoutFragments(from: viewport.location) { candidate in
                    if candidate.rangeInElement.location.compare(viewport.endLocation) != .orderedAscending {
                        return false
                    }
                    if candidate.state == .layoutAvailable, candidate.layoutFragmentFrame.maxY > documentY {
                        fragment = candidate
                        return false
                    }
                    return true
                }
                guard let fragment else { return nil }
                let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
                guard offset != NSNotFound else { return nil }
                let frame = fragment.layoutFragmentFrame
                let fraction = (documentY - frame.minY) / max(frame.height, 1)
                return SourceScrollPosition(line: lines.line(atUTF16: offset), fraction: fraction)
            }

            guard let textContainer = textView.textContainer, let layoutManager = textView.layoutManager else { return nil }
            let glyphRange = layoutManager.glyphRange(
                forBoundingRect: NSRect(
                    x: 0,
                    y: documentY,
                    width: max(textContainer.size.width, 1),
                    height: 1
                ),
                in: textContainer
            )
            guard glyphRange.length > 0 else { return nil }
            let characterIndex = min(
                layoutManager.characterIndexForGlyph(at: glyphRange.location),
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
            guard let textView, line > 0, let string = textView.textStorage?.mutableString else { return }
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

        fileprivate func queueSourceScroll(to position: SourceScrollPosition) {
            guard parent.isScrollSyncEnabled, textView != nil else { return }
            nextSourcePosition = position
            guard !sourceScrollScheduled else { return }
            sourceScrollScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.sourceScrollScheduled = false
                let position = self.nextSourcePosition
                self.nextSourcePosition = nil
                guard self.parent.isScrollSyncEnabled, let position else { return }
                self.scroll(toSourcePosition: position)
            }
        }

        private func scroll(toSourcePosition position: SourceScrollPosition) {
            guard let string = textView?.textStorage?.mutableString, string.length > 0 else { return }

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
            if let scrollView = textView.enclosingScrollView, let lineRect = lineRect(for: lineRange, in: textView) {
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

                if !highlight, abs(clipView.bounds.minY - targetY) < 0.5 { return }
                isApplyingSourceScroll = true
                lastReportedScrollY = nil
                lastReportedSourcePosition = nil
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

        private func lineRect(for range: NSRange, in view: NSTextView) -> NSRect? {
            if let layout = view.textLayoutManager, let content = layout.textContentManager,
               let start = content.location(content.documentRange.location, offsetBy: range.location) {
                if let fragment = layout.textLayoutFragment(for: start), fragment.state == .layoutAvailable {
                    return fragment.layoutFragmentFrame
                }
                // Ask only for the destination paragraph. A request for the
                // entire container lays out unrelated pages synchronously.
                layout.ensureLayout(for: NSTextRange(location: start))
                return layout.textLayoutFragment(for: start)?.layoutFragmentFrame
            }
            guard view.textLayoutManager == nil, let layout = view.layoutManager,
                  let container = view.textContainer else { return nil }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            return layout.boundingRect(forGlyphRange: glyphs, in: container)
        }
    }
}
