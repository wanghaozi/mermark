import AppKit
import Combine
import SwiftUI

@MainActor
final class FontManager: ObservableObject {
    static let shared = FontManager()

    static let defaultSidebarFontSize: Double = 13
    static let sidebarFontSizeRange: ClosedRange<Double> = 11...20

    @Published var editorFontSize: Double {
        didSet {
            UserDefaults.standard.set(editorFontSize, forKey: "editorFontSize")
            NotificationCenter.default.post(name: .editorFontSizeDidChange, object: nil)
        }
    }

    @Published var sidebarFontSize: Double {
        didSet {
            let clamped = min(max(sidebarFontSize, Self.sidebarFontSizeRange.lowerBound), Self.sidebarFontSizeRange.upperBound)
            if clamped != sidebarFontSize {
                sidebarFontSize = clamped
                return
            }
            UserDefaults.standard.set(sidebarFontSize, forKey: "sidebarFontSize")
        }
    }

    private init() {
        let stored = UserDefaults.standard.double(forKey: "editorFontSize")
        editorFontSize = stored >= 8 ? stored : 13

        let storedSidebar = UserDefaults.standard.double(forKey: "sidebarFontSize")
        sidebarFontSize = Self.sidebarFontSizeRange.contains(storedSidebar)
            ? storedSidebar
            : Self.defaultSidebarFontSize
    }

    func increaseFontSize() {
        editorFontSize = min(editorFontSize + 1, 32)
    }

    func decreaseFontSize() {
        editorFontSize = max(editorFontSize - 1, 8)
    }

    func resetFontSize() {
        editorFontSize = 13
    }

    func resetSidebarFontSize() {
        sidebarFontSize = Self.defaultSidebarFontSize
    }
}

extension Notification.Name {
    static let editorFontSizeDidChange = Notification.Name("mermark.editorFontSizeDidChange")
}
