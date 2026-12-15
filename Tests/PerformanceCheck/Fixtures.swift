import CryptoKit
import Foundation

struct Fixture {
    let name: String
    let text: String
    let diagrams: Int
    let bytes: Int
    let lines: Int
    let sha256: String

    init(_ name: String, _ text: String, diagrams: Int = 0) {
        self.name = name
        self.text = text
        self.diagrams = diagrams
        let data = Data(text.utf8)
        bytes = data.count
        lines = 1 + data.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // Keep these inputs byte-identical to the plan's microbenchmarks.
    static func editor(_ kib: Int) -> Fixture {
        let paragraph = "这是段落示例，研究本地离线编辑器的输入响应和预览速度。每次修改一行时，重点是保留其他段落的显示效果，并稳定支持中文、英文、数字和标点。The quick brown fox jumps over the lazy dog.\n\n"
        let section = "## 一节 Markdown 示例\n\n" + String(repeating: paragraph, count: 6)
            + "- 项目一，包含 `example` 与 [链接](./local.md)\n- 项目二，中文正文\n\n```swift\nlet example = 42\n```\n\n"
        let text = String(repeating: section, count: kib * 1024 / section.utf8.count)
            + paragraph.trimmingCharacters(in: .newlines)
        return Fixture("mixed-\(kib)KiB", text)
    }

    static func stress() -> [Fixture] {
        // Separate byte size from line count, then exercise both together.
        func rows(_ count: Int, bytes: Int) -> String {
            let line = "中文 " + String(repeating: "abcdefgh ", count: (bytes - 8) / 9)
            let padded = line + String(repeating: "x", count: bytes - line.utf8.count - 1)
            return String(repeating: padded + "\n", count: count - 1) + padded + "x"
        }
        return [
            Fixture("10MB", rows(10_000, bytes: 1000)),
            Fixture("100k-lines", rows(100_000, bytes: 16)),
            Fixture("10MB-100k-lines", rows(100_000, bytes: 100)),
            Fixture("long-line", String(repeating: "中A", count: 262_144))
        ]
    }

    static func preview() throws -> [Fixture] {
        let one = try String(contentsOfFile: "Tests/Fixtures/open-test.md", encoding: .utf8)
        let many = (1...20).map { "## 图 \($0)\n\n```mermaid\nflowchart LR\nA[Input \($0)] --> B[Output]\n```" }
        return [editor(50), Fixture("open-test", one, diagrams: 1),
                Fixture("20-diagrams", many.joined(separator: "\n\n"), diagrams: 20)]
    }
}
