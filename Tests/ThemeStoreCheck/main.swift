import AppKit
import Foundation

@main
struct ThemeStoreCheck {
    @MainActor
    static func main() {
        _ = NSApplication.shared

        // 1. Validate catalog completeness and metadata.
        require(AppTheme.allThemes.count == 10, "expected 10 built-in themes")
        require(AppTheme.lightThemes.count == 5, "expected 5 light themes")
        require(AppTheme.darkThemes.count == 5, "expected 5 dark themes")
        require(Set(AppTheme.allThemes.map(\.id)).count == 10, "theme IDs must be unique")

        for theme in AppTheme.lightThemes {
            require(!theme.isDark, "\(theme.id.rawValue) must be light")
        }
        for theme in AppTheme.darkThemes {
            require(theme.isDark, "\(theme.id.rawValue) must be dark")
        }

        let compatibleIDs = Set(AppTheme.allThemes.filter(\.isGitHubCompatible).map(\.id))
        require(compatibleIDs == [.githubLight, .githubDark], "only GitHub Light/Dark should be marked GitHub compatible")

        let hexRegex = try! NSRegularExpression(pattern: "^#[0-9a-f]{6}$")
        let requiredColorKeys = [
            "background", "mainBkg", "textColor", "nodeBorder",
            "secondaryBkg", "secondaryBorder", "clusterBkg", "clusterBorder",
            "noteBkg", "noteBorder", "noteText", "lineColor", "actorLineColor", "edgeLabelBackground"
        ]
        let forbiddenYellows: Set<String> = ["#ffffde", "#fff5ad"]
        for theme in AppTheme.allThemes {
            for style in MermaidDiagramStyle.allCases {
                let mermaid = theme.mermaidPalette(for: style).payload
                require(mermaid["theme"] == "base", "\(theme.id.rawValue).\(style.rawValue) must use base theme")
                for key in requiredColorKeys {
                    let value = mermaid[key] ?? ""
                    let range = NSRange(location: 0, length: value.utf16.count)
                    require(hexRegex.firstMatch(in: value, range: range) != nil, "invalid hex \(value) for \(theme.id.rawValue).\(style.rawValue).\(key)")
                    require(!forbiddenYellows.contains(value.lowercased()), "forbidden default yellow \(value) for \(theme.id.rawValue).\(style.rawValue).\(key)")
                }
            }
        }

        // 2. Validate ThemeManager defaults, pairing, and persistence.
        let suiteName = "Mermark.ThemeStoreCheck"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ThemeManager(defaults: defaults, systemIsDark: false, observeSystemAppearance: false)
        require(manager.themeMode == .system, "default mode must be system")
        require(manager.lightThemeID == .githubLight, "default light theme must be github-light")
        require(manager.darkThemeID == .githubDark, "default dark theme must be github-dark")
        require(manager.mermaidStyle == .cleanCard, "default mermaid style must be clean-card")
        require(manager.activeThemeID == .githubLight, "system light must resolve to github-light")

        manager.updateSystemAppearance(isDark: true)
        require(manager.activeThemeID == .githubDark, "system dark must resolve to github-dark")

        // 3. Validate transient hover preview & stale-ID guard.
        manager.beginPreview(.xuan)
        require(manager.isPreviewing, "preview flag must be true")
        require(manager.activeThemeID == .xuan, "preview must override active theme")
        require(manager.committedThemeID == .githubDark, "preview must not mutate committed theme")
        require(manager.preferredColorScheme == .light, "preview must report preview theme polarity")

        manager.beginPreview(.mo)
        manager.endPreview(.xuan) // stale exit must not clear newer preview
        require(manager.activeThemeID == .mo, "stale endPreview must not clear newer hover target")

        manager.cancelPreview()
        require(!manager.isPreviewing, "cancelPreview must clear preview state")
        require(manager.activeThemeID == .githubDark, "cancelPreview must restore committed theme")

        // 4. Validate selectTheme polarity switching and persistence.
        manager.updateSystemAppearance(isDark: false)
        manager.selectTheme(.xuan)
        require(manager.themeMode == .system, "selecting light theme in system light keeps system mode")
        require(manager.lightThemeID == .xuan, "light pairing should update to xuan")
        require(manager.activeThemeID == .xuan, "active theme should be xuan")

        manager.selectTheme(.mo)
        require(manager.themeMode == .dark, "selecting dark theme in system light switches to dark mode")
        require(manager.darkThemeID == .mo, "dark pairing should update to mo")
        require(manager.activeThemeID == .mo, "active theme should be mo")

        manager.toggleLightDark()
        require(manager.themeMode == .light, "toggleLightDark from dark should switch to light")
        require(manager.activeThemeID == .xuan, "light mode should use paired xuan theme")

        manager.mermaidStyle = .softBlue

        let restored = ThemeManager(defaults: defaults, systemIsDark: true, observeSystemAppearance: false)
        require(restored.themeMode == .light, "persisted mode must restore")
        require(restored.lightThemeID == .xuan, "persisted light theme must restore")
        require(restored.darkThemeID == .mo, "persisted dark theme must restore")
        require(restored.mermaidStyle == .softBlue, "persisted mermaid style must restore")

        // 5. Validate syntax highlighter applies custom theme palettes.
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        textView.string = "# 标题\n正文 `code`"
        MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: 14, theme: .xuan)
        let headingColor = textView.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor
        let bodyOffset = (textView.string as NSString).range(of: "正文").location
        let bodyColor = textView.textStorage!.attribute(.foregroundColor, at: bodyOffset, effectiveRange: nil) as! NSColor
        let codeOffset = (textView.string as NSString).range(of: "code").location
        let codeColor = textView.textStorage!.attribute(.foregroundColor, at: codeOffset, effectiveRange: nil) as! NSColor
        require(headingColor == AppTheme.xuan.syntax.heading.nsColor, "xuan heading color mismatch")
        require(bodyColor == AppTheme.xuan.syntax.base.nsColor, "xuan body color mismatch")
        require(codeColor == AppTheme.xuan.syntax.code.nsColor, "xuan code color mismatch")

        MarkdownSyntaxHighlighter.apply(to: textView, baseFontSize: 14, theme: .mo)
        let moHeadingColor = textView.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor
        let moBodyColor = textView.textStorage!.attribute(.foregroundColor, at: bodyOffset, effectiveRange: nil) as! NSColor
        require(moHeadingColor == AppTheme.mo.syntax.heading.nsColor, "mo heading color mismatch")
        require(moBodyColor == AppTheme.mo.syntax.base.nsColor, "mo body color mismatch")

        print("Theme store checks passed.")
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Check failed: \(message)\n".utf8))
        exit(1)
    }
}
