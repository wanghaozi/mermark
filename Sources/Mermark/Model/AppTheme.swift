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

struct MermaidThemePalette: Equatable, Sendable {
    let mermaidBaseTheme: String
    let mainBkg: ThemeRGB
    let textColor: ThemeRGB
    let nodeBorder: ThemeRGB
    let lineColor: ThemeRGB
    let edgeLabelBackground: ThemeRGB

    var payload: [String: String] {
        [
            "theme": mermaidBaseTheme,
            "mainBkg": mainBkg.hexString,
            "textColor": textColor.hexString,
            "nodeBorder": nodeBorder.hexString,
            "lineColor": lineColor.hexString,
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

    var previewPayload: [String: Any] {
        [
            "id": id.rawValue,
            "isDark": isDark,
            "mermaid": mermaid.payload
        ]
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
            mermaidBaseTheme: "default",
            mainBkg: ThemeRGB(hex: 0xedf5f5),
            textColor: ThemeRGB(hex: 0x15373e),
            nodeBorder: ThemeRGB(hex: 0x719a9f),
            lineColor: ThemeRGB(hex: 0x576e78),
            edgeLabelBackground: ThemeRGB(hex: 0xf6f9fa)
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
            mermaidBaseTheme: "default",
            mainBkg: ThemeRGB(hex: 0xf2eadb),
            textColor: ThemeRGB(hex: 0x2d2822),
            nodeBorder: ThemeRGB(hex: 0xb89f7d),
            lineColor: ThemeRGB(hex: 0x7a6855),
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
            mermaidBaseTheme: "default",
            mainBkg: ThemeRGB(hex: 0xe4f0e8),
            textColor: ThemeRGB(hex: 0x1f2d26),
            nodeBorder: ThemeRGB(hex: 0x6fa188),
            lineColor: ThemeRGB(hex: 0x4f7361),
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
            mermaidBaseTheme: "default",
            mainBkg: ThemeRGB(hex: 0xe9f0fa),
            textColor: ThemeRGB(hex: 0x222934),
            nodeBorder: ThemeRGB(hex: 0x7e9cc4),
            lineColor: ThemeRGB(hex: 0x5b718f),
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
            mermaidBaseTheme: "default",
            mainBkg: ThemeRGB(hex: 0xf3efe6),
            textColor: ThemeRGB(hex: 0x1d1c1a),
            nodeBorder: ThemeRGB(hex: 0x9d9585),
            lineColor: ThemeRGB(hex: 0x6d675c),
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
            mermaidBaseTheme: "dark",
            mainBkg: ThemeRGB(hex: 0x203740),
            textColor: ThemeRGB(hex: 0xedf5f6),
            nodeBorder: ThemeRGB(hex: 0x739ba2),
            lineColor: ThemeRGB(hex: 0xa1b8c2),
            edgeLabelBackground: ThemeRGB(hex: 0x18242c)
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
            mermaidBaseTheme: "dark",
            mainBkg: ThemeRGB(hex: 0x29241f),
            textColor: ThemeRGB(hex: 0xe6dfd4),
            nodeBorder: ThemeRGB(hex: 0x9e866c),
            lineColor: ThemeRGB(hex: 0xb0a08d),
            edgeLabelBackground: ThemeRGB(hex: 0x1f1d1a)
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
            mermaidBaseTheme: "dark",
            mainBkg: ThemeRGB(hex: 0x1d2d30),
            textColor: ThemeRGB(hex: 0xddeae8),
            nodeBorder: ThemeRGB(hex: 0x5c8c85),
            lineColor: ThemeRGB(hex: 0x89aca8),
            edgeLabelBackground: ThemeRGB(hex: 0x162024)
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
            mermaidBaseTheme: "dark",
            mainBkg: ThemeRGB(hex: 0x3b4252),
            textColor: ThemeRGB(hex: 0xeceff4),
            nodeBorder: ThemeRGB(hex: 0x81a1c1),
            lineColor: ThemeRGB(hex: 0x9ab0c7),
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
            mermaidBaseTheme: "dark",
            mainBkg: ThemeRGB(hex: 0x2c3540),
            textColor: ThemeRGB(hex: 0xcdd9e5),
            nodeBorder: ThemeRGB(hex: 0x6d839b),
            lineColor: ThemeRGB(hex: 0x94a5b8),
            edgeLabelBackground: ThemeRGB(hex: 0x22272e)
        )
    )
}
