import AppKit
import Foundation
import SwiftUI

struct ThemeRGB: Equatable, Hashable, Sendable {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(hex: UInt32, alpha: Double = 1.0) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
        self.a = alpha
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    var hexString: String {
        let red = Int((r * 255.0).rounded())
        let green = Int((g * 255.0).rounded())
        let blue = Int((b * 255.0).rounded())
        return String(format: "#%02x%02x%02x", red, green, blue)
    }
}

enum ThemeMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

enum AppThemeID: String, CaseIterable, Identifiable, Sendable {
    case githubLight = "github-light"
    case xuan = "xuan"
    case bamboo = "bamboo"
    case mist = "mist"
    case editorial = "editorial"

    case githubDark = "github-dark"
    case mo = "mo"
    case songyan = "songyan"
    case nord = "nord"
    case dimmed = "dimmed"

    var id: String { rawValue }

    static let lightThemes: [AppThemeID] = [
        .githubLight, .xuan, .bamboo, .mist, .editorial
    ]

    static let darkThemes: [AppThemeID] = [
        .githubDark, .mo, .songyan, .nord, .dimmed
    ]
}

struct EditorSyntaxPalette: Equatable, Sendable {
    let base: ThemeRGB
    let heading: ThemeRGB
    let purple: ThemeRGB
    let list: ThemeRGB
    let green: ThemeRGB
    let code: ThemeRGB
    let link: ThemeRGB
    let table: ThemeRGB
}

enum MermaidDiagramStyle: String, CaseIterable, Identifiable, Sendable {
    case cleanCard = "clean-card"
    case softBlue = "soft-blue"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cleanCard: "清爽卡片"
        case .softBlue: "清爽浅蓝"
        }
    }

    var subtitle: String {
        switch self {
        case .cleanCard: "白底细框 · 清爽文档风"
        case .softBlue: "浅蓝填充 · 层次分明"
        }
    }
}

struct MermaidThemePalette: Equatable, Sendable {
    let mermaidBaseTheme: String
    let background: ThemeRGB
    let mainBkg: ThemeRGB
    let textColor: ThemeRGB
    let nodeBorder: ThemeRGB
    let secondaryBkg: ThemeRGB
    let secondaryBorder: ThemeRGB
    let clusterBkg: ThemeRGB
    let clusterBorder: ThemeRGB
    let noteBkg: ThemeRGB
    let noteBorder: ThemeRGB
    let noteText: ThemeRGB
    let lineColor: ThemeRGB
    let actorLineColor: ThemeRGB
    let edgeLabelBackground: ThemeRGB

    var payload: [String: String] {
        [
            "theme": mermaidBaseTheme,
            "background": background.hexString,
            "mainBkg": mainBkg.hexString,
            "textColor": textColor.hexString,
            "nodeBorder": nodeBorder.hexString,
            "secondaryBkg": secondaryBkg.hexString,
            "secondaryBorder": secondaryBorder.hexString,
            "clusterBkg": clusterBkg.hexString,
            "clusterBorder": clusterBorder.hexString,
            "noteBkg": noteBkg.hexString,
            "noteBorder": noteBorder.hexString,
            "noteText": noteText.hexString,
            "lineColor": lineColor.hexString,
            "actorLineColor": actorLineColor.hexString,
            "edgeLabelBackground": edgeLabelBackground.hexString
        ]
    }
}

struct AppTheme: Equatable, Identifiable, Sendable {
    let id: AppThemeID
    let name: String
    let subtitle: String
    let isDark: Bool
    let isGitHubCompatible: Bool

    let canvas: ThemeRGB
    let sidebarBackground: ThemeRGB
    let statusBarBackground: ThemeRGB
    let border: ThemeRGB
    let subtle: ThemeRGB
    let hover: ThemeRGB
    let text: ThemeRGB
    let mutedText: ThemeRGB
    let accent: ThemeRGB
    let outlineTitle: ThemeRGB
    let editorBackground: ThemeRGB
    let editorSelection: ThemeRGB

