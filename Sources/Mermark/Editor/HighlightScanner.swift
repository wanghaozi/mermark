import Foundation

struct HighlightPatch: Sendable {
    enum Style: Sendable { case heading, purple, list, green, code, link, table }
    struct Span: Sendable {
        let range: NSRange
        let style: Style
    }
    struct Batch: Sendable {
        let revision: UInt64
        let range: NSRange
        var spans: [Span] = []
    }
    let range: NSRange
    var batches: [Batch]
}

/// Value semantics let a cancelled worker discard its tentative state. Only
/// the scanner for the last completely applied patch becomes the next base.
struct HighlightScanner: Sendable {
    private struct Rule: Sendable {
        let regex: NSRegularExpression
        let style: HighlightPatch.Style
        init(_ pattern: String, _ style: HighlightPatch.Style) {
            regex = try! NSRegularExpression(pattern: pattern)
            self.style = style
        }
    }

    // Only code spans may cross line boundaries. Horizontal whitespace is
    // intentional: \s would let a list marker or a blank line style its neighbor.
    private static let rules = [
        Rule(#"(?m)^#{1,6}\h+.*$"#, .heading),
        Rule(#"(?m)^\h*(?:```|~~~).*$"#, .purple),
        Rule(#"(?m)^\h*(?:[-+*]|\d+\.)\h+"#, .list),
        Rule(#"(?m)^\h*>\h?"#, .green),
        Rule(#"(?<!`)(`++)(?:[^`]++|(?!\1(?!`))`++)*+\1(?!`)"#, .code),
        Rule(#"!?\[[^\[\]\v]*+\]\([^\)\v]++\)"#, .link),
        Rule(#"(?m)^\h*\|.*\|\h*$"#, .table),
        Rule(#"(?m)^\h*(?:graph|flowchart|sequenceDiagram|classDiagram|stateDiagram(?:-v2)?|erDiagram|gantt|pie|mindmap|timeline)\b.*$"#, .purple),
        Rule(#"-->|---|-.->|==>"#, .green)
    ]

    private var previousLength: Int?
    private var backtickOffsets: [Int] = []
    private var codeRanges: [NSRange] = []
    private var wasPlain = false
    private static let batchSize = 8192

    mutating func scan(text: String, dirtyRange: NSRange, revision: UInt64) -> HighlightPatch {
        let source = text as NSString
        let full = NSRange(location: 0, length: source.length)
        let local = localRange(for: dirtyRange, in: source)
        let range = local ?? full
        let fragment = range == full ? text : source.substring(with: range)
        var batches = stride(from: range.location, to: NSMaxRange(range), by: Self.batchSize).map {
            HighlightPatch.Batch(revision: revision, range: NSRange(
                location: $0, length: min(Self.batchSize, NSMaxRange(range) - $0)
            ))
        }

        func append(_ span: NSRange, _ style: HighlightPatch.Style) {
            guard span.length > 0 else { return }
            let first = (span.location - range.location) / Self.batchSize
            let last = (NSMaxRange(span) - 1 - range.location) / Self.batchSize
            for index in first...last {
                let clipped = NSIntersectionRange(span, batches[index].range)
                batches[index].spans.append(.init(range: clipped, style: style))
            }
        }

        for rule in Self.rules {
            if Task.isCancelled { break }
            if rule.style == .code {
                if local != nil {
                    for code in codeRanges where NSIntersectionRange(range, code).length > 0 {
                        append(NSIntersectionRange(range, code), .code)
                    }
                    continue
                }
                codeRanges.removeAll(keepingCapacity: true)
            }
            rule.regex.enumerateMatches(in: fragment,
                                        range: NSRange(location: 0, length: range.length)) { match, _, stop in
                if Task.isCancelled { stop.pointee = true; return }
                guard let match else { return }
                let span = NSRange(location: match.range.location + range.location, length: match.range.length)
                if rule.style == .code { codeRanges.append(span) }
                append(span, rule.style)
            }
        }
        if local == nil, !Task.isCancelled {
            backtickOffsets = Self.collectBacktickOffsets(in: source)
        }
        previousLength = source.length
        // A plain document can still have many AppKit font fallback runs.
        // Rewriting even one unchanged line can invalidate all of those runs.
        // Only a whole-document scan can establish this invariant again.
        let plain = batches.allSatisfy { $0.spans.isEmpty }
        if local != nil, wasPlain, plain, dirtyRange.length < range.length {
            return HighlightPatch(range: dirtyRange, batches: dirtyRange.length == 0 ? [] : [
                .init(revision: revision, range: dirtyRange)
            ])
        }
        wasPlain = range == full && plain
        // Repeatedly invalidating layout for thousands of adjacent plain
        // ranges is more expensive than one attribute run for the whole gap.
        var compact: [HighlightPatch.Batch] = []
        for batch in batches {
            if batch.spans.isEmpty, compact.last?.spans.isEmpty == true {
                let prior = compact.removeLast()
                compact.append(.init(revision: revision, range: NSUnionRange(prior.range, batch.range)))
            } else {
                compact.append(batch)
            }
        }
        return HighlightPatch(range: range, batches: compact)
    }

    // A change to a backtick run can change pairings arbitrarily far away.
    // Otherwise the old pairs still hold, including across a split/joined line.
    private mutating func localRange(for edit: NSRange, in text: NSString) -> NSRange? {
        guard let oldLength = previousLength, edit.location != NSNotFound,
              NSMaxRange(edit) <= text.length else { return nil }
        let delta = text.length - oldLength
        guard edit.length >= delta else { return nil }
        let start = max(0, edit.location - 1)
        let end = min(text.length, NSMaxRange(edit) + 1)
        let changed = NSRange(location: start, length: end - start)
        let replaced = NSRange(location: start, length: changed.length - delta)
        guard text.range(of: "`", options: .literal, range: changed).location == NSNotFound,
              !hasBacktick(in: replaced)
        else { return nil }
        if delta != 0 {
            let oldEditEnd = NSMaxRange(edit) - delta
            for i in codeRanges.indices {
                if codeRanges[i].location >= oldEditEnd {
                    codeRanges[i].location += delta
                } else if NSMaxRange(codeRanges[i]) > edit.location {
                    codeRanges[i].length += delta
                }
            }
            let firstToShift = lowerBound(for: oldEditEnd)
            for i in firstToShift..<backtickOffsets.count {
                backtickOffsets[i] += delta
            }
        }
        return text.lineRange(for: changed)
    }

    private func lowerBound(for offset: Int) -> Int {
        var lo = 0
        var hi = backtickOffsets.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if backtickOffsets[mid] < offset {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo
    }

    private func hasBacktick(in range: NSRange) -> Bool {
        guard range.length > 0 else { return false }
        let index = lowerBound(for: range.location)
        return index < backtickOffsets.count && backtickOffsets[index] < NSMaxRange(range)
    }

    private static func collectBacktickOffsets(in text: NSString) -> [Int] {
        let length = text.length
        guard length > 0 else { return [] }
        var offsets: [Int] = []
        let chunkSize = min(length, 4096)
        var units = [unichar](repeating: 0, count: chunkSize)
        for base in stride(from: 0, to: length, by: chunkSize) {
            let count = min(chunkSize, length - base)
            text.getCharacters(&units, range: NSRange(location: base, length: count))
            for i in 0..<count where units[i] == 0x60 {
                offsets.append(base + i)
            }
        }
        return offsets
    }
}
