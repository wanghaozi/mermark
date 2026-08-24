import Foundation

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Check failed: \(message)\n".utf8))
        exit(1)
    }
}

let source = """
# Title

```markdown
## Not a heading
```

## Section
### Detail
"""

let headings = MarkdownOutlineParser.headings(in: source)
require(headings.map(\.title) == ["Title", "Section", "Detail"], "fenced headings must be ignored")
require(headings.map(\.level) == [1, 2, 3], "heading levels must be preserved")
require(headings.map(\.line) == [1, 7, 8], "source line numbers must be preserved")

let strictHeadings = MarkdownOutlineParser.headings(in: "#invalid\n## Valid")
require(strictHeadings.map(\.title) == ["Valid"], "a heading marker must be followed by a space")

print("Outline parser checks passed.")
