import AppKit
import Combine

enum SidebarSection: String, CaseIterable, Identifiable {
    case outline
    case document

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outline:
            "大纲"
        case .document:
            "文档"
        }
    }
}

@MainActor
final class WindowLayoutStore: ObservableObject {
    static let shared = WindowLayoutStore()
    static let windowFrameAutosaveName = "Mermark.EditorWindow.Frame"

    private enum Keys {
        static let viewMode = "windowLayout.viewMode"
        static let showSidebar = "windowLayout.showSidebar"
        static let sidebarSection = "windowLayout.sidebarSection"
        static let lineWrappingEnabled = "windowLayout.lineWrappingEnabled"
    }

    @Published var viewMode: EditorViewMode {
        didSet { defaults.set(viewMode.rawValue, forKey: Keys.viewMode) }
    }

    @Published var showSidebar: Bool {
        didSet { defaults.set(showSidebar, forKey: Keys.showSidebar) }
    }

    @Published var sidebarSection: SidebarSection {
        didSet { defaults.set(sidebarSection.rawValue, forKey: Keys.sidebarSection) }
    }

    @Published var isLineWrappingEnabled: Bool {
        didSet { defaults.set(isLineWrappingEnabled, forKey: Keys.lineWrappingEnabled) }
    }

    private let defaults: UserDefaults

    // AppKit does not retain a SwiftUI scene's host window, so this weakly
    // tracks windows whose persisted frame has already been applied.
    private let restoredWindows = NSHashTable<NSWindow>.weakObjects()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        viewMode = defaults
            .string(forKey: Keys.viewMode)
            .flatMap(EditorViewMode.init(rawValue:)) ?? .split

        if let value = defaults.object(forKey: Keys.showSidebar) as? Bool {
            showSidebar = value
        } else {
            showSidebar = true
        }

        sidebarSection = defaults
            .string(forKey: Keys.sidebarSection)
            .flatMap(SidebarSection.init(rawValue:)) ?? .outline

        if let value = defaults.object(forKey: Keys.lineWrappingEnabled) as? Bool {
            isLineWrappingEnabled = value
        } else {
            // Keep the editor's existing default behavior: long lines wrap to
            // the visible editor width until the user changes the toggle.
            isLineWrappingEnabled = true
        }
    }

    func selectSidebarSection(_ section: SidebarSection) {
        guard showSidebar else { return }
        sidebarSection = section
    }

    func cycleViewMode() {
        switch viewMode {
        case .split: viewMode = .preview
        case .preview: viewMode = .editor
        case .editor: viewMode = .split
        }
    }

    func applyLastLayoutToWindow(_ window: NSWindow) {
        guard !restoredWindows.contains(window) else { return }
        restoredWindows.add(window)

        // Saving under a fixed name restores both the last window origin and
        // its dimensions across launches, while keeping one shared record for
        // every document window.
        _ = window.setFrameAutosaveName(Self.windowFrameAutosaveName)
        _ = window.setFrameUsingName(Self.windowFrameAutosaveName)
    }
}
