import WebKit

/// Exercise the shipped page without a document window, defaults or user data.
/// Each revision carries a visible marker, so a delayed callback cannot satisfy
/// the following sample. Offscreen frames do not measure screen compositing.
@MainActor
final class PreviewProbe: NSObject, WKScriptMessageHandler {
    private var revision = 0
    private var ready = false
    private var bodyTime: Double?
    private var diagramTime: Double?
    private var start: UInt64 = 0
    private var failed = false

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        if action == "previewReady" { ready = true; return }
        if action == "previewError" { failed = true; return }
        guard body["revision"] as? Int == revision else { return }
        if action == "benchBody" { bodyTime = elapsed(since: start) }
        if action == "benchDiagram" { diagramTime = elapsed(since: start) }
    }

    private func waitFor(_ condition: () -> Bool) throws -> Bool {
        let deadline = now() + 5_000_000_000
        while !condition(), !failed, now() < deadline {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        if failed { throw BenchmarkError.invalid("WebKit returned a preview error") }
        return condition()
    }

    func run(_ input: Fixture, count: Int) throws -> [Measurement] {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if #available(macOS 14, *) { config.preferences.inactiveSchedulingPolicy = .none }
        config.userContentController.add(self, name: "mermark")
        defer { config.userContentController.removeScriptMessageHandler(forName: "mermark") }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
        defer { web.stopLoading() }
        let url = URL(fileURLWithPath: "Sources/Mermark/Resources/preview.html")
        ready = false
        let pageStart = now()
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        let loaded = try waitFor { ready }
        var rows = [Measurement(input, "preview.pageReady", warmups: 0,
                                ms: loaded ? [elapsed(since: pageStart)] : [], timeouts: loaded ? [] : [0])]
        var submissions: [Double] = [], bodies: [Double] = [], diagrams: [Double] = []
        var bodyTimeouts: [Int] = [], diagramTimeouts: [Int] = []
        var warmed = 0
        if loaded {
            // An invisible page receives no display ticks on macOS. Give the
            // shipped renderer an event-loop yield in this test page only.
            // These are DOM layout probes, never paint / frame measurements.
            web.evaluateJavaScript("""
                window.requestAnimationFrame = f => setTimeout(() => f(performance.now()), 0);
                window.cancelAnimationFrame = id => clearTimeout(id); void 0;
                """)
            let warmups = min(5, count)
            // Separate first render from the following repeated source edits.
            for n in (-1 - warmups)..<count {
                revision += 1
                let marker = "MermarkRevision\(revision)"
                let source = input.text.replacingOccurrences(of: "B[Mermark]", with: "B[\(marker)]")
                    .replacingOccurrences(of: "A[Input 1]", with: "A[\(marker)]") + "\n\n" + marker
                bodyTime = nil
                diagramTime = nil
                start = now()
                let payload: [String: Any] = ["markdown": source, "baseDirectory": "", "revision": revision]
                let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                let script = """
                (() => {
                    window.mermarkRender(\(json));
                    const post = action => window.webkit.messageHandlers.mermark.postMessage({action, revision:\(revision)});
                    let sent = false;
                    function frame() {
                        const article = document.getElementById('markdown-body');
                        if (!article.lastElementChild?.textContent.includes('\(marker)')) {
                            requestAnimationFrame(frame);
                            return;
                        }
                        if (!sent && article.offsetHeight > 0) { post('benchBody'); sent = true; }
                        if (\(input.diagrams) === 0) return;
                        const svgs = article.querySelectorAll('.diagram-stage .diagram-canvas > svg');
                        if (svgs.length === \(input.diagrams) && svgs[0].textContent.includes('\(marker)')
                            && [...svgs].every(svg => svg.getBoundingClientRect().height > 0))
                            post('benchDiagram');
                        else requestAnimationFrame(frame);
                    }
                    frame();
                })()
                """
                web.evaluateJavaScript(script) { [weak self] _, error in
                    if error != nil { self?.failed = true }
                }
                let submit = elapsed(since: start)
                let complete = try waitFor { bodyTime != nil && (input.diagrams == 0 || diagramTime != nil) }
                if n == -1 - warmups {
                    rows.append(Measurement(input, "preview.firstBodyLayout", warmups: 0,
                                            ms: bodyTime.map { [$0] } ?? [], timeouts: bodyTime == nil ? [0] : []))
                    if input.diagrams > 0 {
                        rows.append(Measurement(input, "preview.firstDiagramLayout", warmups: 0,
                                                ms: diagramTime.map { [$0] } ?? [], timeouts: diagramTime == nil ? [0] : []))
                    }
                } else if n >= 0 || !complete {
                    submissions.append(submit)
                    if let bodyTime { bodies.append(bodyTime) } else { bodyTimeouts.append(n) }
                    if let diagramTime { diagrams.append(diagramTime) } else if input.diagrams > 0 { diagramTimeouts.append(n) }
                } else {
                    warmed += 1
                }
                if !complete { break } // A blocked page invalidates subsequent samples.
            }
        }
        rows.append(Measurement(input, "preview.submit", warmups: warmed, ms: submissions))
        rows.append(Measurement(input, "preview.bodyLayout", warmups: warmed, ms: bodies, timeouts: bodyTimeouts))
        if input.diagrams > 0 {
            rows.append(Measurement(input, "preview.diagramLayout", warmups: warmed, ms: diagrams, timeouts: diagramTimeouts))
        }
        return rows
    }
}
