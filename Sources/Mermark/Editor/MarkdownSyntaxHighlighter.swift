import AppKit

@MainActor
enum MarkdownSyntaxHighlighter {
    // Synchronous reference path for fixtures and benchmarks. Live editors
    // prepare their patches off the main thread and apply one batch at a time.
    static func apply(to textView: NSTextView, baseFontSize: Double = 13) {
        guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
        var scanner = HighlightScanner()
        let patch = scanner.scan(text: storage.string, dirtyRange: NSRange(location: 0, length: storage.length), revision: 0)
        for batch in patch.batches {
            apply(batch, to: textView, revision: 0, baseFontSize: baseFontSize)
        }
    }

    @discardableResult
    static func apply(_ batch: HighlightPatch.Batch, to textView: NSTextView,
                      revision: UInt64, baseFontSize: Double = 13) -> Bool {
        guard batch.revision == revision, batch.range.length > 0, !textView.hasMarkedText(),
              let storage = textView.textStorage, NSMaxRange(batch.range) <= storage.length
        else { return false }
        let size = CGFloat(baseFontSize)
        let baseFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let baseColor = isDark
            ? NSColor(srgbRed: 0.79, green: 0.82, blue: 0.85, alpha: 1)
            : NSColor(srgbRed: 0.14, green: 0.16, blue: 0.18, alpha: 1)
        let blue = isDark
            ? NSColor(srgbRed: 0.47, green: 0.75, blue: 1.00, alpha: 1)
            : NSColor(srgbRed: 0.03, green: 0.31, blue: 0.68, alpha: 1)
        let purple = isDark
            ? NSColor(srgbRed: 0.82, green: 0.66, blue: 1.00, alpha: 1)
            : NSColor(srgbRed: 0.51, green: 0.31, blue: 0.87, alpha: 1)
        let orange = isDark
            ? NSColor(srgbRed: 1.00, green: 0.65, blue: 0.35, alpha: 1)
            : NSColor(srgbRed: 0.59, green: 0.29, blue: 0.00, alpha: 1)
        let green = isDark
            ? NSColor(srgbRed: 0.49, green: 0.91, blue: 0.53, alpha: 1)
            : NSColor(srgbRed: 0.10, green: 0.50, blue: 0.22, alpha: 1)
        let pink = isDark
            ? NSColor(srgbRed: 1.00, green: 0.48, blue: 0.45, alpha: 1)
            : NSColor(srgbRed: 0.81, green: 0.13, blue: 0.18, alpha: 1)
        let teal = isDark
            ? NSColor(srgbRed: 0.35, green: 0.82, blue: 0.85, alpha: 1)
            : NSColor(srgbRed: 0.00, green: 0.45, blue: 0.48, alpha: 1)

        let base: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: baseColor]
        if batch.spans.isEmpty {
            var effective = NSRange()
            let attributes = storage.attributes(at: batch.range.location, effectiveRange: &effective)
            if NSMaxRange(effective) >= NSMaxRange(batch.range),
               attributes[.font] as? NSFont == baseFont,
               attributes[.foregroundColor] as? NSColor == baseColor {
                return true
            }
        }
        storage.beginEditing()
        if textView.isRichText {
            storage.addAttributes(base, range: batch.range)
        } else {
            // Reset the editor's styles in one operation. Merging attributes
            // walks and rewrites every font-fallback run in mixed-script text.
            storage.setAttributes(base, range: batch.range)
        }
        for span in batch.spans {
            let color: NSColor
            switch span.style {
            case .heading:
                color = blue
                storage.addAttribute(.font, value: boldFont, range: span.range)
            case .purple: color = purple
            case .list: color = orange
            case .green: color = green
            case .code: color = pink
            case .link: color = blue
            case .table: color = teal
            }
            storage.addAttribute(.foregroundColor, value: color, range: span.range)
        }
        storage.endEditing()
        if NSLocationInRange(textView.selectedRange().location, batch.range)
            || NSMaxRange(batch.range) == storage.length {
            textView.typingAttributes = base
        }
        return true
    }
}
