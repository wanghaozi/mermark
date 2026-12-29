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

    func load(resources: LocalResourceSchemeHandler? = nil, trackTheme: Bool = false) async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if #available(macOS 14, *) { config.preferences.inactiveSchedulingPolicy = .none }
        config.userContentController.add(self, name: "mermark")
        if let resources { config.setURLSchemeHandler(resources, forURLScheme: "mermark-resource") }
        if trackTheme {
            config.userContentController.addUserScript(WKUserScript(source: """
                const readMedia = window.matchMedia.bind(window);
                window.matchMedia = query => {
                  const result = readMedia(query);
                  if (query === '(prefers-color-scheme: dark)') window.testTheme = result;
                  return result;
                };
                """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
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
            try await testNoDiagramRuntime()
            try await testUnchangedDiagramReuse()
            try await testDiagramIsolation()
            try await testDiagramThemeAndActions()
            try await testScrollSyncModes()
            try await testScrollAfterResize()
            try await testLateRender()
            try await testUndoBeforeDebounce()
            try await testIncrementalBody()
            try await testHighlightAndDelegatedCopy()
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
        try await page.render(chart("Warmup"))
        try await page.render("# A", revision: 2)
        _ = try await page.js("""
            const original = mermaid.render;
            mermaid.render = (id, source) => new Promise(resolve => {
              window.releaseTestDiagram = () => {
                mermaid.render = original;
                resolve({ svg: '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"></svg>' });
              };
            });
            mermarkRender({markdown: delayedSource, revision: 3, baseDirectory: ''});
            for (let i = 0; i < 60 && !window.releaseTestDiagram; i++) {
              await new Promise(resolve => setTimeout(resolve, 10));
            }
            if (!window.releaseTestDiagram) throw new Error('Expected a delayed diagram');
            mermarkRender({markdown: '# A', revision: 4, baseDirectory: ''});
            window.releaseTestDiagram();
            """, arguments: ["delayedSource": "# Delayed B\n\n```Mermaid\ngraph LR\nA-->B\n```"])
        try await Task.sleep(for: .milliseconds(300))
        let text = try await page.js("return document.querySelector('#markdown-body h1')?.textContent") as? String
        try require(text?.contains("A") == true && text?.contains("Delayed") == false, "a delayed render overwrote the latest revision")
        try require(page.messages.contains(where: {
            $0["action"] as? String == "previewRendered" && ($0["revision"] as? NSNumber)?.intValue == 4
        }), "the latest revision did not acknowledge completion")

        let skipped = try await page.js("""
            let draws = 0;
            const draw = mermaid.render.bind(mermaid);
            mermaid.render = (...args) => { draws++; return draw(...args); };
            mermarkRender({markdown: delayedSource, revision: 5, diagramDelayMilliseconds: 100});
            mermarkExpectRevision(6, '');
            mermarkRender({markdown: '# A', revision: 6});
            await new Promise(resolve => setTimeout(resolve, 160));
            return draws === 0 && mermarkIsRenderedRevision(6, '');
            """, arguments: ["delayedSource": chart("Cancelled")]) as? Bool
        try require(skipped == true, "the diagram debounce drew an obsolete revision")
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
            queue.receive(.init(revision: revision, pageID: pageID), error: body["message"] as? String,
                          diagramError: body["diagramError"] as? String)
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
        reload.invalidate()
        try require(reload.latest == nil && !reload.isReady && reload.completed == nil,
                    "invalidate must clear queued preview state")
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

        let longPrefix = String(repeating: "长段落内容用于验证超过一百二十八字符的块签名复用机制。", count: 8)
        try await page.render(longPrefix + "\n\nTail A", revision: 4)
        _ = try await page.js("window.savedLongParagraph = document.querySelector('#markdown-body p');")
        try await page.render(longPrefix + "\n\nTail B", revision: 5)
        let longReused = try await page.js("""
            const paragraphs = document.querySelectorAll('#markdown-body p');
            return paragraphs[0] === savedLongParagraph && paragraphs[1]?.textContent === 'Tail B';
            """) as? Bool
        try require(longReused == true, "an unchanged long paragraph was rebuilt")
        try await page.render(longPrefix + "!\n\nTail B", revision: 6)
        let longReplaced = try await page.js("""
            const paragraphs = document.querySelectorAll('#markdown-body p');
            return paragraphs[0] !== savedLongParagraph && paragraphs[0]?.textContent.endsWith('!');
            """) as? Bool
        try require(longReplaced == true, "a modified long paragraph was not replaced")
    }

    @MainActor static func testHighlightAndDelegatedCopy() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        _ = try await page.js("""
            window.highlightAutoCalls = 0;
            const originalAuto = hljs.highlightAuto.bind(hljs);
            hljs.highlightAuto = (...args) => { window.highlightAutoCalls += 1; return originalAuto(...args); };
            """)
        let sample = """
        ```
        plain unlabeled snippet
        ```

        ```mermaid
        flowchart LR
            A[One] --> B[Two]
        ```

        ```js
        const answer = 42;
        ```
        """
        try await page.render(sample)
        let highlightResult = try await page.js("""
            return {
              autoCalls: window.highlightAutoCalls,
              hasJSHighlight: !!document.querySelector('pre.code-block code.language-js .hljs-keyword, pre.code-block code.language-js .hljs-number')
            };
            """) as? [String: Any]
        try require((highlightResult?["autoCalls"] as? NSNumber)?.intValue == 0,
                    "unlabeled or mermaid fences must not call hljs.highlightAuto")
        try require(highlightResult?["hasJSHighlight"] as? Bool == true,
                    "explicit js fence should still be syntax highlighted")

        let beforeCopy = page.count("copyText")
        _ = try await page.js("""
            const buttons = document.querySelectorAll('pre.code-block button.code-copy-button');
            buttons[0]?.click();
            """)
        try await page.waitFor("delegated code copy") { page.count("copyText") > beforeCopy }
        let copied = page.messages.last { $0["action"] as? String == "copyText" }?["text"] as? String
        try require(copied == "plain unlabeled snippet\n", "delegated copy returned \(String(describing: copied))")
    }
    static func chart(_ label: String) -> String {
        "~~~mermaid\nflowchart LR\nA[\(label)] --> B[End]\n~~~"
    }

    @MainActor static func testNoDiagramRuntime() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        try await page.render("# Text only\n\nNo diagrams here.")
        let skipped = try await page.js("""
            return typeof window.mermaid === 'undefined'
                && !document.querySelector('script[src$="mermaid.min.js"]');
            """) as? Bool
        try require(skipped == true, "a diagram-free page loaded the Mermaid runtime")
    }

    @MainActor static func testUnchangedDiagramReuse() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        let diagrams = (1...20).map { chart("Diagram \($0)") }
        try await page.render("# Original\n\n" + diagrams.joined(separator: "\n\n"))
        let initialized = try await page.js("""
            window.savedCards = [...document.querySelectorAll('.diagram-card')];
            window.savedSVG = savedCards[0]?.querySelector('.diagram-canvas > svg');
            // Let the newly attached controls fit the diagram before testing user zoom.
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            const stage = savedCards[0].querySelector('.diagram-stage');
            const initialTransform = stage.querySelector('.diagram-canvas').style.transform;
            stage.querySelector('button[title="放大图表"]').click();
            window.savedTransform = stage.querySelector('.diagram-canvas').style.transform;
            window.diagramRenders = 0;
            const draw = mermaid.render.bind(mermaid);
            mermaid.render = (...args) => { diagramRenders++; return draw(...args); };
            return savedCards.length === 20 && !!savedSVG && savedTransform !== initialTransform;
            """) as? Bool
        try require(initialized == true, "the fixture did not render all 20 diagrams")
        try await page.render("# Edited\n\nInserted paragraph.\n\n" + diagrams.joined(separator: "\n\n"), revision: 2)
        let untouched = try await page.js("""
            const cards = [...document.querySelectorAll('.diagram-card')];
            return diagramRenders === 0
              && cards.every((card, index) => card === savedCards[index])
              && cards[0].querySelector('.diagram-canvas > svg') === savedSVG
              && cards[0].querySelector('.diagram-canvas').style.transform === savedTransform
              && cards[0].dataset.sourceLineStart === '5'
              && document.querySelectorAll('script[src$="mermaid.min.js"]').length === 1;
            """) as? Bool
        try require(untouched == true, "an edit to prose re-rendered or replaced an unchanged diagram")
        var changed = diagrams
        changed[10] = chart("Replacement")
        try await page.render("# Edited\n\nInserted paragraph.\n\n" + changed.joined(separator: "\n\n"), revision: 3)
        let one = try await page.js("""
            const cards = [...document.querySelectorAll('.diagram-card')];
            return diagramRenders === 1
              && cards.every((card, index) => index === 10 || card === savedCards[index])
              && cards[10].querySelector('.diagram-canvas > svg')?.textContent.includes('Replacement');
            """) as? Bool
        try require(one == true, "editing one diagram affected other diagrams")
    }

    @MainActor static func testDiagramIsolation() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load()
        let shared = chart("Shared")
        try await page.render([shared, shared, chart("Survivor")].joined(separator: "\n\n"))
        let distinct = try await page.js("""
            const svgs = [...document.querySelectorAll('.diagram-canvas > svg')];
            window.firstDiagram = svgs[0];
            window.secondDiagram = svgs[1];
            window.thirdDiagram = svgs[2];
            return svgs.length === 3 && !!svgs[0].id && svgs[0].id !== svgs[1].id;
            """) as? Bool
        try require(distinct == true, "identical diagrams shared an SVG ID")
        let broken = "~~~mermaid\nnot a diagram\n~~~"
        try await page.render([broken, shared, chart("Survivor")].joined(separator: "\n\n"), revision: 2)
        let isolated = try await page.js("""
            const cards = [...document.querySelectorAll('.diagram-card')];
            const svgs = cards.map(card => card.querySelector('.diagram-canvas > svg'));
            return svgs[0] === firstDiagram && svgs[1] === secondDiagram
              && cards[0].textContent.includes('上次成功')
              && cards[0].querySelector('.diagram-tools button[title="放大查看"]').disabled
              && svgs[2] === thirdDiagram
              && !mermarkIsRenderedRevision(2, '');
            """) as? Bool
        try require(isolated == true, "a bad diagram hid its previous image, disturbed a good diagram or allowed stale export")
        let error = page.messages.last { $0["action"] as? String == "previewRendered" }?["diagramError"] as? String
        let queue = PreviewRenderQueue(delay: { .zero })
        queue.update(markdown: broken, baseDirectory: nil, changeID: UUID())
        var submitted: PreviewRenderQueue.Ticket?
        queue.onSubmit = { _, ticket in submitted = ticket }
        queue.pageDidBecomeReady()
        try require(error?.contains("Mermaid") == true, "the export failure did not reach the native bridge")
        queue.receive(submitted!, diagramError: error)
        do {
            _ = try await queue.prepareForExport()
            throw PreviewCheckFailure(message: "native export accepted a chart rendering error")
        } catch let failure as PreviewRenderQueue.Failure {
            try require(failure.message == error, "export reported a different error")
        }
        try await page.render([chart("Recovered"), shared, chart("Survivor")].joined(separator: "\n\n"), revision: 3)
        let recovered = try await page.js("""
            const cards = [...document.querySelectorAll('.diagram-card')];
            return cards[0].querySelector('.diagram-canvas > svg')?.textContent.includes('Recovered')
              && cards[2].querySelector('.diagram-canvas > svg') === thirdDiagram
              && mermarkIsRenderedRevision(3, '')
              && mermarkExportHTML().includes('Recovered');
            """) as? Bool
        try require(recovered == true, "fixing the syntax did not restore preview and export")
    }
    @MainActor static func testDiagramThemeAndActions() async throws {
        let page = PreviewPage()
        defer { page.close() }
        try await page.load(trackTheme: true)
        try await page.render(chart("Actions"))
        let prior = page.count("previewRendered")
        _ = try await page.js("""
            window.lightSVG = document.querySelector('.diagram-canvas > svg');
            mermarkExpectRevision(2, '');
            Object.defineProperty(testTheme, 'matches', {value: !testTheme.matches});
            testTheme.dispatchEvent(new Event('change'));
            mermarkRender({markdown, revision: 2});
            """, arguments: ["markdown": chart("Actions")])
        try await page.waitFor("diagram refreshed for theme") { page.count("previewRendered") > prior }
        let refreshed = try await page.js("""
            const card = document.querySelector('.diagram-card');
            const svg = card.querySelector('.diagram-canvas > svg');
            for (const label of ['复制 SVG', '导出 SVG', '放大查看']) {
              const button = [...card.querySelectorAll('button')].find(b => b.textContent === label || b.title === label);
              if (!button || button.disabled) throw new Error('Unavailable diagram action');
              button.click();
            }
            return svg.id !== lightSVG.id && mermarkIsRenderedRevision(2, '');
            """) as? Bool
        try require(refreshed == true, "theme change did not refresh SVG")
        try await page.waitFor("SVG actions") {
            page.count("copyText") > 0 && page.count("saveSVG") > 0
        }
        for action in ["copyText", "saveSVG"] {
            let text = page.messages.last { $0["action"] as? String == action }?["text"] as? String
            try require(text?.contains("<svg") == true && text?.contains("Actions") == true,
                        "SVG action returned stale or missing markup")
        }
        // The bundled preview shows a dialog. The native-overlay variant
        // instead sends the same SVG to its Swift viewer.
        let dialog = try await page.js("return !!document.querySelector('dialog[open]')") as? Bool
        if dialog != true {
            try await page.waitFor("diagram overlay request") { page.count("openDiagram") > 0 }
        }
        let pdf = try await page.web.pdf(configuration: WKPDFConfiguration())
        try require(PDFDocument(data: pdf)?.pageCount ?? 0 > 0, "a valid diagram prevented PDF generation")

        // Verify subgraph diagrams contain no Mermaid default yellow (#ffffde)
        // and respond to switching to the soft-blue mermaid style (#eff6ff).
        let subgraphMD = """
        ```mermaid
        flowchart LR
            subgraph Core["核心流程"]
                A[输入] --> B[渲染]
            end
        ```
        """
        try await page.render(subgraphMD, revision: 3)
        let defaultSVG = try await page.js("return document.querySelector('.diagram-canvas > svg')?.outerHTML || ''") as? String ?? ""
        try require(!defaultSVG.isEmpty, "subgraph diagram did not render")
        try require(!defaultSVG.lowercased().contains("#ffffde"), "subgraph diagram still contains default yellow #ffffde")

        let priorBlue = page.count("previewRendered")
        _ = try await page.js("""
            mermarkSetTheme({
              id: 'github-light',
              isDark: false,
              mermaidStyle: 'soft-blue',
              mermaid: {
                theme: 'base',
                background: '#ffffff',
                mainBkg: '#eff6ff',
                textColor: '#1e3a5f',
                nodeBorder: '#60a5fa',
                secondaryBkg: '#f0f9ff',
                secondaryBorder: '#93c5fd',
                clusterBkg: '#f8fafc',
                clusterBorder: '#bfdbfe',
                noteBkg: '#e0f2fe',
                noteBorder: '#7dd3fc',
                noteText: '#0c4a6e',
                lineColor: '#475569',
                actorLineColor: '#93c5fd',
                edgeLabelBackground: '#ffffff'
              }
            }, { isPreview: false });
            """)
        try await page.waitFor("soft-blue diagram refresh") { page.count("previewRendered") > priorBlue }
        let blueSVG = try await page.js("return document.querySelector('.diagram-canvas > svg')?.outerHTML || ''") as? String ?? ""
        try require(blueSVG.lowercased().contains("#eff6ff"), "soft-blue mermaid style did not apply #eff6ff to rendered SVG")
    }
}
