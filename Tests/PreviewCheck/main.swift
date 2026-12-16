import AppKit
import WebKit
import PDFKit

struct PreviewCheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class PreviewPage: NSObject, WKScriptMessageHandler {
    private(set) var messages: [[String: Any]] = []
    private(set) var web: WKWebView!
    var onMessage: (([String: Any]) -> Void)?

    func load(resources: LocalResourceSchemeHandler? = nil) async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if #available(macOS 14, *) { config.preferences.inactiveSchedulingPolicy = .none }
        config.userContentController.add(self, name: "mermark")
        if let resources { config.setURLSchemeHandler(resources, forURLScheme: "mermark-resource") }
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
        if let body = message.body as? [String: Any] {
            messages.append(body)
            onMessage?(body)
        }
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
            try await testLateRender()
            try await testUndoBeforeDebounce()
            try await testIncrementalBody()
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

    @MainActor static func testLateRender() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        try await page.render("# A")
        _ = try await page.js("""
            const original = mermaid.render;
            mermaid.render = (id, source) => new Promise(resolve => {
              window.releaseTestDiagram = () => {
                mermaid.render = original;
                resolve({ svg: '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"></svg>' });
              };
            });
            mermarkRender({markdown: delayedSource, revision: 2, baseDirectory: ''});
            for (let i = 0; i < 60 && !window.releaseTestDiagram; i++) {
              await new Promise(resolve => setTimeout(resolve, 10));
            }
            if (!window.releaseTestDiagram) throw new Error('Expected a delayed diagram');
            mermarkRender({markdown: '# A', revision: 3, baseDirectory: ''});
            window.releaseTestDiagram();
            """, arguments: ["delayedSource": "# Delayed B\n\n```Mermaid\ngraph LR\nA-->B\n```"])
        try await Task.sleep(for: .milliseconds(300))
        let text = try await page.js("return document.querySelector('#markdown-body h1')?.textContent") as? String
        try require(text?.contains("A") == true && text?.contains("Delayed") == false, "a delayed render overwrote the latest revision")
        try require(page.messages.contains(where: {
            $0["action"] as? String == "previewRendered" && ($0["revision"] as? NSNumber)?.intValue == 3
        }), "the latest revision did not acknowledge completion")
    }

    @MainActor static func testUndoBeforeDebounce() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        let queue = PreviewRenderQueue(delay: { .milliseconds(150) })
        var submissions: [String] = []
        page.onMessage = { body in
            guard let action = body["action"] as? String,
                  ["previewRendered", "previewError"].contains(action),
                  let revision = body["revision"] as? Int,
                  let pageID = body["pageID"] as? String else { return }
            queue.receive(.init(revision: revision, pageID: pageID), error: body["message"] as? String)
        }
        queue.onExpect = { [weak page] ticket in
            page?.web.evaluateJavaScript("mermarkExpectRevision(\(ticket.revision), '\(ticket.pageID)')")
        }
        queue.onSubmit = { [weak page] request, ticket in
            submissions.append(request.markdown)
            Task {
                do {
                    _ = try await page?.js("window.mermarkRender({ markdown, revision, pageID })",
                        arguments: ["markdown": request.markdown, "revision": ticket.revision, "pageID": ticket.pageID])
                } catch {
                    queue.receive(ticket, error: error.localizedDescription)
                }
            }
        }
        queue.update(markdown: "", baseDirectory: nil, changeID: UUID())
        queue.pageDidBecomeReady()
        let emptyInitial = try await queue.prepareForExport()
        try require(emptyInitial.revision == 1, "loading an empty placeholder should be safe")
        queue.update(markdown: "# A", baseDirectory: nil, changeID: UUID())
        let firstA = try await queue.prepareForExport()
        queue.update(markdown: "# B", baseDirectory: nil, changeID: UUID())
        queue.update(markdown: "# A", baseDirectory: nil, changeID: UUID())
        queue.receive(firstA, error: "stale error")
        try await page.waitFor("undo revision after debounce") { queue.completed?.revision == 4 }
        try require(!submissions.contains("# B"), "undo before debounce still submitted the stale version")
        queue.update(markdown: "", baseDirectory: nil, changeID: UUID())
        let clear = try await queue.prepareForExport()
        let hidden = try await page.js("return document.querySelector('#markdown-body').hidden") as? Bool
        try require(clear.revision == 5 && hidden == true, "a real clear should display the empty state")

        queue.update(markdown: "# Intermediate", baseDirectory: nil, changeID: UUID())
        queue.update(markdown: "# Final export", baseDirectory: nil, changeID: UUID())
        let target = try await queue.prepareForExport()
        let html = try await page.js("return mermarkIsRenderedRevision(revision, pageID) && mermarkExportHTML()",
            arguments: ["revision": target.revision, "pageID": target.pageID]) as? String
        let pdf = try await page.web.pdf(configuration: WKPDFConfiguration())
        try require(target.revision == 7 && html?.contains("Final export") == true, "immediate export captured stale HTML")
        let pdfText = PDFDocument(data: pdf)?.string ?? ""
        try require(pdfText.contains("Final export") && !pdfText.contains("Intermediate")
            && !submissions.contains("# Intermediate"), "immediate PDF export did not use the final revision")

        var previousPageTicket: PreviewRenderQueue.Ticket?
        let reload = PreviewRenderQueue(delay: { .zero })
        reload.onSubmit = { _, ticket in previousPageTicket = ticket }
        reload.update(markdown: "# Reload", baseDirectory: nil, changeID: UUID())
        reload.pageDidBecomeReady()
        let obsolete = previousPageTicket!
        reload.pageDidStart()
        reload.pageDidBecomeReady()
        reload.receive(obsolete, error: "obsolete")
        try require(reload.completed == nil, "old page acknowledged a new page")
        let current = previousPageTicket!
        try require(obsolete.pageID != current.pageID, "page identity did not change")
        reload.receive(current)
        let afterReload = try await reload.prepareForExport()
        try require(afterReload == current, "new page did not acknowledge its render")
    }

    @MainActor static func testIncrementalBody() async throws {
        let page = PreviewPage()
        let fresh = PreviewPage()
        defer { page.close(); fresh.close() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="15"><rect width="20" height="15" fill="#008080"/></svg>"##
        try Data(svg.utf8).write(to: directory.appendingPathComponent("local.svg"))
        let resources = LocalResourceSchemeHandler()
        resources.baseDirectory = directory
        try await page.load(resources: resources)
        try await fresh.load()
        let prefix = "## Preview Runtime Error\n\n![Local](local.svg)\n\n- List item\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n"
        try await page.render(prefix + "Original paragraph")
        _ = try await page.js("""
            window.originalHeading = document.querySelector('#preview-runtime-error');
            window.originalImage = document.querySelector('#markdown-body img');
            originalImage.loading = 'eager';
            return await originalImage.decode();
            """)
        let latest = prefix + "Updated paragraph"
        try await page.render(latest, revision: 2)
        let reused = try await page.js("""
            return document.querySelector('#preview-runtime-error') === originalHeading
              && document.querySelector('#markdown-body img') === originalImage
              && originalImage.naturalWidth === 20
              && originalHeading.querySelector('a.anchor').getAttribute('href') === '#preview-runtime-error';
            """) as? Bool
        try require(reused == true, "an unchanged heading or relative image was rebuilt")
        let editedWithReferences = latest + "\n\nSee [reference][link].\n\n[link]: #preview-runtime-error"
            + "\n\nA footnote[^note].\n\n[^note]: Note text."
        try await page.render(editedWithReferences, revision: 3)
        try await fresh.render(editedWithReferences)
        let incremental = try await page.js("return document.querySelector('#markdown-body').innerHTML") as? String
        let full = try await fresh.js("return document.querySelector('#markdown-body').innerHTML") as? String
        try require(incremental == full, "reused preview differs from a fresh full render with references and footnotes")
        _ = try await page.js("""
            mermarkShowFind();
            const input = document.getElementById('find-input');
            input.value = 'Updated paragraph';
            input.dispatchEvent(new Event('input'));
            """)
        try await Task.sleep(for: .milliseconds(250))
        let matched = try await page.js("return !!document.querySelector('#markdown-body mark.mermark-find-match')") as? Bool
        try require(matched == true, "find missed changed preview text")
    }
}
