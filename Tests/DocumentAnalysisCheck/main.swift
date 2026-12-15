import Foundation

private actor Counter {
    var count = 0
    func record() { count += 1 }
}

private actor AnalysisGate {
    private var release: CheckedContinuation<Void, Never>?
    private var ready: CheckedContinuation<Void, Never>?

    func pause() async {
        await withCheckedContinuation { continuation in
            release = continuation
            ready?.resume()
            ready = nil
        }
    }
    func waitForEntry() async {
        if release == nil { await withCheckedContinuation { ready = $0 } }
    }
    func resume() {
        release?.resume()
        release = nil
    }
}

@main
struct DocumentAnalysisCheck {
    @MainActor static func main() async {
        await testAnalysisReuse()
        await testLateResult()
        print("Document analysis checks passed.")
    }

    @MainActor static func testAnalysisReuse() async {
        let counter = Counter()
        let analysis = DocumentAnalysis { text, revision in
            await counter.record()
            return DocumentSnapshot(text: text, revision: revision)
        }
        let source = "# Title\n\n你好，Swift! 🙂"
        for _ in 0..<100 { analysis.submit(text: source, revision: 1) }
        await analysis.pending?.value
        let total = await counter.count
        precondition(total == 1)
        precondition(analysis.snapshot.headings.map(\.title) == ["Title"])
        precondition(analysis.snapshot.characterCount == source.count)
        precondition(analysis.snapshot.wordCount == 4)
        analysis.submit(text: "# New", revision: 2)
        await analysis.pending?.value
        precondition(analysis.snapshot.headings.first?.title == "New")
        analysis.submit(text: source, revision: 3)
        await analysis.pending?.value
        precondition(analysis.snapshot.headings.first?.title == "Title")
        let crlf = DocumentSnapshot(text: "正文\r\n# CRLF\r\n", revision: 4)
        precondition(crlf.headings.first?.line == 2, "Outline must follow the editor's line breaks")
    }

    @MainActor static func testLateResult() async {
        let gate = AnalysisGate()
        let first = DocumentAnalysis { text, revision in
            if revision == 1 {
                await gate.pause()
            }
            return DocumentSnapshot(text: text, revision: revision)
        }
        let second = DocumentAnalysis()
        first.submit(text: "# Old", revision: 1)
        let old = first.pending
        await gate.waitForEntry()
        first.submit(text: "正文\n## New", revision: 2)
        second.submit(text: "# Separate", revision: 2)
        await first.pending?.value
        await second.pending?.value
        await gate.resume()
        await old?.value
        precondition(first.snapshot.headings.first?.title == "New")
        precondition(first.snapshot.headings.first?.line == 2)
        precondition(second.snapshot.headings.first?.title == "Separate")
        first.submit(text: "# Closed", revision: 3)
        let cancelled = first.pending
        first.cancel()
        await cancelled?.value
        precondition(first.snapshot.revision == 2)
    }
}
