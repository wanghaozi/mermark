import Foundation

@main
struct LayoutStoreCheck {
    @MainActor
    static func main() {
        let suiteName = "Mermark.LayoutStoreCheck"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let initial = WindowLayoutStore(defaults: defaults)
        require(initial.viewMode == .split, "default view mode")
        require(initial.showSidebar, "default sidebar visibility")
        require(initial.sidebarSection == .outline, "default sidebar section")
        require(initial.isLineWrappingEnabled, "default line wrapping")

        initial.viewMode = .preview
        initial.showSidebar = false
        initial.sidebarSection = .document
        initial.isLineWrappingEnabled = false

        let restored = WindowLayoutStore(defaults: defaults)
        require(restored.viewMode == .preview, "view mode must be restored")
        require(!restored.showSidebar, "sidebar visibility must be restored")
        require(restored.sidebarSection == .document, "sidebar section must be restored")
        require(!restored.isLineWrappingEnabled, "line wrapping must be restored")

        defaults.removePersistentDomain(forName: suiteName)
        print("Layout store checks passed.")
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Check failed: \(message)\n".utf8))
        exit(1)
    }
}
