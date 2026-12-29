import SwiftUI
import WebKit

@MainActor
final class DiagramOverlayController: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private weak var source: WKWebView?
    private weak var previousResponder: NSResponder?
    private var overlay: WKWebView?
    private var svg: String
    private let number: Int
    private var showsGrid: Bool
    private var appliedGrid: Bool?
    private var theme: AppTheme
    private var appliedThemeID: AppThemeID?
    private var isReady = false
    var onGridChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?

    init(source: WKWebView, svg: String, number: Int, showsGrid: Bool, theme: AppTheme = .githubLight) {
        self.source = source
        self.svg = svg
        self.number = number
        self.showsGrid = showsGrid
        self.theme = theme
    }

    func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        previousResponder = source?.window?.firstResponder
        configuration.websiteDataStore = .mermarkNonPersistent
        configuration.userContentController.add(self, name: "mermark")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = self
        overlay = view
        if let page = AppResources.url(forResource: "diagram-viewer", withExtension: "html", subdirectory: "Resources") {
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            DispatchQueue.main.async { [weak self] in self?.close() }
        }
        return view
    }

    func setGrid(_ visible: Bool) {
        showsGrid = visible
        guard isReady, appliedGrid != visible else { return }
        appliedGrid = visible
        overlay?.evaluateJavaScript("window.mermarkSetDiagramGrid(\(visible))")
    }

    func setTheme(_ theme: AppTheme) {
        self.theme = theme
        guard isReady, appliedThemeID != theme.id, let overlay else { return }
        appliedThemeID = theme.id
        Task { @MainActor in
            _ = try? await overlay.callAsyncJavaScript(
                "window.mermarkSetTheme?.(theme)",
                arguments: ["theme": theme.previewPayload],
                in: nil,
                contentWorld: .page
            )
        }
    }

    func close() {
        let window = overlay?.window
        overlay?.configuration.userContentController.removeScriptMessageHandler(forName: "mermark")
        overlay?.navigationDelegate = nil
        overlay?.stopLoading()
        overlay = nil
        svg = ""
        if let source, source.window === window, let previousResponder {
            window?.makeFirstResponder(previousResponder)
        }
        self.previousResponder = nil
        self.source = nil
        onGridChange = nil
        let notifyClose = onClose
        onClose = nil
        notifyClose?()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { [weak self, weak webView] in
            guard let self, let webView else { return }
            let initialGrid = self.showsGrid
            let initialTheme = self.theme
            do {
                _ = try await webView.callAsyncJavaScript(
                    """
                    window.mermarkSetTheme?.(theme);
                    window.mermarkSetDiagramGrid(visible);
                    window.mermarkDiagrams.showDiagram(svg, number, () => {
                      window.mermarkDiagrams.post('closeDiagram');
                    });
                    """,
                    arguments: ["svg": self.svg, "number": self.number, "visible": initialGrid, "theme": initialTheme.previewPayload],
                    in: nil,
                    contentWorld: .page
                )
                guard self.overlay === webView else { return }
                self.svg = ""
                self.isReady = true
                self.appliedGrid = initialGrid
                self.appliedThemeID = initialTheme.id
                self.setGrid(self.showsGrid)
                self.setTheme(self.theme)
                webView.window?.makeFirstResponder(webView)
            } catch {
                guard self.overlay === webView else { return }
                NSLog("Mermark diagram overlay failed: %@", error.localizedDescription)
                self.close()
            }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("Mermark diagram overlay failed to load: %@", error.localizedDescription)
        close()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch body["action"] as? String {
        case "closeDiagram":
            close()
        case "setDiagramGrid":
            guard let visible = body["visible"] as? Bool else { return }
            showsGrid = visible
            appliedGrid = visible
            onGridChange?(visible)
        default:
            break
        }
    }
}

struct DiagramOverlayView: NSViewRepresentable {
    let controller: DiagramOverlayController

    func makeNSView(context: Context) -> WKWebView {
        controller.makeWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
}
