import AppKit
import Foundation
import WebKit

@MainActor
final class PreviewController: ObservableObject {
    weak var webView: WKWebView?

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func detach(_ webView: WKWebView) {
        if self.webView === webView {
            self.webView = nil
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
        guard let webView else { return }
        webView.evaluateJavaScript("window.mermarkExportHTML()") { result, error in
            guard error == nil, let html = result as? String else {
                NSSound.beep()
                return
            }
            Task { @MainActor in
                Self.save(
                    data: Data(html.utf8),
                    suggestedName: suggestedName,
                    extension: "html",
                    allowedType: "public.html"
                )
            }
        }
    }

    func exportPDF(suggestedName: String) {
        guard let webView else { return }
        let configuration = WKPDFConfiguration()
        webView.createPDF(configuration: configuration) { result in
            guard case let .success(data) = result else {
                NSSound.beep()
                return
            }
            Task { @MainActor in
                Self.save(
                    data: data,
                    suggestedName: suggestedName,
                    extension: "pdf",
                    allowedType: "com.adobe.pdf"
                )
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
