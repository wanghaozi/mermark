import AppKit
import Combine
import SwiftUI

@MainActor
final class FontManager: ObservableObject {
    static let shared = FontManager()

    @Published var editorFontSize: Double {
        didSet {
            UserDefaults.standard.set(editorFontSize, forKey: "editorFontSize")
            NotificationCenter.default.post(name: .editorFontSizeDidChange, object: nil)
        }
    }

    private init() {
        let stored = UserDefaults.standard.double(forKey: "editorFontSize")
        editorFontSize = stored >= 8 ? stored : 13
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
}

extension Notification.Name {
    static let editorFontSizeDidChange = Notification.Name("mermark.editorFontSizeDidChange")
}
