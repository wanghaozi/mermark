import AppKit
import SwiftUI

@MainActor
final class UpdateWindowController: NSObject, NSWindowDelegate {
    static let shared = UpdateWindowController()

    private var updateWindow: NSWindow?

    private override init() {
        super.init()
    }

    func show(update: AppUpdateInfo) {
        let rootView = UpdatePromptView(update: update) { [weak self] in
            self?.close()
        }
        .environmentObject(UpdateManager.shared)
        .environmentObject(ThemeManager.shared)

        if let window = updateWindow {
            window.contentViewController = NSHostingController(rootView: rootView)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "发现新版本"
        window.styleMask = [.titled, .closable, .resizable]
        window.setContentSize(NSSize(width: 540, height: 480))
        window.minSize = NSSize(width: 460, height: 380)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.tabbingMode = .disallowed
        window.center()

        updateWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let window = updateWindow else { return }
        updateWindow = nil
        window.delegate = nil
        window.orderOut(nil)
        window.contentViewController = nil
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === updateWindow else { return }
        updateWindow = nil
        window.delegate = nil
        window.contentViewController = nil
    }
}

struct UpdatePromptView: View {
    let update: AppUpdateInfo
    let onClose: () -> Void

    @EnvironmentObject private var updateManager: UpdateManager
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 52, height: 52)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Mermark \(update.latestVersion) 已发布")
                        .font(.title3.weight(.semibold))

                    HStack(spacing: 8) {
                        Text("当前版本 \(update.currentVersion) (\(updateManager.currentBuildArchitecture.shortLabel))")
                        if let date = update.publishedDateText {
                            Text("·")
                            Text("发布于 \(date)")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("更新内容")
                    .font(.headline)

                ScrollView {
                    ReleaseNotesView(markdown: update.releaseNotes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Text("提示：当前发布包使用 ad-hoc 签名，首次打开若提示无法验证开发者，请参考发布页或 README 的放行命令。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("跳过此版本") {
                    updateManager.skipVersion(update.latestVersion)
                    onClose()
                }

                Spacer()

                Button("稍后提醒") {
                    onClose()
                }

                Button("发布页") {
                    updateManager.openReleasePage(for: update)
                }

                Button("下载更新") {
                    updateManager.openDownload(for: update)
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .help(update.downloadAssetName ?? update.downloadURL.absoluteString)
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 380)
        .preferredColorScheme(themeManager.preferredColorScheme)
    }
}

private struct ReleaseNotesView: View {
    let markdown: String

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case bullet(id: Int, text: String)
        case paragraph(id: Int, text: String)
        case spacer(id: Int)

        var id: Int {
            switch self {
            case let .heading(id, _, _),
                 let .bullet(id, _),
                 let .paragraph(id, _),
                 let .spacer(id):
                return id
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parseBlocks(markdown)) { block in
                switch block {
                case let .heading(_, level, text):
                    inlineText(text)
                        .font(headingFont(for: level))
                        .padding(.top, level <= 2 ? 6 : 3)
                case let .bullet(_, text):
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        inlineText(text)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, 4)
                case let .paragraph(_, text):
                    inlineText(text)
                        .font(.body)
                        .textSelection(.enabled)
                case .spacer:
                    Color.clear.frame(height: 4)
                }
            }
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .title3.weight(.semibold)
        case 2: return .headline
        default: return .subheadline.weight(.semibold)
        }
    }

    private func inlineText(_ text: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(text)
    }

    private func parseBlocks(_ source: String) -> [Block] {
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var blocks: [Block] = []
        var nextID = 0

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if let last = blocks.last, case .spacer = last {
                    continue
                }
                if !blocks.isEmpty {
                    blocks.append(.spacer(id: nextID))
                    nextID += 1
                }
                continue
            }

            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(id: nextID, level: heading.level, text: heading.text))
                nextID += 1
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                blocks.append(.bullet(id: nextID, text: String(trimmed.dropFirst(2))))
                nextID += 1
            } else {
                blocks.append(.paragraph(id: nextID, text: trimmed))
                nextID += 1
            }
        }

        if let last = blocks.last, case .spacer = last {
            blocks.removeLast()
        }

        return blocks
    }

    private func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var level = 0
        for char in line {
            if char == "#" {
                level += 1
            } else {
                break
            }
        }
        guard (1...6).contains(level) else { return nil }
        let rest = line.dropFirst(level)
        guard rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (level, text)
    }
}
