import SwiftUI

struct ThemePickerPopover: View {
    @EnvironmentObject private var themeManager: ThemeManager

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("皮肤与外观")
                    .font(.headline)
                Spacer()
                Text("悬停实时预览")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Picker("外观模式", selection: $themeManager.themeMode) {
                ForEach(ThemeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            themeSection(
                title: "浅色皮肤",
                themes: AppTheme.lightThemes,
                pairedThemeID: themeManager.lightThemeID
            )

            themeSection(
                title: "深色皮肤",
                themes: AppTheme.darkThemes,
                pairedThemeID: themeManager.darkThemeID
            )

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Mermaid 图表风格")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(themeManager.mermaidStyle.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Picker("Mermaid 图表风格", selection: $themeManager.mermaidStyle) {
                    ForEach(MermaidDiagramStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
            }
        }
        .padding(14)
        .frame(width: 316)
        .onDisappear {
            themeManager.cancelPreview()
        }
    }

    private func themeSection(title: String, themes: [AppTheme], pairedThemeID: AppThemeID) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(themes) { theme in
                    ThemeSwatchCard(
                        theme: theme,
                        isPaired: theme.id == pairedThemeID,
                        isActive: theme.id == themeManager.activeThemeID,
                        onHoverChanged: { hovering in
                            if hovering {
                                themeManager.beginPreview(theme.id)
                            } else {
                                themeManager.endPreview(theme.id)
                            }
                        },
                        onSelect: {
                            themeManager.selectTheme(theme.id)
                        }
                    )
                }
            }
        }
    }
}

private struct ThemeSwatchCard: View {
    let theme: AppTheme
    let isPaired: Bool
    let isActive: Bool
    let onHoverChanged: (Bool) -> Void
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                miniPreviewBadge

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(theme.name)
                            .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                            .lineLimit(1)

                        if theme.isGitHubCompatible {
                            Text("GH")
                                .font(.system(size: 8.5, weight: .semibold))
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 1)
                                .background(theme.accent.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundStyle(theme.accent.color)
                        }
                    }

                    Text(theme.subtitle.components(separatedBy: " · ").first ?? theme.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if isPaired {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.accent.color)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isActive ? theme.accent.color : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                        lineWidth: isActive ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(theme.subtitle)
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var miniPreviewBadge: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(theme.sidebarBackground.color)
                .frame(width: 8)
            VStack(alignment: .leading, spacing: 3) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(theme.accent.color)
                    .frame(width: 11, height: 2.5)
                RoundedRectangle(cornerRadius: 1)
                    .fill(theme.text.color.opacity(0.75))
                    .frame(width: 14, height: 2)
                RoundedRectangle(cornerRadius: 1)
                    .fill(theme.mutedText.color.opacity(0.65))
                    .frame(width: 10, height: 2)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(theme.canvas.color)
        }
        .frame(width: 28, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(theme.border.color, lineWidth: 0.75)
        )
    }
}
