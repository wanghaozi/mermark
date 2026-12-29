import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

extension WKWebsiteDataStore {
    @MainActor
    static let mermarkNonPersistent = WKWebsiteDataStore.nonPersistent()
}

struct PreviewWebView: NSViewRepresentable {
    @AppStorage("mermaidShowsGrid") private var showsDiagramGrid = false
    let document: MarkdownDocument
    let baseDirectory: URL?
    let fontSize: Double
    var theme: AppTheme = .githubLight
    var mermaidStyle: MermaidDiagramStyle = .cleanCard
    var isThemePreview: Bool = false
    let controller: PreviewController
    let isScrollSyncEnabled: Bool
    let onSourceScroll: ((SourceScrollPosition) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, showsDiagramGrid: $showsDiagramGrid)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .mermarkNonPersistent
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.setURLSchemeHandler(context.coordinator.resourceHandler, forURLScheme: "mermark-resource")
        configuration.userContentController.add(context.coordinator, name: "mermark")

        let webView = MermarkPreviewWebView(frame: .zero, configuration: configuration)
        webView.findController = controller
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.requestPreview(document, baseDirectory: baseDirectory)
        context.coordinator.pendingFontSize = fontSize
        context.coordinator.pendingTheme = theme
        context.coordinator.pendingMermaidStyle = mermaidStyle
        context.coordinator.pendingThemeIsPreview = isThemePreview
        context.coordinator.setScrollSyncEnabled(isScrollSyncEnabled)
        context.coordinator.onSourceScroll = onSourceScroll
        controller.attach(webView, renderQueue: context.coordinator.renderQueue)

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
        context.coordinator.requestPreview(document, baseDirectory: baseDirectory)

        let fontSizeChanged = abs(context.coordinator.pendingFontSize - fontSize) > 0.01
        if fontSizeChanged {
            context.coordinator.pendingFontSize = fontSize
        }

        let themeChanged = context.coordinator.pendingTheme.id != theme.id
        let styleChanged = context.coordinator.pendingMermaidStyle != mermaidStyle
        context.coordinator.pendingTheme = theme
        context.coordinator.pendingMermaidStyle = mermaidStyle
        context.coordinator.pendingThemeIsPreview = isThemePreview

        context.coordinator.setScrollSyncEnabled(isScrollSyncEnabled)
        context.coordinator.onSourceScroll = onSourceScroll

        if fontSizeChanged {
            context.coordinator.applyFontSize(fontSize)
        }
        if themeChanged || styleChanged || context.coordinator.appliedThemeID != theme.id || context.coordinator.appliedMermaidStyle != mermaidStyle {
            context.coordinator.applyTheme(theme, mermaidStyle: mermaidStyle, isPreview: isThemePreview)
        }
        context.coordinator.applyDiagramGrid(showsDiagramGrid)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.controller.diagramOverlay?.close()
        webView.stopLoading()
        coordinator.renderQueue.invalidate()
        coordinator.controller.detach(webView)
        coordinator.onSourceScroll = nil
        coordinator.resourceHandler.baseDirectory = nil
        (webView as? MermarkPreviewWebView)?.findController = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mermark")
        webView.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        let controller: PreviewController
        let showsDiagramGrid: Binding<Bool>
        var appliedDiagramGrid: Bool?
        let resourceHandler = LocalResourceSchemeHandler()
        let renderQueue = PreviewRenderQueue()
        var pendingBaseDirectory: URL?
        var pendingFontSize: Double = 13
        var pendingTheme: AppTheme = .githubLight
        var pendingMermaidStyle: MermaidDiagramStyle = .cleanCard
        var pendingThemeIsPreview = false
        var appliedThemeID: AppThemeID?
        var appliedMermaidStyle: MermaidDiagramStyle?
        private var currentNavigation: WKNavigation?
        private var isReady: Bool { renderQueue.isReady }
        private(set) var isScrollSyncEnabled = false
        private var appliedScrollSync: Bool?
        var onSourceScroll: ((SourceScrollPosition) -> Void)?

        init(controller: PreviewController, showsDiagramGrid: Binding<Bool>) {
            self.controller = controller
            self.showsDiagramGrid = showsDiagramGrid
            super.init()
            configureRenderQueue()
        }

        func applyDiagramGrid(_ visible: Bool) {
            controller.diagramOverlay?.setGrid(visible)
            guard let webView, isReady, appliedDiagramGrid != visible else { return }
            appliedDiagramGrid = visible
            webView.evaluateJavaScript("window.mermarkSetDiagramGrid(\(visible))")
        }

        func requestPreview(_ document: MarkdownDocument, baseDirectory: URL?) {
            pendingBaseDirectory = baseDirectory
            renderQueue.update(markdown: document.text, baseDirectory: baseDirectory, changeID: document.changeID)
        }

