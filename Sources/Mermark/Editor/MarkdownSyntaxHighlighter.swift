import AppKit

enum MarkdownSyntaxHighlighter {
    private struct Rule {
        let pattern: String
        let options: NSRegularExpression.Options
        let attributes: [NSAttributedString.Key: Any]
        let captureGroup: Int

        init(
            _ pattern: String,
            options: NSRegularExpression.Options = [],
            attributes: [NSAttributedString.Key: Any],
            captureGroup: Int = 0
        ) {
            self.pattern = pattern
            self.options = options
            self.attributes = attributes
            self.captureGroup = captureGroup
        }
    }

    @MainActor
    static func apply(to textView: NSTextView, baseFontSize: Double = 13) {
        // AppKit keeps an IME composition as a marked range inside the text
        // storage. Replacing attributes while that range is active can make
        // the Chinese/Japanese/Korean candidate text disappear or cancel the
        // composition, so wait until the committed text change arrives.
        guard !textView.hasMarkedText() else { return }
        guard let storage = textView.textStorage else { return }
        let source = storage.string
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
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

        let rules = [
            Rule(
                #"(?m)^(#{1,6})(\s+.*)$"#,
                attributes: [.foregroundColor: blue, .font: boldFont]
            ),
            Rule(
                #"(?m)^\s*(```|~~~).*$"#,
                attributes: [.foregroundColor: purple]
            ),
            Rule(
                #"(?m)^\s*(?:[-+*]|\d+\.)\s+"#,
                attributes: [.foregroundColor: orange]
            ),
            Rule(
                #"(?m)^\s*>\s?"#,
                attributes: [.foregroundColor: green]
            ),
            Rule(
                #"(`+)([^`]|(?!(?<!`)\1(?!`)))*?\1"#,
                attributes: [.foregroundColor: pink]
            ),
            Rule(
                #"!?\[[^\]]*\]\([^\)]+\)"#,
                attributes: [.foregroundColor: blue]
            ),
            Rule(
                #"(?m)^\s*\|.*\|\s*$"#,
                attributes: [.foregroundColor: teal]
            ),
            Rule(
                #"(?m)^\s*(?:graph|flowchart|sequenceDiagram|classDiagram|stateDiagram(?:-v2)?|erDiagram|gantt|pie|mindmap|timeline)\b.*$"#,
                attributes: [.foregroundColor: purple]
            ),
            Rule(
                #"-->|---|-.->|==>"#,
                attributes: [.foregroundColor: green]
            )
        ]

        let selectedRanges = textView.selectedRanges
        storage.beginEditing()
        storage.setAttributes(
            [
                .font: baseFont,
                .foregroundColor: baseColor
            ],
            range: fullRange
        )

        for rule in rules {
            guard let expression = try? NSRegularExpression(pattern: rule.pattern, options: rule.options) else {
                continue
            }
            expression.enumerateMatches(in: source, range: fullRange) { match, _, _ in
                guard let match else { return }
                let range = match.range(at: rule.captureGroup)
                guard range.location != NSNotFound else { return }
                storage.addAttributes(rule.attributes, range: range)
            }
        }

        storage.endEditing()
        textView.selectedRanges = selectedRanges
        textView.typingAttributes = [
            .font: baseFont,
            .foregroundColor: baseColor
        ]
    }
}
