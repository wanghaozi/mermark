import AppKit
import SwiftUI

@MainActor
final class HomeWindowController: NSObject, NSWindowDelegate {
    static let shared = HomeWindowController()
    static let openPanelIdentifier = NSUserInterfaceItemIdentifier("MermarkFileImporter")

    private var homeWindow: NSWindow?
    private var isPresentingLaunchHome = false
    private var hasExplicitNewDocumentRequest = false

    func prepareForExplicitNewDocument() {
        hasExplicitNewDocumentRequest = true
        isPresentingLaunchHome = false
    }

    private override init() {
        super.init()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
    }

    func show() {
        let window = homeWindow ?? makeWindow()
        homeWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showOnLaunchIfNeeded() {
        guard !hasVisibleFileBackedDocumentWindow else {
            return
        }

        isPresentingLaunchHome = true
        hasExplicitNewDocumentRequest = false
        dismissLaunchUntitledDocuments()
        show()
        dismissLaunchOpenPanel()

        for delay in [0.05, 0.15, 0.35, 0.8, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                if self.hasVisibleFileBackedDocumentWindow {
                    self.close()
                } else if self.isPresentingLaunchHome && !self.hasExplicitNewDocumentRequest {
                    self.dismissLaunchUntitledDocuments()
                    self.dismissLaunchOpenPanel()
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.isPresentingLaunchHome = false
        }
    }

    private func dismissLaunchUntitledDocuments() {
        guard isPresentingLaunchHome,
              !hasExplicitNewDocumentRequest,
              !hasVisibleFileBackedDocumentWindow else {
            return
        }

        var closedUntitled = false
        for document in NSDocumentController.shared.documents where isAutoUntitledDocument(document) {
            document.close()
            closedUntitled = true
        }

        if closedUntitled {
            homeWindow?.makeKeyAndOrderFront(nil)
        }
    }

    private func dismissLaunchOpenPanel() {
        guard isPresentingLaunchHome, let homeWindow, homeWindow.isVisible else {
            return
        }

        var dismissedPanel = false
        for window in NSApp.windows {
            guard let panel = window as? NSOpenPanel,
                  panel.isVisible,
                  panel.sheetParent == nil,
                  panel.identifier != Self.openPanelIdentifier else {
                continue
            }

            panel.cancel(nil)
            dismissedPanel = true
        }

        if dismissedPanel {
            homeWindow.makeKeyAndOrderFront(nil)
        }
    }

    func close() {
        guard let window = homeWindow else { return }
        isPresentingLaunchHome = false
        homeWindow = nil
        window.delegate = nil
        window.orderOut(nil)
        window.contentViewController = nil
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === homeWindow else { return }
        isPresentingLaunchHome = false
        homeWindow = nil
        window.delegate = nil
        window.contentViewController = nil
    }

    private var hasVisibleFileBackedDocumentWindow: Bool {
        NSApp.windows.contains { window in
            window.isVisible && window !== homeWindow && isFileBackedDocumentWindow(window)
        }
    }

    private func isFileBackedDocumentWindow(_ window: NSWindow) -> Bool {
        if window.representedURL != nil {
            return true
        }

        guard let document = window.windowController?.document as? NSDocument else {
            return false
        }

        return document.fileURL != nil
    }

    private func isAutoUntitledDocument(_ document: NSDocument) -> Bool {
        document.fileURL == nil && !document.isDocumentEdited
    }

    private func isDocumentWindow(_ window: NSWindow) -> Bool {
        if window.representedURL != nil {
            return true
        }

        guard let document = window.windowController?.document as? NSDocument else {
            return false
        }

        return document.windowControllers.contains { $0.window === window }
    }

    private func makeWindow() -> NSWindow {
        let hostingController = NSHostingController(
            rootView: HomeView()
                .environmentObject(RecentDocumentsStore.shared)
                .environmentObject(ThemeManager.shared)
        )
        let window = NSWindow(contentViewController: hostingController)

        window.title = "Mermark"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 860, height: 620))
        window.minSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.tabbingMode = .disallowed
        window.center()
        window.setFrameAutosaveName("MermarkHomeWindow")

        return window
    }

    @objc private func handleWindowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window !== homeWindow else {
            return
        }

        if isPresentingLaunchHome && !hasExplicitNewDocumentRequest {
            if isFileBackedDocumentWindow(window) {
                close()
            } else if let document = window.windowController?.document as? NSDocument,
                      isAutoUntitledDocument(document) {
                document.close()
                homeWindow?.makeKeyAndOrderFront(nil)
            }
            return
        }

        if isDocumentWindow(window) {
            close()
        }
    }
}
