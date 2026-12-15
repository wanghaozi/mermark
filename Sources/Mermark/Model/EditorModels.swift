import Foundation

enum EditorViewMode: String, CaseIterable, Identifiable {
    case editor
    case split
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: "编辑"
        case .split: "分栏"
        case .preview: "预览"
        }
    }

    var symbol: String {
        switch self {
        case .editor: "text.cursor"
        case .split: "rectangle.split.2x1"
        case .preview: "doc.richtext"
        }
    }
}

struct CursorPosition: Equatable {
    var line = 1
    var column = 1
}

struct SourceScrollPosition: Equatable {
    let line: Int
    let fraction: Double

    init(line: Int, fraction: Double = 0) {
        self.line = max(1, line)
        self.fraction = min(max(fraction, 0), 1)
    }
}

struct SourceScrollRequest: Identifiable, Equatable {
    let id = UUID()
    let position: SourceScrollPosition

    init(position: SourceScrollPosition) {
        self.position = position
    }
}

struct OutlineItem: Identifiable, Equatable {
    let id: String
    let level: Int
    let title: String
    let line: Int
}

struct HeadingNavigationRequest: Identifiable {
    let id = UUID()
    let line: Int
    let title: String
}

enum MarkdownOutlineParser {
    static func headings(in source: String) -> [OutlineItem] {
        var result: [OutlineItem] = []
        var inFence = false

        var number = 0
        source.enumerateLines { raw, stop in
            if Task.isCancelled {
                stop = true
                return
            }
            number += 1
            let trimmed = raw.drop(while: { $0.isWhitespace })

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                return
            }
            guard !inFence else { return }

            let hashes = raw.prefix { $0 == "#" }.count
            guard (1...6).contains(hashes) else { return }
            let index = raw.index(raw.startIndex, offsetBy: hashes)
            guard index < raw.endIndex, raw[index] == " " else { return }

            let title = String(raw[raw.index(after: index)...])
                .trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { return }

            result.append(
                OutlineItem(
                    id: "\(number)-\(title)",
                    level: hashes,
                    title: title,
                    line: number
                )
            )
        }

        return result
    }
}
