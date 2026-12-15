import Combine
import Foundation

struct DocumentSnapshot: Sendable {
    let revision: UInt64
    let headings: [OutlineItem]
    let characterCount: Int
    let wordCount: Int

    init(text: String, revision: UInt64) {
        self.revision = revision
        headings = MarkdownOutlineParser.headings(in: text)
        var characters = 0
        var words = 0
        var inWord = false
        for character in text {
            if characters.isMultiple(of: 4096), Task.isCancelled { break }
            characters += 1
            let isWord = !character.isWhitespace && !character.isPunctuation
            if isWord && !inWord { words += 1 }
            inWord = isWord
        }
        characterCount = characters
        wordCount = words
    }
}

/// Owned by a single editor window. An undo may restore an older document
/// value, so assign a fresh ordered revision when its change token changes.
@MainActor
final class DocumentAnalysis: ObservableObject {
    typealias Analyze = @Sendable (String, UInt64) async -> DocumentSnapshot
    @Published private(set) var snapshot = DocumentSnapshot(text: "", revision: 0)
    private(set) var pending: Task<Void, Never>?
    private let analyze: Analyze
    private var changeID: UUID?
    private(set) var revision: UInt64 = 0

    init(analyze: @escaping Analyze = { DocumentSnapshot(text: $0, revision: $1) }) {
        self.analyze = analyze
    }

    deinit { pending?.cancel() }

    func observe(text: String, changeID: UUID) {
        guard changeID != self.changeID else { return }
        self.changeID = changeID
        submit(text: text, revision: revision + 1)
    }

    func submit(text: String, revision: UInt64) {
        guard revision > self.revision else { return }
        self.revision = revision
        pending?.cancel()
        pending = Task.detached(priority: .utility) { [weak self, analyze] in
            // Coalesce a burst of typing without delaying the first outline.
            if revision > 1 { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            let result = await analyze(text, revision)
            guard !Task.isCancelled else { return }
            await self?.publish(result)
        }
    }

    private func publish(_ result: DocumentSnapshot) {
        guard result.revision == revision, pending?.isCancelled == false else { return }
        snapshot = result
    }

    func cancel() {
        pending?.cancel()
        changeID = nil
    }
}