        private func configureRenderQueue() {
            renderQueue.onExpect = { [weak self] ticket in
                self?.webView?.evaluateJavaScript("window.mermarkExpectRevision(\(ticket.revision), '\(ticket.pageID)')")
            }
            renderQueue.onSubmit = { [weak self] request, ticket in
                guard let self, let webView else { return }
                // Let WebKit bridge structured arguments. Swift never builds
                // a JSON-encoded JavaScript program from the document text.
                Task { @MainActor [weak self, weak webView] in
                    guard let self, let webView, renderQueue.isLatest(ticket) else { return }
                    controller.diagramOverlay?.close()
                    resourceHandler.baseDirectory = request.baseDirectory
                    do {
                        _ = try await webView.callAsyncJavaScript(
                            "window.mermarkRender({markdown, baseDirectory, revision, pageID, diagramDelayMilliseconds})",
                            arguments: [
                                "markdown": request.markdown,
                                "baseDirectory": request.baseDirectory?.path ?? "",
                                "revision": ticket.revision,
                                "pageID": ticket.pageID,
                                "diagramDelayMilliseconds": request.diagramDelayMilliseconds
                            ],
                            in: nil,
                            contentWorld: .page
                        )
                    } catch {
                        renderQueue.receive(ticket, error: error.localizedDescription)
                        NSLog("Mermark preview submission failed: %@", error.localizedDescription)
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            currentNavigation = navigation
            renderQueue.pageDidStart()
            appliedScrollSync = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === currentNavigation else { return }
            renderQueue.pageDidBecomeReady()
            applyScrollSync()
            applyFontSize(pendingFontSize)
            appliedThemeID = nil
            appliedMermaidStyle = nil
            applyTheme(pendingTheme, mermaidStyle: pendingMermaidStyle, isPreview: pendingThemeIsPreview)
            appliedDiagramGrid = nil
            applyDiagramGrid(showsDiagramGrid.wrappedValue)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard navigation === currentNavigation else { return }
            renderQueue.pageDidFail(error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard navigation === currentNavigation else { return }
            renderQueue.pageDidFail(error.localizedDescription)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            currentNavigation = nil
            renderQueue.pageDidStart()
            webView.reload()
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

        func applyTheme(_ theme: AppTheme, mermaidStyle: MermaidDiagramStyle, isPreview: Bool) {
            controller.diagramOverlay?.setTheme(theme)
            guard let webView, isReady, appliedThemeID != theme.id || appliedMermaidStyle != mermaidStyle else { return }
            appliedThemeID = theme.id
            appliedMermaidStyle = mermaidStyle
            Task { @MainActor [weak webView] in
                guard let webView else { return }
                do {
                    _ = try await webView.callAsyncJavaScript(
                        "window.mermarkSetTheme?.(theme, { isPreview })",
                        arguments: ["theme": theme.previewPayload(mermaidStyle: mermaidStyle), "isPreview": isPreview],
                        in: nil,
                        contentWorld: .page
                    )
                } catch {
                    NSLog("Mermark theme update failed: %@", error.localizedDescription)
                }
            }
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
            case "openDiagram":
                guard let svg = body["svg"] as? String, let webView else { return }
                controller.diagramOverlay?.close()
                let viewer = DiagramOverlayController(
                    source: webView,
                    svg: svg,
                    number: (body["number"] as? Int) ?? 1,
                    showsGrid: showsDiagramGrid.wrappedValue,
                    theme: pendingTheme
                )
                viewer.onGridChange = { [weak self] visible in
                    self?.showsDiagramGrid.wrappedValue = visible
                    self?.applyDiagramGrid(visible)
                }
                viewer.onClose = { [weak self] in self?.controller.diagramOverlay = nil }
                controller.diagramOverlay = viewer
            case "setDiagramGrid":
                guard let visible = body["visible"] as? Bool else { return }
                appliedDiagramGrid = visible
                showsDiagramGrid.wrappedValue = visible
            case "previewRendering", "previewRendered", "previewError":
                guard let revision = body["revision"] as? Int, let pageID = body["pageID"] as? String else { return }
                let ticket = PreviewRenderQueue.Ticket(revision: revision, pageID: pageID)
                if action == "previewRendering" {
                    renderQueue.beginRendering(ticket)
                    return
                }
                let error = action == "previewError"
                    ? (body["message"] as? String ?? "预览渲染失败。")
                    : nil
                renderQueue.receive(ticket, error: error, diagramError: body["diagramError"] as? String)
                if let error { NSLog("Mermark preview runtime failed: %@", error) }
            case "previewScrolled":
                guard isScrollSyncEnabled, isReady,
                      let revision = body["revision"] as? Int, let pageID = body["pageID"] as? String,
                      renderQueue.isLatest(.init(revision: revision, pageID: pageID)) else { return }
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
        if EditorCommands.performKeyEquivalentBeforePreview(event) {
            return true
        }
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
