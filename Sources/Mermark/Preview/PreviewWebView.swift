import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct PreviewWebView: NSViewRepresentable {
    @Binding var markdown: String
    let baseDirectory: URL?
    let fontSize: Double
    let controller: PreviewController
    let isScrollSyncEnabled: Bool
    let onSourceScroll: ((SourceScrollPosition) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.setURLSchemeHandler(context.coordinator.resourceHandler, forURLScheme: "mermark-resource")
        configuration.userContentController.add(context.coordinator, name: "mermark")

        let webView = MermarkPreviewWebView(frame: .zero, configuration: configuration)
        webView.findController = controller
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        // FileDocument can finish loading before SwiftUI delivers the first
        // updateNSView call. Seed the coordinator here so the page-ready
        // callback always has the actual document instead of an empty string.
        context.coordinator.updatePending(markdown: markdown, baseDirectory: baseDirectory)
        context.coordinator.markdownProvider = { markdown }
        context.coordinator.pendingFontSize = fontSize
        context.coordinator.setScrollSyncEnabled(isScrollSyncEnabled)
        context.coordinator.onSourceScroll = onSourceScroll
        controller.attach(webView)

        guard let url = AppResources.url(
            forResource: "preview",
            withExtension: "html",
            subdirectory: "Resources"
        ) else {
            assertionFailure("Missing preview.html")
            return webView
        }

        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let markdownChanged = context.coordinator.updatePending(
            markdown: markdown,
            baseDirectory: baseDirectory
        )

        let fontSizeChanged = abs(context.coordinator.pendingFontSize - fontSize) > 0.01
        if fontSizeChanged {
            context.coordinator.pendingFontSize = fontSize
        }

        context.coordinator.markdownProvider = { markdown }
        context.coordinator.setScrollSyncEnabled(isScrollSyncEnabled)
        context.coordinator.onSourceScroll = onSourceScroll

        if markdownChanged {
            context.coordinator.scheduleRender()
        }

        if fontSizeChanged {
            context.coordinator.applyFontSize(fontSize)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.renderWorkItem?.cancel()
        coordinator.controller.detach(webView)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mermark")
        webView.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        let controller: PreviewController
        let resourceHandler = LocalResourceSchemeHandler()
        var pendingMarkdown = ""
        var pendingBaseDirectory: URL?
        var pendingFontSize: Double = 13
        var markdownProvider: (() -> String)?
        var isReady = false
        var renderWorkItem: DispatchWorkItem?
        var readinessRetryCount = 0
        var scheduledPayload: (markdown: String, basePath: String)?
        var submittedPayload: (markdown: String, basePath: String)?
        var hasSeenNonEmptyMarkdown = false
        var hasCompletedInitialNonEmptyRender = false
        private(set) var isScrollSyncEnabled = false
        private var appliedScrollSync: Bool?
        var onSourceScroll: ((SourceScrollPosition) -> Void)?

        init(controller: PreviewController) {
            self.controller = controller
        }

        @discardableResult
        func updatePending(markdown: String, baseDirectory: URL?) -> Bool {
            // SwiftUI's FileDocument bridge can briefly publish an empty value
            // after the real file contents. Do not let that transient value
            // erase a non-empty preview that is still rendering. Once the web
            // page confirms its first render, a real user-initiated clear is
            // accepted normally.
            if markdown.isEmpty,
               hasSeenNonEmptyMarkdown,
               !hasCompletedInitialNonEmptyRender {
                return false
            }

            if !markdown.isEmpty {
                hasSeenNonEmptyMarkdown = true
            }
            pendingMarkdown = markdown
            pendingBaseDirectory = baseDirectory
            resourceHandler.baseDirectory = baseDirectory
            return true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // preview.js also sends a previewReady handshake. The probe keeps
            // the initial render reliable if WebKit delivers didFinish before
            // the script message or if the message is delayed under load.
            confirmJavaScriptReadiness()
        }

        private func confirmJavaScriptReadiness() {
            guard let webView else { return }
            webView.evaluateJavaScript("typeof window.mermarkRender === 'function'") { [weak self] result, error in
                guard let self else { return }
                if error == nil, (result as? Bool) == true {
                    self.readinessRetryCount = 0
                    self.isReady = true
                    self.applyScrollSync()
                    self.applyFontSize(self.pendingFontSize)
                    self.scheduleRender(immediate: true)
                    return
                }

                guard self.readinessRetryCount < 8 else {
                    if let error {
                        NSLog("Mermark preview readiness failed: %@", error.localizedDescription)
                    }
                    return
                }
                self.readinessRetryCount += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.confirmJavaScriptReadiness()
                }
            }
        }

        func setScrollSyncEnabled(_ enabled: Bool) {
            isScrollSyncEnabled = enabled
            applyScrollSync()
        }

        private func applyScrollSync() {
            guard let webView, isReady, appliedScrollSync != isScrollSyncEnabled else { return }
            appliedScrollSync = isScrollSyncEnabled
            webView.evaluateJavaScript("window.mermarkSetScrollSync(\(isScrollSyncEnabled))")
        }

        func applyFontSize(_ size: Double) {
            guard let webView, isReady else { return }
            webView.evaluateJavaScript("window.mermarkSetFontSize(\(size))") { _, error in
                if let error {
                    NSLog("Mermark font size update failed: %@", error.localizedDescription)
                }
            }
        }

        func scheduleRender(immediate: Bool = false) {
            guard isReady, let webView else { return }

            // The FileDocument binding is sometimes populated before
            // updateNSView is called. Use it only to recover non-empty source;
            // an empty binding must never overwrite an accepted document.
            if pendingMarkdown.isEmpty,
               let providedMarkdown = markdownProvider?(),
               !providedMarkdown.isEmpty {
                pendingMarkdown = providedMarkdown
                hasSeenNonEmptyMarkdown = true
            }
            let markdown = pendingMarkdown
            let basePath = pendingBaseDirectory?.path ?? ""
            if scheduledPayload?.markdown == markdown,
               scheduledPayload?.basePath == basePath {
                return
            }
            if submittedPayload?.markdown == markdown,
               submittedPayload?.basePath == basePath {
                return
            }

            renderWorkItem?.cancel()
            scheduledPayload = (markdown, basePath)
            let workItem = DispatchWorkItem { [weak self, weak webView] in
                guard let self, let webView else { return }
                self.scheduledPayload = nil
                self.submittedPayload = (markdown, basePath)
                let payload: [String: Any] = [
                    "markdown": markdown,
                    "baseDirectory": basePath
                ]
                guard
                    let data = try? JSONSerialization.data(withJSONObject: payload),
                    let json = String(data: data, encoding: .utf8)
                else { return }

                webView.evaluateJavaScript("window.mermarkRender(\(json))") { _, error in
                    if let error {
                        NSLog("Mermark preview render failed: %@", error.localizedDescription)
                    }
                }
            }
            renderWorkItem = workItem

            let milliseconds = immediate
                ? 0
                : UserDefaults.standard.double(forKey: "previewDebounceMilliseconds")
            let delay = milliseconds > 0 ? milliseconds / 1000 : (immediate ? 0 : 0.15)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard
                message.name == "mermark",
                let body = message.body as? [String: Any],
                let action = body["action"] as? String
            else { return }

            switch action {
            case "previewReady":
                readinessRetryCount = 0
                isReady = true
                appliedScrollSync = nil
                applyScrollSync()
                applyFontSize(pendingFontSize)
                scheduleRender(immediate: true)
            case "previewError":
                let message = body["message"] as? String ?? "Unknown JavaScript error"
                NSLog("Mermark preview runtime failed: %@", message)
            case "previewRendered":
                let markdownLength = (body["markdownLength"] as? NSNumber)?.intValue ?? 0
                if markdownLength > 0 {
                    hasCompletedInitialNonEmptyRender = true
                }
            case "previewScrolled":
                guard isScrollSyncEnabled else { return }
                let line = (body["line"] as? NSNumber)?.intValue ?? 1
                let fraction = (body["fraction"] as? NSNumber)?.doubleValue ?? 0
                onSourceScroll?(
                    SourceScrollPosition(line: line, fraction: fraction)
                )
            case "openLink":
                guard let href = body["href"] as? String else { return }
                openLink(href)
            case "copyText":
                guard let text = body["text"] as? String else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            case "saveSVG":
                guard let svg = body["text"] as? String else { return }
                let name = body["name"] as? String ?? "diagram"
                PreviewController.save(
                    data: Data(svg.utf8),
                    suggestedName: name,
                    extension: "svg",
                    allowedType: "public.svg-image"
                )
            default:
                break
            }
        }

        private func openLink(_ href: String) {
            if href.hasPrefix("#") {
                return
            }

            if let url = URL(string: href),
               let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                NSWorkspace.shared.open(url)
                return
            }

            guard let localURL = resolveLocalLink(href) else { return }
            if isMarkdownFile(localURL) {
                openInMermark(localURL)
            } else {
                NSWorkspace.shared.open(localURL)
            }
        }

        private func resolveLocalLink(_ href: String) -> URL? {
            guard let baseDirectory = pendingBaseDirectory?.standardizedFileURL else { return nil }

            // Markdown references can contain both URL escaping and a fragment
            // such as "notes.md#heading". Keep the file path usable while still
            // allowing the target document to be opened in Mermark.
            let path = href.split(separator: "#", maxSplits: 1).first.map(String.init) ?? href
            let decodedPath = path.removingPercentEncoding ?? path
            let localURL = URL(
                fileURLWithPath: decodedPath,
                relativeTo: baseDirectory
            ).standardizedFileURL

            guard localURL.path.hasPrefix(baseDirectory.path) else { return nil }
            return localURL
        }

        private func isMarkdownFile(_ url: URL) -> Bool {
            let pathExtension = url.pathExtension.lowercased()
            if ["md", "markdown", "mdown", "mkd"].contains(pathExtension) {
                return true
            }

            return UTType(filenameExtension: pathExtension)?
                .conforms(to: .mermarkMarkdown) == true
        }

        private func openInMermark(_ url: URL) {
            let applicationURL = Bundle.main.bundleURL
            guard applicationURL.pathExtension == "app" else {
                // SwiftPM executables do not have an app bundle to target.
                // Release builds always have one, so this is only a fallback.
                NSWorkspace.shared.open(url)
                return
            }

            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true

            Task { @MainActor in
                do {
                    _ = try await NSWorkspace.shared.open(
                        [url],
                        withApplicationAt: applicationURL,
                        configuration: configuration
                    )
                } catch {
                    NSLog("Mermark failed to open linked Markdown file: %@", error.localizedDescription)
                    NSSound.beep()
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                openLink(url.absoluteString)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

private final class MermarkPreviewWebView: WKWebView {
    weak var findController: PreviewController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if modifiers.contains(.command), key == "f" {
            findController?.showFind()
            return true
        }
        if modifiers.contains(.command), key == "g" {
            if modifiers.contains(.shift) {
                findController?.findPrevious()
            } else {
                findController?.findNext()
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
