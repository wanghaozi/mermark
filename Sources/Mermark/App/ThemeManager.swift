import Combine
import Foundation
import SwiftUI

@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    private enum Keys {
        static let mode = "theme.mode"
        static let lightTheme = "theme.light"
        static let darkTheme = "theme.dark"
        static let mermaidStyle = "theme.mermaidStyle"
    }

    private static let appleInterfaceThemeChanged = Notification.Name("AppleInterfaceThemeChangedNotification")

    @Published var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Keys.mode) }
    }

    @Published var lightThemeID: AppThemeID {
        didSet { defaults.set(lightThemeID.rawValue, forKey: Keys.lightTheme) }
    }

    @Published var darkThemeID: AppThemeID {
        didSet { defaults.set(darkThemeID.rawValue, forKey: Keys.darkTheme) }
    }

    @Published var mermaidStyle: MermaidDiagramStyle {
        didSet { defaults.set(mermaidStyle.rawValue, forKey: Keys.mermaidStyle) }
    }

    @Published private(set) var systemIsDark: Bool
    @Published private(set) var previewThemeID: AppThemeID?

    private let defaults: UserDefaults
    private nonisolated(unsafe) var appearanceObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        systemIsDark: Bool? = nil,
        observeSystemAppearance: Bool = true
    ) {
        self.defaults = defaults

        themeMode = defaults.string(forKey: Keys.mode)
            .flatMap(ThemeMode.init(rawValue:)) ?? .system

        if let rawLight = defaults.string(forKey: Keys.lightTheme),
           let id = AppThemeID(rawValue: rawLight),
           !AppTheme.theme(for: id).isDark {
            lightThemeID = id
        } else {
            lightThemeID = .githubLight
        }

        if let rawDark = defaults.string(forKey: Keys.darkTheme),
           let id = AppThemeID(rawValue: rawDark),
           AppTheme.theme(for: id).isDark {
            darkThemeID = id
        } else {
            darkThemeID = .githubDark
        }

        mermaidStyle = defaults.string(forKey: Keys.mermaidStyle)
            .flatMap(MermaidDiagramStyle.init(rawValue:)) ?? .cleanCard

        self.systemIsDark = systemIsDark ?? Self.readSystemIsDark()

        if observeSystemAppearance {
            appearanceObserver = DistributedNotificationCenter.default().addObserver(
                forName: Self.appleInterfaceThemeChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.systemIsDark = Self.readSystemIsDark()
                }
            }
        }
    }

    deinit {
        if let appearanceObserver {
            DistributedNotificationCenter.default().removeObserver(appearanceObserver)
        }
    }

    var isPreviewing: Bool {
        previewThemeID != nil
    }

    var committedThemeID: AppThemeID {
        switch themeMode {
        case .system:
            systemIsDark ? darkThemeID : lightThemeID
        case .light:
            lightThemeID
        case .dark:
            darkThemeID
        }
    }

    var activeThemeID: AppThemeID {
        previewThemeID ?? committedThemeID
    }

    var committedTheme: AppTheme {
        AppTheme.theme(for: committedThemeID)
    }

    var activeTheme: AppTheme {
        AppTheme.theme(for: activeThemeID)
    }

    var preferredColorScheme: ColorScheme? {
        if previewThemeID != nil {
            return activeTheme.isDark ? .dark : .light
        }
        switch themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func updateSystemAppearance(isDark: Bool) {
        systemIsDark = isDark
    }

    func selectTheme(_ id: AppThemeID) {
        previewThemeID = nil
        let targetIsDark = AppTheme.theme(for: id).isDark
        if targetIsDark {
            darkThemeID = id
        } else {
            lightThemeID = id
        }

        switch themeMode {
        case .system:
            if targetIsDark != systemIsDark {
                themeMode = targetIsDark ? .dark : .light
            }
        case .light:
            if targetIsDark {
                themeMode = .dark
            }
        case .dark:
            if !targetIsDark {
                themeMode = .light
            }
        }
    }

    func toggleLightDark() {
        previewThemeID = nil
        themeMode = committedTheme.isDark ? .light : .dark
    }

    func beginPreview(_ id: AppThemeID) {
        previewThemeID = id
    }

    func endPreview(_ id: AppThemeID) {
        if previewThemeID == id {
            previewThemeID = nil
        }
    }

    func cancelPreview() {
        previewThemeID = nil
    }

    private static func readSystemIsDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}