    let syntax: EditorSyntaxPalette
    let mermaid: MermaidThemePalette

    func mermaidPalette(for style: MermaidDiagramStyle) -> MermaidThemePalette {
        switch style {
        case .cleanCard:
            return mermaid
        case .softBlue:
            if isDark {
                return MermaidThemePalette(
                    mermaidBaseTheme: "base",
                    background: canvas,
                    mainBkg: ThemeRGB(hex: 0x162436),
                    textColor: ThemeRGB(hex: 0xe2e8f0),
                    nodeBorder: ThemeRGB(hex: 0x4c8bf5),
                    secondaryBkg: ThemeRGB(hex: 0x1c2f47),
                    secondaryBorder: ThemeRGB(hex: 0x3b82f6),
                    clusterBkg: ThemeRGB(hex: 0x111a27),
                    clusterBorder: ThemeRGB(hex: 0x29405e),
                    noteBkg: ThemeRGB(hex: 0x192c44),
                    noteBorder: ThemeRGB(hex: 0x3869a4),
                    noteText: ThemeRGB(hex: 0xbae6fd),
                    lineColor: ThemeRGB(hex: 0x7aa2d4),
                    actorLineColor: ThemeRGB(hex: 0x3b577c),
                    edgeLabelBackground: canvas
                )
            } else {
                return MermaidThemePalette(
                    mermaidBaseTheme: "base",
                    background: canvas,
                    mainBkg: ThemeRGB(hex: 0xeff6ff),
                    textColor: ThemeRGB(hex: 0x1e3a5f),
                    nodeBorder: ThemeRGB(hex: 0x60a5fa),
                    secondaryBkg: ThemeRGB(hex: 0xf0f9ff),
                    secondaryBorder: ThemeRGB(hex: 0x93c5fd),
                    clusterBkg: ThemeRGB(hex: 0xf8fafc),
                    clusterBorder: ThemeRGB(hex: 0xbfdbfe),
                    noteBkg: ThemeRGB(hex: 0xe0f2fe),
                    noteBorder: ThemeRGB(hex: 0x7dd3fc),
                    noteText: ThemeRGB(hex: 0x0c4a6e),
                    lineColor: ThemeRGB(hex: 0x475569),
                    actorLineColor: ThemeRGB(hex: 0x93c5fd),
                    edgeLabelBackground: canvas
                )
            }
        }
    }

    func previewPayload(mermaidStyle: MermaidDiagramStyle = .cleanCard) -> [String: Any] {
        [
            "id": id.rawValue,
            "isDark": isDark,
            "mermaidStyle": mermaidStyle.rawValue,
            "mermaid": mermaidPalette(for: mermaidStyle).payload
        ]
    }

    var previewPayload: [String: Any] {
        previewPayload(mermaidStyle: .cleanCard)
    }

    static let lightThemes: [AppTheme] = AppThemeID.lightThemes.map { theme(for: $0) }
    static let darkThemes: [AppTheme] = AppThemeID.darkThemes.map { theme(for: $0) }
    static let allThemes: [AppTheme] = lightThemes + darkThemes

    static func theme(for id: AppThemeID) -> AppTheme {
        switch id {
        case .githubLight: return .githubLight
        case .xuan: return .xuan
        case .bamboo: return .bamboo
        case .mist: return .mist
        case .editorial: return .editorial
        case .githubDark: return .githubDark
        case .mo: return .mo
        case .songyan: return .songyan
        case .nord: return .nord
        case .dimmed: return .dimmed
        }
    }

