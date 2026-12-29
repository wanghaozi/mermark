import AppKit

@MainActor
enum MarkdownSyntaxHighlighter {
    // Synchronous reference path for fixtures and benchmarks. Live editors
    // prepare their patches off the main thread and apply one batch at a time.
    static func apply(to textView: NSTextView, baseFontSize: Double = 13, theme: AppTheme? = nil) {
        guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
        var scanner = HighlightScanner()
        let patch = scanner.scan(text: storage.string, dirtyRange: NSRange(location: 0, length: storage.length), revision: 0)
        for batch in patch.batches {
            apply(batch, to: textView, revision: 0, baseFontSize: baseFontSize, theme: theme)
        }
    }

    private struct Palette {
        let themeID: AppThemeID
        let fontSize: Double
        let baseFont: NSFont
        let boldFont: NSFont
        let baseColor: NSColor
        let blue: NSColor
        let purple: NSColor
        let orange: NSColor
        let green: NSColor
        let pink: NSColor
        let teal: NSColor
        let baseAttributes: [NSAttributedString.Key: Any]

        init(theme: AppTheme, fontSize: Double) {
            self.themeID = theme.id
            self.fontSize = fontSize
            let size = CGFloat(fontSize)
            baseFont = .monospacedSystemFont(ofSize: size, weight: .regular)
            boldFont = .monospacedSystemFont(ofSize: size, weight: .semibold)
            baseColor = theme.syntax.base.nsColor
            blue = theme.syntax.heading.nsColor
            purple = theme.syntax.purple.nsColor
            orange = theme.syntax.list.nsColor
            green = theme.syntax.green.nsColor
            pink = theme.syntax.code.nsColor
            teal = theme.syntax.table.nsColor
            baseAttributes = [.font: baseFont, .foregroundColor: baseColor]
        }
    }

    private static var cachedPalette: Palette?

    private static func palette(theme: AppTheme, fontSize: Double) -> Palette {
        if let cached = cachedPalette,
           cached.themeID == theme.id,
           abs(cached.fontSize - fontSize) <= 0.01 {
            return cached
        }
        let next = Palette(theme: theme, fontSize: fontSize)
        cachedPalette = next
        return next
    }

    @discardableResult
    static func apply(_ batch: HighlightPatch.Batch, to textView: NSTextView,
                      revision: UInt64, baseFontSize: Double = 13, theme: AppTheme? = nil) -> Bool {
        guard batch.revision == revision, batch.range.length > 0, !textView.hasMarkedText(),
              let storage = textView.textStorage, NSMaxRange(batch.range) <= storage.length
        else { return false }
        let resolvedTheme: AppTheme
        if let theme {
            resolvedTheme = theme
        } else {
            let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            resolvedTheme = isDark ? .githubDark : .githubLight
        }
        let palette = palette(theme: resolvedTheme, fontSize: baseFontSize)
        let baseFont = palette.baseFont
        let boldFont = palette.boldFont
        let baseColor = palette.baseColor
        let base = palette.baseAttributes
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
                color = palette.blue
                storage.addAttribute(.font, value: boldFont, range: span.range)
            case .purple: color = palette.purple
            case .list: color = palette.orange
            case .green: color = palette.green
            case .code: color = palette.pink
            case .link: color = resolvedTheme.syntax.link.nsColor
            case .table: color = palette.teal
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
