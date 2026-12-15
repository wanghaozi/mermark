import Foundation

@main
enum LineIndexCheck {
    static func main() {
        testUnicodeAndNewlines()
        testEditsMatchFullRebuild()
        testChunkBoundaries()
        testLongColumns()
        testRandomEdits()
        print("Line index checks passed.")
    }

    static func testLongColumns() {
        let long = String(repeating: "中文ab", count: 131072)
        let text = long as NSString
        let index = LineIndex(text)
        let start = DispatchTime.now().uptimeNanoseconds
        for i in 0..<10 {
            precondition(index.position(atUTF16: text.length - i, in: text).column == text.length - i + 1)
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        print("Long line: \(ms) ms for 10 queries")
        for tail in ["🙂", "\u{301}", "e\u{301}", "👨‍👩‍👧‍👦"] {
            let mixed = long + tail
            let value = mixed as NSString
            precondition(LineIndex(value).position(atUTF16: value.length, in: value).column == mixed.count + 1)
        }
    }

    static func testUnicodeAndNewlines() {
        let text: NSString = "甲🙂\r\n乙\n"
        let index = LineIndex(text)
        precondition((1...3).map(index.start(ofLine:)) == [0, 5, 7])
        precondition(index.position(atUTF16: 3, in: text) == CursorPosition(line: 1, column: 3))
        precondition(index.position(atUTF16: 4, in: text) == CursorPosition(line: 1, column: 3))
        precondition(index.position(atUTF16: 7, in: text) == CursorPosition(line: 3, column: 1))
        precondition(index.start(ofLine: 0) == 0 && index.start(ofLine: Int.max) == 7)
        precondition(index.line(atUTF16: -1) == 1 && index.line(atUTF16: NSNotFound) == 3)
        let combined: NSString = "e\u{301}👨‍👩‍👧‍👦"
        precondition(LineIndex(combined).position(atUTF16: combined.length, in: combined).column == 3)
        for sample: NSString in ["", "\r", "\n\n", "a\rb\r\nc\nd\u{85}e\u{2028}f\u{2029}"] {
            check(LineIndex(sample), against: sample)
        }
    }

    // Use Foundation's line boundaries as an independent full-document oracle.
    static func check(_ index: LineIndex, against text: NSString) {
        precondition(index.length == text.length)
        var start = 0
        var number = 1
        while true {
            var end = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd,
                              for: NSRange(location: start, length: 0))
            precondition(index.start(ofLine: number) == start)
            let last = contentsEnd == end ? end : end - 1
            for offset in start...last {
                precondition(index.line(atUTF16: offset) == number)
                if offset < text.length && (0xDC00...0xDFFF).contains(text.character(at: offset)) {
                    continue
                }
                let prefix = NSRange(location: start, length: min(offset, contentsEnd) - start)
                let expected = CursorPosition(line: number, column: text.substring(with: prefix).count + 1)
                precondition(index.position(atUTF16: offset, in: text) == expected)
            }
            if contentsEnd == end { break }
            number += 1
            start = end
        }
        precondition(index.lineCount == number)
    }

    static func testEditsMatchFullRebuild() {
        let text = NSMutableString(string: "a\r\nb\nc")
        var index = LineIndex(text)
        func replace(_ start: Int, _ length: Int, _ with: String) {
            let range = NSRange(location: start, length: length)
            text.replaceCharacters(in: range, with: with)
            index.replace(range, with: with, in: text)
            check(index, against: text)
        }
        replace(1, 1, "")     // Delete CR, restore it, then remove LF instead.
        replace(1, 0, "\r")
        replace(2, 1, "")
        replace(2, 0, "\n")
        replace(2, 0, "🙂")  // Split and rejoin the same CRLF.
        replace(2, 2, "")
        let pasted = "甲\n乙\r\n👩‍💻e\u{301}\n"
        replace(0, 0, pasted)
        replace(0, pasted.utf16.count, "")
        replace(text.length, 0, "\r\n")
        replace(0, text.length, "")
        text.setString("重载\n文稿")
        index.update(editedRange: NSRange(location: NSNotFound, length: 0), changeInLength: 0, in: text)
        check(index, against: text)
        text.setString("新\n内容\n")
        index.update(editedRange: NSRange(location: 0, length: 1), changeInLength: 1, in: text)
        check(index, against: text)
    }

    static func testChunkBoundaries() {
        // CR and LF occupy separate 4096-unit buffers during both scans.
        let block = String(repeating: "x", count: 4095) + "\r\n"
        let text = NSMutableString(string: block + "尾\n")
        var index = LineIndex(text)
        precondition(index.lineCount == 3 && index.start(ofLine: 2) == 4097)
        let range = NSRange(location: 0, length: 0)
        text.insert(block, at: 0)
        index.replace(range, with: block, in: text)
        precondition((1...index.lineCount).map(index.start(ofLine:)) == [0, 4097, 8194, 8196])
    }

    static func testRandomEdits() {
        var seed: UInt64 = 0x4D65726D61726B
        func random(_ limit: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1
            return Int(seed >> 32) % limit
        }
        let text = NSMutableString(string: "甲🙂\r\n乙\n")
        var index = LineIndex(text)
        let snippets = ["", "a", "\r", "\n", "\r\n", "\n\r", "乙", "🙂", "e\u{301}", "👩‍💻", "a\rb\nc"]
        func boundary(_ offset: Int) -> Int {
            if offset < text.length && (0xDC00...0xDFFF).contains(text.character(at: offset)) {
                return offset - 1
            }
            return offset
        }
        for _ in 0..<1_000 {
            let start = boundary(random(text.length + 1))
            let end = boundary(min(text.length, start + random(6)))
            let replacement = snippets[random(snippets.count)]
            let newRange = NSRange(location: start, length: replacement.utf16.count)
            text.replaceCharacters(in: NSRange(location: start, length: end - start), with: replacement)
            index.update(editedRange: newRange, changeInLength: newRange.length - (end - start), in: text)
            check(index, against: text)
        }
    }
}