    static let githubLight = AppTheme(
        id: .githubLight,
        name: "GitHub 浅色",
        subtitle: "GitHub 官方兼容基线",
        isDark: false,
        isGitHubCompatible: true,
        canvas: ThemeRGB(hex: 0xffffff),
        sidebarBackground: ThemeRGB(hex: 0xf6f8fa),
        statusBarBackground: ThemeRGB(hex: 0xf6f8fa),
        border: ThemeRGB(hex: 0xd0d7de),
        subtle: ThemeRGB(hex: 0xf6f8fa),
        hover: ThemeRGB(hex: 0xeef1f4),
        text: ThemeRGB(hex: 0x1f2328),
        mutedText: ThemeRGB(hex: 0x656d76),
        accent: ThemeRGB(hex: 0x0969da),
        outlineTitle: ThemeRGB(hex: 0x294973),
        editorBackground: ThemeRGB(hex: 0xffffff),
        editorSelection: ThemeRGB(hex: 0xb6e3ff, alpha: 0.45),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0x24292e),
            heading: ThemeRGB(hex: 0x084fad),
            purple: ThemeRGB(hex: 0x8250df),
            list: ThemeRGB(hex: 0x964a00),
            green: ThemeRGB(hex: 0x1a7f37),
            code: ThemeRGB(hex: 0xcf222e),
            link: ThemeRGB(hex: 0x0969da),
            table: ThemeRGB(hex: 0x00737a)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0xffffff),
            mainBkg: ThemeRGB(hex: 0xffffff),
            textColor: ThemeRGB(hex: 0x0f172a),
            nodeBorder: ThemeRGB(hex: 0xcbd5e1),
            secondaryBkg: ThemeRGB(hex: 0xf8fafc),
            secondaryBorder: ThemeRGB(hex: 0xcbd5e1),
            clusterBkg: ThemeRGB(hex: 0xf8fafc),
            clusterBorder: ThemeRGB(hex: 0xcbd5e1),
            noteBkg: ThemeRGB(hex: 0xf1f5f9),
            noteBorder: ThemeRGB(hex: 0xcbd5e1),
            noteText: ThemeRGB(hex: 0x334155),
            lineColor: ThemeRGB(hex: 0x64748b),
            actorLineColor: ThemeRGB(hex: 0xcbd5e1),
            edgeLabelBackground: ThemeRGB(hex: 0xffffff)
        )
    )

    static let xuan = AppTheme(
        id: .xuan,
        name: "宣纸",
        subtitle: "温润米白纸面 · 东方书卷",
        isDark: false,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0xf9f6ef),
        sidebarBackground: ThemeRGB(hex: 0xf2ede1),
        statusBarBackground: ThemeRGB(hex: 0xefe9db),
        border: ThemeRGB(hex: 0xddd4c0),
        subtle: ThemeRGB(hex: 0xf1ebde),
        hover: ThemeRGB(hex: 0xe8e0cf),
        text: ThemeRGB(hex: 0x2d2822),
        mutedText: ThemeRGB(hex: 0x756b5d),
        accent: ThemeRGB(hex: 0x9e3b24),
        outlineTitle: ThemeRGB(hex: 0x5c3d2e),
        editorBackground: ThemeRGB(hex: 0xf9f6ef),
        editorSelection: ThemeRGB(hex: 0xe6d3b3, alpha: 0.55),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0x2d2822),
            heading: ThemeRGB(hex: 0x8c2f1b),
            purple: ThemeRGB(hex: 0x6f4289),
            list: ThemeRGB(hex: 0x9c5c19),
            green: ThemeRGB(hex: 0x3a6b4c),
            code: ThemeRGB(hex: 0xa63a2b),
            link: ThemeRGB(hex: 0x8b4513),
            table: ThemeRGB(hex: 0x2f6b64)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0xf9f6ef),
            mainBkg: ThemeRGB(hex: 0xfffdf9),
            textColor: ThemeRGB(hex: 0x2d2822),
            nodeBorder: ThemeRGB(hex: 0xd4c6ae),
            secondaryBkg: ThemeRGB(hex: 0xf4efe4),
            secondaryBorder: ThemeRGB(hex: 0xd4c6ae),
            clusterBkg: ThemeRGB(hex: 0xf3ede0),
            clusterBorder: ThemeRGB(hex: 0xd8ccb8),
            noteBkg: ThemeRGB(hex: 0xefe8d8),
            noteBorder: ThemeRGB(hex: 0xcbbba0),
            noteText: ThemeRGB(hex: 0x4a4035),
            lineColor: ThemeRGB(hex: 0x847462),
            actorLineColor: ThemeRGB(hex: 0xcfc2ad),
            edgeLabelBackground: ThemeRGB(hex: 0xf9f6ef)
        )
    )

    static let bamboo = AppTheme(
        id: .bamboo,
        name: "竹青",
        subtitle: "清雅青绿护眼 · 久读不累",
        isDark: false,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0xf3f7f4),
        sidebarBackground: ThemeRGB(hex: 0xe9f0eb),
        statusBarBackground: ThemeRGB(hex: 0xe6eee8),
        border: ThemeRGB(hex: 0xcddcd2),
        subtle: ThemeRGB(hex: 0xeaf1ec),
        hover: ThemeRGB(hex: 0xdde8e0),
        text: ThemeRGB(hex: 0x1f2d26),
        mutedText: ThemeRGB(hex: 0x5b7065),
        accent: ThemeRGB(hex: 0x267355),
        outlineTitle: ThemeRGB(hex: 0x245542),
        editorBackground: ThemeRGB(hex: 0xf3f7f4),
        editorSelection: ThemeRGB(hex: 0xc5e3d2, alpha: 0.55),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0x1f2d26),
            heading: ThemeRGB(hex: 0x1d5e45),
            purple: ThemeRGB(hex: 0x6b4c8c),
            list: ThemeRGB(hex: 0x945a16),
            green: ThemeRGB(hex: 0x267355),
            code: ThemeRGB(hex: 0xb03a48),
            link: ThemeRGB(hex: 0x1f6d63),
            table: ThemeRGB(hex: 0x1f6e73)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0xf3f7f4),
            mainBkg: ThemeRGB(hex: 0xfbfdfb),
            textColor: ThemeRGB(hex: 0x1f2d26),
            nodeBorder: ThemeRGB(hex: 0xb5cec0),
            secondaryBkg: ThemeRGB(hex: 0xedf4ef),
            secondaryBorder: ThemeRGB(hex: 0xb5cec0),
            clusterBkg: ThemeRGB(hex: 0xeaf2ec),
            clusterBorder: ThemeRGB(hex: 0xc1d6ca),
            noteBkg: ThemeRGB(hex: 0xe5efe8),
            noteBorder: ThemeRGB(hex: 0xaec8b9),
            noteText: ThemeRGB(hex: 0x2e463b),
            lineColor: ThemeRGB(hex: 0x5c7a6b),
            actorLineColor: ThemeRGB(hex: 0xbdd2c6),
            edgeLabelBackground: ThemeRGB(hex: 0xf3f7f4)
        )
    )

    static let mist = AppTheme(
        id: .mist,
        name: "薄雾",
        subtitle: "现代冷灰文档 · 清晰克制",
        isDark: false,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0xf6f8fb),
        sidebarBackground: ThemeRGB(hex: 0xedf1f7),
        statusBarBackground: ThemeRGB(hex: 0xeaeff6),
        border: ThemeRGB(hex: 0xd4dce6),
        subtle: ThemeRGB(hex: 0xedf1f7),
        hover: ThemeRGB(hex: 0xe2e8f0),
        text: ThemeRGB(hex: 0x222934),
        mutedText: ThemeRGB(hex: 0x606e80),
        accent: ThemeRGB(hex: 0x2d63c8),
        outlineTitle: ThemeRGB(hex: 0x2c4b7d),
        editorBackground: ThemeRGB(hex: 0xf6f8fb),
        editorSelection: ThemeRGB(hex: 0xc8dcf8, alpha: 0.55),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0x222934),
            heading: ThemeRGB(hex: 0x2452a8),
            purple: ThemeRGB(hex: 0x6d48b8),
            list: ThemeRGB(hex: 0x9e5711),
            green: ThemeRGB(hex: 0x1d7548),
            code: ThemeRGB(hex: 0xbd2c4c),
            link: ThemeRGB(hex: 0x2d63c8),
            table: ThemeRGB(hex: 0x126b7a)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0xf6f8fb),
            mainBkg: ThemeRGB(hex: 0xffffff),
            textColor: ThemeRGB(hex: 0x1e293b),
            nodeBorder: ThemeRGB(hex: 0xcbd5e1),
            secondaryBkg: ThemeRGB(hex: 0xf1f5f9),
            secondaryBorder: ThemeRGB(hex: 0xcbd5e1),
            clusterBkg: ThemeRGB(hex: 0xeff3f8),
            clusterBorder: ThemeRGB(hex: 0xcfd9e6),
            noteBkg: ThemeRGB(hex: 0xeaf0f7),
            noteBorder: ThemeRGB(hex: 0xbfd0e4),
            noteText: ThemeRGB(hex: 0x334155),
            lineColor: ThemeRGB(hex: 0x64748b),
            actorLineColor: ThemeRGB(hex: 0xcbd5e1),
            edgeLabelBackground: ThemeRGB(hex: 0xf6f8fb)
        )
    )

    static let editorial = AppTheme(
        id: .editorial,
        name: "书稿",
        subtitle: "象牙出版排版 · 衬线阅读",
        isDark: false,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0xfcfaf5),
        sidebarBackground: ThemeRGB(hex: 0xf4f1ea),
        statusBarBackground: ThemeRGB(hex: 0xf1ede4),
        border: ThemeRGB(hex: 0xded8cb),
        subtle: ThemeRGB(hex: 0xf4f0e8),
        hover: ThemeRGB(hex: 0xe9e4d8),
        text: ThemeRGB(hex: 0x1d1c1a),
        mutedText: ThemeRGB(hex: 0x6e6a61),
        accent: ThemeRGB(hex: 0x264b73),
        outlineTitle: ThemeRGB(hex: 0x2c3e55),
        editorBackground: ThemeRGB(hex: 0xfcfaf5),
        editorSelection: ThemeRGB(hex: 0xd5e1ee, alpha: 0.55),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0x1d1c1a),
            heading: ThemeRGB(hex: 0x1f3f63),
            purple: ThemeRGB(hex: 0x6b4585),
            list: ThemeRGB(hex: 0x8c4d14),
            green: ThemeRGB(hex: 0x266b46),
            code: ThemeRGB(hex: 0x9e2a2b),
            link: ThemeRGB(hex: 0x264b73),
            table: ThemeRGB(hex: 0x24636b)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0xfcfaf5),
            mainBkg: ThemeRGB(hex: 0xffffff),
            textColor: ThemeRGB(hex: 0x1d1c1a),
            nodeBorder: ThemeRGB(hex: 0xd6cfc2),
            secondaryBkg: ThemeRGB(hex: 0xf6f2ea),
            secondaryBorder: ThemeRGB(hex: 0xd6cfc2),
            clusterBkg: ThemeRGB(hex: 0xf5f1e8),
            clusterBorder: ThemeRGB(hex: 0xdcd5c8),
            noteBkg: ThemeRGB(hex: 0xf1ece2),
            noteBorder: ThemeRGB(hex: 0xccc4b5),
            noteText: ThemeRGB(hex: 0x3c3832),
            lineColor: ThemeRGB(hex: 0x736d62),
            actorLineColor: ThemeRGB(hex: 0xd1cabd),
            edgeLabelBackground: ThemeRGB(hex: 0xfcfaf5)
        )
    )

    static let githubDark = AppTheme(
        id: .githubDark,
        name: "GitHub 深色",
        subtitle: "GitHub 官方兼容基线",
        isDark: true,
        isGitHubCompatible: true,
        canvas: ThemeRGB(hex: 0x0d1117),
        sidebarBackground: ThemeRGB(hex: 0x161b22),
        statusBarBackground: ThemeRGB(hex: 0x161b22),
        border: ThemeRGB(hex: 0x30363d),
        subtle: ThemeRGB(hex: 0x161b22),
        hover: ThemeRGB(hex: 0x21262d),
        text: ThemeRGB(hex: 0xf0f6fc),
        mutedText: ThemeRGB(hex: 0x8c959f),
        accent: ThemeRGB(hex: 0x58a6ff),
        outlineTitle: ThemeRGB(hex: 0xa6c7f5),
        editorBackground: ThemeRGB(hex: 0x0d1117),
        editorSelection: ThemeRGB(hex: 0x264f78, alpha: 0.65),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0xc9d1d9),
            heading: ThemeRGB(hex: 0x78bfff),
            purple: ThemeRGB(hex: 0xd2a8ff),
            list: ThemeRGB(hex: 0xffa657),
            green: ThemeRGB(hex: 0x7ee787),
            code: ThemeRGB(hex: 0xff7b72),
            link: ThemeRGB(hex: 0x78bfff),
            table: ThemeRGB(hex: 0x59d1d9)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0x0d1117),
            mainBkg: ThemeRGB(hex: 0x161b22),
            textColor: ThemeRGB(hex: 0xe6edf3),
            nodeBorder: ThemeRGB(hex: 0x3d444d),
            secondaryBkg: ThemeRGB(hex: 0x1c2128),
            secondaryBorder: ThemeRGB(hex: 0x3d444d),
            clusterBkg: ThemeRGB(hex: 0x12171e),
            clusterBorder: ThemeRGB(hex: 0x30363d),
            noteBkg: ThemeRGB(hex: 0x1c232d),
            noteBorder: ThemeRGB(hex: 0x3d444d),
            noteText: ThemeRGB(hex: 0xc9d1d9),
            lineColor: ThemeRGB(hex: 0x8b949e),
            actorLineColor: ThemeRGB(hex: 0x3d444d),
            edgeLabelBackground: ThemeRGB(hex: 0x0d1117)
        )
    )

    static let mo = AppTheme(
        id: .mo,
        name: "墨夜",
        subtitle: "温润徽墨暗底 · 夜间沉浸",
        isDark: true,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0x1a1917),
        sidebarBackground: ThemeRGB(hex: 0x151412),
        statusBarBackground: ThemeRGB(hex: 0x151412),
        border: ThemeRGB(hex: 0x36322c),
        subtle: ThemeRGB(hex: 0x23211e),
        hover: ThemeRGB(hex: 0x2c2925),
        text: ThemeRGB(hex: 0xe3ddd3),
        mutedText: ThemeRGB(hex: 0x9c9487),
        accent: ThemeRGB(hex: 0xd4845a),
        outlineTitle: ThemeRGB(hex: 0xdfb08e),
        editorBackground: ThemeRGB(hex: 0x1a1917),
        editorSelection: ThemeRGB(hex: 0x543c2c, alpha: 0.72),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0xded8ce),
            heading: ThemeRGB(hex: 0xe69c73),
            purple: ThemeRGB(hex: 0xcaa4e8),
            list: ThemeRGB(hex: 0xe3b36b),
            green: ThemeRGB(hex: 0x8fc497),
            code: ThemeRGB(hex: 0xe88276),
            link: ThemeRGB(hex: 0xd99668),
            table: ThemeRGB(hex: 0x7ac2ba)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0x1a1917),
            mainBkg: ThemeRGB(hex: 0x24211d),
            textColor: ThemeRGB(hex: 0xe6dfd4),
            nodeBorder: ThemeRGB(hex: 0x4b433a),
            secondaryBkg: ThemeRGB(hex: 0x2b2722),
            secondaryBorder: ThemeRGB(hex: 0x4b433a),
            clusterBkg: ThemeRGB(hex: 0x1f1d1a),
            clusterBorder: ThemeRGB(hex: 0x3c362f),
            noteBkg: ThemeRGB(hex: 0x2a2621),
            noteBorder: ThemeRGB(hex: 0x52483e),
            noteText: ThemeRGB(hex: 0xd2c8ba),
            lineColor: ThemeRGB(hex: 0x9e9384),
            actorLineColor: ThemeRGB(hex: 0x494239),
            edgeLabelBackground: ThemeRGB(hex: 0x1a1917)
        )
    )

    static let songyan = AppTheme(
        id: .songyan,
        name: "松烟",
        subtitle: "深青黛护眼暗色 · 沉静柔和",
        isDark: true,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0x131a1d),
        sidebarBackground: ThemeRGB(hex: 0x0f1518),
        statusBarBackground: ThemeRGB(hex: 0x0f1518),
        border: ThemeRGB(hex: 0x2d3d44),
        subtle: ThemeRGB(hex: 0x1b2428),
        hover: ThemeRGB(hex: 0x233036),
        text: ThemeRGB(hex: 0xd8e4e2),
        mutedText: ThemeRGB(hex: 0x859c9c),
        accent: ThemeRGB(hex: 0x5cb899),
        outlineTitle: ThemeRGB(hex: 0x94d1bc),
        editorBackground: ThemeRGB(hex: 0x131a1d),
        editorSelection: ThemeRGB(hex: 0x244a45, alpha: 0.72),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0xd2e0de),
            heading: ThemeRGB(hex: 0x73d1b2),
            purple: ThemeRGB(hex: 0xbda6e8),
            list: ThemeRGB(hex: 0xe5b56e),
            green: ThemeRGB(hex: 0x7bd49a),
            code: ThemeRGB(hex: 0xf08a84),
            link: ThemeRGB(hex: 0x66c7c2),
            table: ThemeRGB(hex: 0x67c9d4)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0x131a1d),
            mainBkg: ThemeRGB(hex: 0x1b2529),
            textColor: ThemeRGB(hex: 0xddeae8),
            nodeBorder: ThemeRGB(hex: 0x395058),
            secondaryBkg: ThemeRGB(hex: 0x202d32),
            secondaryBorder: ThemeRGB(hex: 0x395058),
            clusterBkg: ThemeRGB(hex: 0x162024),
            clusterBorder: ThemeRGB(hex: 0x2e4047),
            noteBkg: ThemeRGB(hex: 0x1e2b30),
            noteBorder: ThemeRGB(hex: 0x3d5760),
            noteText: ThemeRGB(hex: 0xc2d6d3),
            lineColor: ThemeRGB(hex: 0x81a19e),
            actorLineColor: ThemeRGB(hex: 0x364b52),
            edgeLabelBackground: ThemeRGB(hex: 0x131a1d)
        )
    )

    static let nord = AppTheme(
        id: .nord,
        name: "极夜",
        subtitle: "北欧霜蓝暗色 · 经典极客",
        isDark: true,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0x2e3440),
        sidebarBackground: ThemeRGB(hex: 0x272c36),
        statusBarBackground: ThemeRGB(hex: 0x272c36),
        border: ThemeRGB(hex: 0x434c5e),
        subtle: ThemeRGB(hex: 0x353c4a),
        hover: ThemeRGB(hex: 0x3b4252),
        text: ThemeRGB(hex: 0xeceff4),
        mutedText: ThemeRGB(hex: 0x9aa5b8),
        accent: ThemeRGB(hex: 0x88c0d0),
        outlineTitle: ThemeRGB(hex: 0xa3d1de),
        editorBackground: ThemeRGB(hex: 0x2e3440),
        editorSelection: ThemeRGB(hex: 0x4c566a, alpha: 0.85),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0xe5e9f0),
            heading: ThemeRGB(hex: 0x88c0d0),
            purple: ThemeRGB(hex: 0xb48ead),
            list: ThemeRGB(hex: 0xebcb8b),
            green: ThemeRGB(hex: 0xa3be8c),
            code: ThemeRGB(hex: 0xd08770),
            link: ThemeRGB(hex: 0x81a1c1),
            table: ThemeRGB(hex: 0x8fbcbb)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0x2e3440),
            mainBkg: ThemeRGB(hex: 0x3b4252),
            textColor: ThemeRGB(hex: 0xeceff4),
            nodeBorder: ThemeRGB(hex: 0x56627a),
            secondaryBkg: ThemeRGB(hex: 0x434c5e),
            secondaryBorder: ThemeRGB(hex: 0x56627a),
            clusterBkg: ThemeRGB(hex: 0x343b48),
            clusterBorder: ThemeRGB(hex: 0x4c566a),
            noteBkg: ThemeRGB(hex: 0x3e4657),
            noteBorder: ThemeRGB(hex: 0x5e6c87),
            noteText: ThemeRGB(hex: 0xd8dee9),
            lineColor: ThemeRGB(hex: 0x94a6be),
            actorLineColor: ThemeRGB(hex: 0x546078),
            edgeLabelBackground: ThemeRGB(hex: 0x2e3440)
        )
    )

    static let dimmed = AppTheme(
        id: .dimmed,
        name: "暮炭",
        subtitle: "低对比暖炭暗色 · 长时间分栏",
        isDark: true,
        isGitHubCompatible: false,
        canvas: ThemeRGB(hex: 0x22272e),
        sidebarBackground: ThemeRGB(hex: 0x1c2128),
        statusBarBackground: ThemeRGB(hex: 0x1c2128),
        border: ThemeRGB(hex: 0x444c56),
        subtle: ThemeRGB(hex: 0x2d333b),
        hover: ThemeRGB(hex: 0x373e47),
        text: ThemeRGB(hex: 0xcdd9e5),
        mutedText: ThemeRGB(hex: 0x8b949e),
        accent: ThemeRGB(hex: 0x6cb6ff),
        outlineTitle: ThemeRGB(hex: 0x9cc9f7),
        editorBackground: ThemeRGB(hex: 0x22272e),
        editorSelection: ThemeRGB(hex: 0x315173, alpha: 0.72),
        syntax: EditorSyntaxPalette(
            base: ThemeRGB(hex: 0xcdd9e5),
            heading: ThemeRGB(hex: 0x6cb6ff),
            purple: ThemeRGB(hex: 0xdcbdfb),
            list: ThemeRGB(hex: 0xf69d50),
            green: ThemeRGB(hex: 0x8ddb8c),
            code: ThemeRGB(hex: 0xf47067),
            link: ThemeRGB(hex: 0x6cb6ff),
            table: ThemeRGB(hex: 0x66d1d9)
        ),
        mermaid: MermaidThemePalette(
            mermaidBaseTheme: "base",
            background: ThemeRGB(hex: 0x22272e),
            mainBkg: ThemeRGB(hex: 0x2b313a),
            textColor: ThemeRGB(hex: 0xcdd9e5),
            nodeBorder: ThemeRGB(hex: 0x4b5563),
            secondaryBkg: ThemeRGB(hex: 0x323944),
            secondaryBorder: ThemeRGB(hex: 0x4b5563),
            clusterBkg: ThemeRGB(hex: 0x272d35),
            clusterBorder: ThemeRGB(hex: 0x404854),
            noteBkg: ThemeRGB(hex: 0x303742),
            noteBorder: ThemeRGB(hex: 0x4d5866),
            noteText: ThemeRGB(hex: 0xbac7d5),
            lineColor: ThemeRGB(hex: 0x8d9aa8),
            actorLineColor: ThemeRGB(hex: 0x48515e),
            edgeLabelBackground: ThemeRGB(hex: 0x22272e)
        )
    )
}
