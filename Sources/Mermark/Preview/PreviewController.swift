import AppKit
import Foundation
import WebKit

@MainActor
final class PreviewController: ObservableObject {
    @Published var diagramOverlay: DiagramOverlayController?
    weak var webView: WKWebView?
    private weak var renderQueue: PreviewRenderQueue?

    func attach(_ webView: WKWebView, renderQueue: PreviewRenderQueue) {
        self.webView = webView
        self.renderQueue = renderQueue
    }

    func detach(_ webView: WKWebView) {
        if self.webView === webView {
            self.webView = nil
            renderQueue = nil
        }
    }

    func showFind() {
        guard let webView else { return }
        webView.window?.makeFirstResponder(webView)
        webView.evaluateJavaScript("window.mermarkShowFind?.()") { _, error in
            if let error {
                NSLog("Mermark preview find bar failed: %@", error.localizedDescription)
            }
        }
    }

    func findNext() {
        webView?.evaluateJavaScript("window.mermarkFindNext?.()")
    }

    func findPrevious() {
        webView?.evaluateJavaScript("window.mermarkFindPrevious?.()")
    }

    func scrollToHeading(line: Int, title: String) {
        guard let webView else { return }
        let payload: [String: Any] = [
            "line": line,
            "title": title
        ]
        let data = try? JSONSerialization.data(withJSONObject: payload)
        guard let data, let literal = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.mermarkScrollToHeading(\(literal))") { _, error in
            if let error {
                NSLog("Mermark heading navigation failed: %@", error.localizedDescription)
            }
        }
    }

    func scrollToSourcePosition(_ position: SourceScrollPosition) {
        guard let webView else { return }
        let payload: [String: Any] = [
            "line": position.line,
            "fraction": position.fraction
        ]
        let data = try? JSONSerialization.data(withJSONObject: payload)
        guard let data, let literal = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.mermarkScrollToSourcePosition?.(\(literal))") { _, error in
            if let error {
                NSLog("Mermark source scroll synchronization failed: %@", error.localizedDescription)
            }
        }
    }

    func exportHTML(suggestedName: String) {
        guard let webView, let renderQueue,
              let page = AppResources.url(forResource: "preview", withExtension: "html", subdirectory: "Resources")
        else { return }
        Task {
            do {
                let ticket = try await renderQueue.prepareForExport()
                let html = try await Self.renderedHTML(in: webView, ticket: ticket, resources: page.deletingLastPathComponent())
                guard renderQueue.isCurrent(ticket) else { throw Self.previewChanged }
                Self.save(
                    data: Data(html.utf8),
                    suggestedName: suggestedName,
                    extension: "html",
                    allowedType: "public.html"
                )
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private static var previewChanged: PreviewRenderQueue.Failure {
        .init(message: "预览在导出期间发生了变化，请重试。")
    }

    private static func renderedHTML(
        in webView: WKWebView, ticket: PreviewRenderQueue.Ticket, resources: URL
    ) async throws -> String {
        // A file-based WKWebView can apply linked CSS but cannot read its cssRules.
        var stylesheets: [String: String] = [:]
        for path in ["vendor/github-markdown-light.css", "vendor/github-markdown-dark.css", "preview.css"] {
            stylesheets[path] = try String(contentsOf: resources.appendingPathComponent(path), encoding: .utf8)
        }
        let result = try await webView.callAsyncJavaScript(
            """
            if (!window.mermarkIsRenderedRevision(revision, pageID)) throw new Error('Preview changed');
            return window.mermarkExportHTML(stylesheets);
            """,
            arguments: ["revision": ticket.revision, "pageID": ticket.pageID, "stylesheets": stylesheets],
            in: nil,
            contentWorld: .page
        )
        guard let html = result as? String else { throw CocoaError(.fileWriteUnknown) }
        return html
    }

    func exportPDF(suggestedName: String) {
        guard let webView, let renderQueue else { return }
        Task {
            do {
                let ticket = try await renderQueue.prepareForExport()
                let matches = try await webView.callAsyncJavaScript(
                    "return window.mermarkIsRenderedRevision(revision, pageID)",
                    arguments: ["revision": ticket.revision, "pageID": ticket.pageID],
                    in: nil,
                    contentWorld: .page
                )
                guard matches as? Bool == true, renderQueue.isCurrent(ticket) else { throw Self.previewChanged }
                let data = try await webView.pdf(configuration: WKPDFConfiguration())
                guard renderQueue.isCurrent(ticket) else { throw Self.previewChanged }
                Self.save(
                    data: data,
                    suggestedName: suggestedName,
                    extension: "pdf",
                    allowedType: "com.adobe.pdf"
                )
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    static func save(
        data: Data,
        suggestedName: String,
        extension fileExtension: String,
        allowedType: String
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(suggestedName).\(fileExtension)"
        panel.allowedContentTypes = [.init(importedAs: allowedType)]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}
