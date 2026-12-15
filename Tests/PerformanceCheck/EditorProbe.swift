import AppKit

@MainActor
func editorProbe(_ fixture: Fixture, count: Int, warmups: Int, baseline: Bool) throws -> [Measurement] {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    view.isRichText = false
    view.font = .monospacedSystemFont(ofSize: 22, weight: .regular)
    view.layoutManager?.allowsNonContiguousLayout = true
    view.string = fixture.text
    let storage = view.textStorage!
    let source = storage.mutableString
    var rows: [Measurement] = []
    var checksum = 0

    // Keep verification, setup and the autorelease drain outside the measured interval.
    func measure(_ name: String, _ operation: (Int) -> Int) {
        var ms: [Double] = []
        for sample in -warmups..<count {
            autoreleasepool {
                let start = now()
                let value = operation(sample)
                let duration = elapsed(since: start)
                checksum &+= value
                if sample >= 0 { ms.append(duration) }
            }
        }
        rows.append(Measurement(fixture, name, warmups: warmups, ms: ms))
    }

    #if USE_LINE_INDEX
    var index: LineIndex?
    if !baseline {
        measure("lineIndex.build") { _ in LineIndex(source).lineCount }
        index = LineIndex(source)
    }
    #endif

    func position(_ offset: Int) -> CursorPosition {
        #if USE_LINE_INDEX
        if let index { return index.position(atUTF16: offset, in: source) }
        #endif
        let prefix = (view.string as NSString).substring(to: offset)
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        return CursorPosition(line: max(1, lines.count), column: (lines.last?.count ?? 0) + 1)
    }

    guard position(source.length).line == fixture.lines else {
        throw BenchmarkError.invalid("Unexpected cursor line for \(fixture.name)")
    }
    measure("cursor.end") { n in
        let result = position(source.length - abs(n % 3))
        return result.line + result.column
    }
    measure("outline.full") { _ in MarkdownOutlineParser.headings(in: fixture.text).count }
    // Keep the pre-optimization algorithm as a stable comparison point.
    measure("statistics.full") { _ in
        fixture.text.count + fixture.text.split { $0.isWhitespace || $0.isPunctuation }.count
    }
    #if USE_DOCUMENT_ANALYSIS
    measure("analysis.snapshot") { _ in
        let result = DocumentSnapshot(text: fixture.text, revision: 1)
        return result.headings.count + result.characterCount + result.wordCount
    }
    #endif

    // Exercise committed edits only. No SwiftUI bindings, IME, undo manager or screen painting.
    for (name, offset) in [("start", 0), ("middle", source.length / 2), ("end", source.length)] {
        let insertion = NSRange(location: offset, length: 0)
        let removal = NSRange(location: offset, length: 1)
        var samples: [Double] = []
        for n in -warmups..<count {
            let start = now()
            storage.replaceCharacters(in: insertion, with: "甲")
            #if USE_LINE_INDEX
            index?.replace(insertion, with: "甲", in: storage.mutableString)
            #endif
            let duration = elapsed(since: start)
            if n >= 0 { samples.append(duration) }
            storage.replaceCharacters(in: removal, with: "")
            #if USE_LINE_INDEX
            index?.replace(removal, with: "", in: storage.mutableString)
            #endif
        }
        guard view.string == fixture.text else { throw BenchmarkError.invalid("Edit mismatch") }
        rows.append(Measurement(fixture, "storage.insert.\(name)", warmups: warmups, ms: samples))
    }
    let end = NSRange(location: source.length - 1, length: 1)
    measure("replaceAndHighlight.full") { n in
        storage.replaceCharacters(in: end, with: n.isMultiple(of: 2) ? "A" : "B")
        MarkdownSyntaxHighlighter.apply(to: view, baseFontSize: 22)
        return storage.length
    }
    #if USE_HIGHLIGHT_SCANNER
    // Seed from the already highlighted text. This synchronous microbenchmark
    // measures both scanning and application, not the live editor's main-thread work.
    var scanner = HighlightScanner()
    _ = scanner.scan(text: storage.string, dirtyRange: NSRange(location: 0, length: storage.length), revision: 0)
    var revision: UInt64 = 0
    var applied = true
    measure("replaceAndHighlight.incremental") { _ in
        revision += 1
        storage.replaceCharacters(in: end, with: revision.isMultiple(of: 2) ? "C" : "D")
        let patch = scanner.scan(text: storage.string, dirtyRange: end, revision: revision)
        for batch in patch.batches {
            if !MarkdownSyntaxHighlighter.apply(batch, to: view, revision: revision, baseFontSize: 22) {
                applied = false
            }
        }
        return patch.range.length
    }
    guard applied else { throw BenchmarkError.invalid("Highlight patch rejected") }
    #endif
    guard checksum > 0, storage.length == source.length else {
        throw BenchmarkError.invalid("Invalid editor probe \(fixture.name)")
    }
    return rows
}
