import AppKit

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Check failed: \(message)\n".utf8))
        exit(1)
    }
}

@main
struct SyntaxHighlighterCheck {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        // A stalled match blocks the main thread, so enforce the deadline elsewhere.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
            FileHandle.standardError.write(Data("Check failed: syntax highlighting stalled\n".utf8))
            exit(1)
        }

        let fenced = "```markdown\n含有 `inline` 的示例\n```"
        let source = "正文 🙂\n\(fenced)\n结束 ``a`b`` 和 `code`。\n`未闭合"
        view.string = source
        let selection = NSRange(location: 1, length: 1)
        view.setSelectedRange(selection)
        MarkdownSyntaxHighlighter.apply(to: view)
        require(view.string == source, "highlighting must preserve the source")
        require(view.selectedRange() == selection, "highlighting must preserve selection")

        let storage = view.textStorage!
        let text = source as NSString
        func color(at offset: Int) -> NSColor {
            storage.attribute(.foregroundColor, at: offset, effectiveRange: nil) as! NSColor
        }
        let plain = color(at: 0)
        let code = color(at: text.range(of: "code").location)
        require(code != plain, "inline code must be highlighted")
        for span in [fenced, "``a`b``", "`code`"] {
            let range = text.range(of: span)
            for index in range.location..<NSMaxRange(range) {
                require(color(at: index) == code, "only a matching backtick run may close a span")
            }
            require(color(at: NSMaxRange(range)) == plain, "highlight must stop after the closing run")
        }
        require(color(at: text.length - 1) == plain, "unclosed code must not consume the rest of the text")

        view.string = "`"
        MarkdownSyntaxHighlighter.apply(to: view)
        require(color(at: 0) == plain, "typing the first backtick must leave it literal")
        testPatchMatchesFullScan()
        testIgnoreStalePatch()
        testMarkedTextUnchanged()
        testPlainTextCoalescing()
        print("Syntax highlighter checks passed.")
    }

    static func testPlainTextCoalescing() {
        var scanner = HighlightScanner()
        let source = String(repeating: "普通文本\n", count: 10000)
        let patch = scanner.scan(text: source, dirtyRange: NSRange(location: 0, length: source.utf16.count), revision: 1)
        require(patch.batches.count == 1, "plain text must not trigger repeated layout invalidations")
        let line = String(repeating: "中A", count: 12000)
        let full = NSRange(location: 0, length: line.utf16.count)
        _ = scanner.scan(text: line, dirtyRange: full, revision: 2)
        let edit = NSRange(location: full.length, length: 1)
        let appended = scanner.scan(text: line + "B", dirtyRange: edit, revision: 3)
        require(appended.batches.map(\.range) == [edit], "do not reset font fallbacks across an unchanged plain line")
        let heading = scanner.scan(text: "# " + line + "B", dirtyRange: NSRange(location: 0, length: 2), revision: 4)
        require(heading.batches.last?.spans.last?.style == .heading, "new heading must style the whole line")
        let removed = scanner.scan(text: line + "B", dirtyRange: NSRange(location: 0, length: 0), revision: 5)
        require(removed.batches.first?.range.length == full.length + 1, "removed heading must reset the whole line")
    }

    @MainActor static func testPatchMatchesFullScan() {
        let view = NSTextView()
        view.string = "# 标题\n\n```md\n一段 `text` 的代码\n```\n\n普通正文\n末行"
        var scanner = HighlightScanner()
        var rev: UInt64 = 1
        func update(_ edit: NSRange) -> NSRange {
            let patch = scanner.scan(text: view.string, dirtyRange: edit, revision: rev)
            for batch in patch.batches {
                require(MarkdownSyntaxHighlighter.apply(batch, to: view, revision: rev), "apply current patch")
            }
            let reference = NSTextView()
            reference.string = view.string
            MarkdownSyntaxHighlighter.apply(to: reference)
            for i in 0..<view.textStorage!.length {
                for key in [NSAttributedString.Key.font, .foregroundColor] {
                    let actual = view.textStorage!.attribute(key, at: i, effectiveRange: nil) as? NSObject
                    let expected = reference.textStorage!.attribute(key, at: i, effectiveRange: nil) as? NSObject
                    require(actual == expected, "incremental styles differ from full scan at \(i), revision \(rev)")
                }
            }
            return patch.range
        }
        _ = update(NSRange(location: 0, length: view.textStorage!.length))
        for (old, new) in [("普通", "更长的普通"), ("一段", "两行\n短"), ("```md", "md"),
                           ("md\n", "```md\n"), ("`text`", "text"), ("```\n\n", "``\n\n"),
                           ("末行", "末行\n# 末尾"), ("```md\n", "```md\n`inline` ")] {
            let range = (view.string as NSString).range(of: old)
            require(range.location != NSNotFound, "test edit target missing: \(old)")
            view.textStorage!.replaceCharacters(in: range, with: new)
            rev += 1
            let changed = update(NSRange(location: range.location, length: new.utf16.count))
            if rev == 2 { require(changed.length < view.textStorage!.length, "ordinary edits must stay local") }
        }
        let allLength = view.textStorage!.length
        view.textStorage!.replaceCharacters(in: NSRange(location: 0, length: allLength), with: "")
        rev += 1
        _ = update(NSRange(location: 0, length: 0))
        view.textStorage!.replaceCharacters(in: NSRange(location: 0, length: 0), with: "重新输入 `code` 内容")
        rev += 1
        _ = update(NSRange(location: 0, length: view.textStorage!.length))
    }

    @MainActor static func testIgnoreStalePatch() {
        let view = NSTextView()
        view.string = "# Title"
        var scanner = HighlightScanner()
        let patch = scanner.scan(text: view.string, dirtyRange: NSRange(location: 0, length: 7), revision: 1)
        let before = NSAttributedString(attributedString: view.textStorage!)
        require(!MarkdownSyntaxHighlighter.apply(patch.batches[0], to: view, revision: 2), "reject stale revision")
        require(view.textStorage!.isEqual(to: before), "stale patch must not touch storage")
    }

    @MainActor static func testMarkedTextUnchanged() {
        let view = NSTextView()
        view.setMarkedText("拼音", selectedRange: NSRange(location: 2, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        let before = NSAttributedString(attributedString: view.textStorage!)
        var scanner = HighlightScanner()
        let patch = scanner.scan(text: view.string, dirtyRange: view.markedRange(), revision: 1)
        require(!MarkdownSyntaxHighlighter.apply(patch.batches[0], to: view, revision: 1), "reject composition")
        require(view.hasMarkedText() && view.textStorage!.isEqual(to: before), "preserve IME text and styling")
    }
}
