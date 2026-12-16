import AppKit
import WebKit

struct PreviewCheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class PreviewPage: NSObject, WKScriptMessageHandler {
    private(set) var messages: [[String: Any]] = []
    private(set) var web: WKWebView!

    func load() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if #available(macOS 14, *) { config.preferences.inactiveSchedulingPolicy = .none }
        config.userContentController.add(self, name: "mermark")
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
        let url = URL(fileURLWithPath: "Sources/Mermark/Resources/preview.html")
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        try await waitFor("previewReady") { self.count("previewReady") > 0 }
        // Offscreen views get no display ticks. Give this test page a timer in
        // place of display frames so it can exercise the real layout and DOM.
        _ = try await js("""
            requestAnimationFrame = f => setTimeout(() => f(performance.now()), 0);
            cancelAnimationFrame = id => clearTimeout(id);
            """)
    }

    func close() {
        web?.stopLoading()
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "mermark")
    }

    func count(_ action: String) -> Int {
        messages.count(where: { ($0["action"] as? String) == action })
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { messages.append(body) }
    }

    func js(_ source: String, arguments: [String: Any] = [:]) async throws -> Any? {
        try await web.callAsyncJavaScript(source, arguments: arguments, in: nil, contentWorld: .page)
    }

    func render(_ markdown: String, revision: Int = 1) async throws {
        let rendered = count("previewRendered")
        _ = try await js(
            "window.mermarkRender({markdown, revision, baseDirectory: ''})",
            arguments: ["markdown": markdown, "revision": revision]
        )
        try await waitFor("previewRendered revision \(revision)") { self.count("previewRendered") > rendered }
    }

    func waitFor(_ description: String, condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let until = clock.now + .seconds(8)
        while !condition() {
            if clock.now >= until { throw PreviewCheckFailure(message: "Timed out waiting for \(description)") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

@main
struct PreviewCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        do {
            try await testScrollSyncModes()
            try await testScrollAfterResize()
            print("Preview checks passed.")
        } catch {
            FileHandle.standardError.write(Data("Preview check failed: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw PreviewCheckFailure(message: message) }
    }

    static func scrollingFixture() -> String {
        (1...180).map { "## 标题 \($0)\n\n" + String(repeating: "这一段用于检查分栏缩放和滚动位置。同步定位依赖源码行号。", count: 4) }
            .joined(separator: "\n\n")
    }

    @MainActor static func testScrollSyncModes() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        try await page.render(scrollingFixture())
        let initial = page.count("previewScrolled")
        _ = try await page.js("""
            const root = document.scrollingElement;
            for (let i = 0; i < 100; i++) {
              root.scrollTop = i * 10;
              window.dispatchEvent(new Event('scroll'));
            }
            """)
        try await Task.sleep(for: .milliseconds(250))
        try require(page.count("previewScrolled") == initial, "100 preview-only scrolls sent \(page.count("previewScrolled") - initial) bridge messages")
        _ = try await page.js("""
            mermarkSetScrollSync(true);
            document.scrollingElement.scrollTop += 200;
            window.dispatchEvent(new Event('scroll'));
            """)
        try await page.waitFor("split-view scroll report") { page.count("previewScrolled") > initial }
        let reports = page.count("previewScrolled")
        _ = try await page.js("""
            mermarkScrollToSourcePosition({line: 160, fraction: 0.4});
            await new Promise(resolve => setTimeout(resolve, 25));
            window.dispatchEvent(new Event('scroll'));
            """)
        try await Task.sleep(for: .milliseconds(70))
        try require(page.count("previewScrolled") == reports, "programmatic scrolling echoed to the editor")
        _ = try await page.js("""
            mermarkSetScrollSync(false);
            document.scrollingElement.scrollTop += 130;
            window.dispatchEvent(new Event('scroll'));
            """)
        try await Task.sleep(for: .milliseconds(50))
        try require(page.count("previewScrolled") == reports, "disabled split sync sent a bridge message")
    }

    @MainActor static func testScrollAfterResize() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        try await page.render(scrollingFixture())
        let data = try await page.js("""
            const article = document.querySelector('#markdown-body');
            const target = article.querySelector('h2[data-source-line-start="161"]');
            const root = document.scrollingElement;
            mermarkSetScrollSync(true);
            mermarkScrollToSourcePosition({line: 161, fraction: 0.5});
            await new Promise(resolve => setTimeout(resolve, 70));
            article.style.maxWidth = '320px';
            window.dispatchEvent(new Event('resize'));
            const image = document.createElement('img');
            article.firstElementChild.append(image);
            image.src = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="160" height="140"/>');
            await image.decode();
            await new Promise(resolve => setTimeout(resolve, 70));
            mermarkScrollToSourcePosition({line: 161, fraction: 0.5});
            await new Promise(resolve => setTimeout(resolve, 70));
            const box = target.getBoundingClientRect();
            return Math.abs(box.top + box.height / 2 - 24);
            """)
        let error = (data as? NSNumber)?.doubleValue ?? .infinity
        try require(error < 2, "resized and loaded preview missed the same source block by \(error) px")
    }
}
