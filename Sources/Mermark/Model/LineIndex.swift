import Foundation

/// One-based lines and columns, with zero-based UTF-16 offsets for AppKit.
struct LineIndex {
    private var starts: [Int]
    private(set) var length: Int
    var lineCount: Int { starts.count }

    init(_ text: NSString) {
        length = text.length
        starts = [0]
        Self.appendBreaks(in: text, range: 0..<length, to: &starts)
    }

    func start(ofLine line: Int) -> Int {
        starts[min(max(1, line), lineCount) - 1]
    }

    func line(atUTF16 offset: Int) -> Int {
        var low = 1
        var high = lineCount
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= offset {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    func position(atUTF16 offset: Int, in text: NSString) -> CursorPosition {
        var end = min(max(0, offset), text.length)
        let number = line(atUTF16: end)
        let start = starts[number - 1]
        // A caret between CR and LF is still at the end of the previous line.
        if end > start, text.character(at: end - 1) == 0x0D { end -= 1 }
        let range = NSRange(location: start, length: end - start)
        if range.length > 4096, Self.hasSimpleColumns(in: text, range: range) {
            return CursorPosition(line: number, column: range.length + 1)
        }
        return CursorPosition(line: number, column: text.substring(with: range).count + 1)
    }

    // For very long unwrapped lines, avoid allocating the entire prefix.
    // Only these standalone scalars are known to have one column per UTF-16
    // unit here. Even a single combining mark requires counting full clusters.
    private static func hasSimpleColumns(in text: NSString, range: NSRange) -> Bool {
        var buffer = [unichar](repeating: 0, count: 4096)
        for base in stride(from: range.location, to: NSMaxRange(range), by: buffer.count) {
            let n = min(buffer.count, NSMaxRange(range) - base)
            text.getCharacters(&buffer, range: NSRange(location: base, length: n))
            for i in 0..<n {
                let unit = buffer[i]
                if unit > 0x7F && !(0x4E00...0x9FFF).contains(unit) { return false }
            }
        }
        return true
    }

    mutating func replace(_ oldRange: NSRange, with replacement: String, in updatedText: NSString) {
        guard oldRange.location >= 0, oldRange.location <= length,
              oldRange.length >= 0, oldRange.length <= length - oldRange.location else {
            self = LineIndex(updatedText)
            return
        }
        let newRange = NSRange(location: oldRange.location, length: replacement.utf16.count)
        update(editedRange: newRange, changeInLength: newRange.length - oldRange.length, in: updatedText)
    }

    /// NSTextStorage reports the range *after* editing. The unchanged suffix
    /// has the same length on both sides of the edit, even for batched edits.
    mutating func update(editedRange: NSRange, changeInLength delta: Int, in text: NSString) {
        let start = editedRange.location
        guard start >= 0, start <= text.length,
              editedRange.length >= 0, editedRange.length <= text.length - start,
              text.length - length == delta, editedRange.length >= delta,
              start != 0 || editedRange.length != text.length else {
            self = LineIndex(text)
            return
        }

        // A line starts after LF or a lone CR. Editing the character after
        // a CR can change whether that CR is a break, so include it as well.
        let lower = max(0, start - 1)
        let newEnd = NSMaxRange(editedRange)
        let oldEnd = newEnd - delta
        let first = line(atUTF16: lower)
        let pastLast = line(atUTF16: oldEnd)
        var inserted: [Int] = []
        Self.appendBreaks(in: text, range: lower..<newEnd, to: &inserted)
        starts.replaceSubrange(first..<pastLast, with: inserted)
        if delta != 0 {
            for i in (first + inserted.count)..<starts.count {
                starts[i] += delta
            }
        }
        length = text.length
    }

    /// Read bounded UTF-16 chunks directly from text storage. A final CR may
    /// need one unit of lookahead outside the chunk or the edited range.
    private static func appendBreaks(in text: NSString, range: Range<Int>, to result: inout [Int]) {
        guard !range.isEmpty else { return }
        let chunkSize = min(range.count, 4096)
        var units = [unichar](repeating: 0, count: chunkSize + 1)
        for base in stride(from: range.lowerBound, to: range.upperBound, by: chunkSize) {
            let count = min(chunkSize, range.upperBound - base)
            let hasNext = base + count < text.length
            text.getCharacters(&units, range: NSRange(location: base, length: count + (hasNext ? 1 : 0)))
            for i in 0..<count {
                switch units[i] {
                case 0x0D:
                    if (i + 1 < count || hasNext) && units[i + 1] == 0x0A { continue }
                case 0x0A, 0x85, 0x2028, 0x2029:
                    break
                default:
                    continue
                }
                result.append(base + i + 1)
            }
        }
    }
}
