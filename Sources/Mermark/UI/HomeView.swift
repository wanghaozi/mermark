import AppKit
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var recentDocuments: RecentDocumentsStore

    @State private var selectedFolderURL: URL?
    @State private var folderFiles: [URL] = []
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    actionCards

                    if let selectedFolderURL {
                        folderSection(for: selectedFolderURL)
                    }

                    recentSection
                }
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 48)
                .padding(.vertical, 42)
            }
            .scrollIndicators(.automatic)
        }
        .background(background)
        .navigationTitle("Mermark")
        .alert("无法打开文件", isPresented: errorIsPresented) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "请检查文件是否仍然存在。")
        }
        .onAppear {
            recentDocuments.refresh()
        }
    }

    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.10),
                    Color.clear,
                    Color.purple.opacity(0.04)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentColor, .blue.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image(systemName: "doc.richtext.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 62, height: 62)
            .shadow(color: .accentColor.opacity(0.22), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 5) {
                Text("Mermark")
                    .font(.system(size: 32, weight: .bold, design: .rounded))

                Text("写 Markdown，也看到接近 GitHub 的结果")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    private var actionCards: some View {
        HStack(spacing: 14) {
            Button(action: chooseFolder) {
                ActionCardLabel(
                    icon: "folder.fill",
                    title: "打开文件夹",
                    subtitle: "浏览一个项目中的 Markdown 文件",
                    showsArrow: true,
                    isProminent: true
                )
            }
            .buttonStyle(HomeActionButtonStyle(isProminent: true))

            Button(action: chooseFile) {
                ActionCardLabel(
                    icon: "doc.text",
                    title: "打开文件",
                    subtitle: "直接打开一个 Markdown 文档",
                    showsArrow: false,
                    isProminent: false
                )
            }
            .buttonStyle(HomeActionButtonStyle(isProminent: false))
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("最近打开")
                        .font(.title2.weight(.semibold))
                    Text("继续编辑你最近使用的文档")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !recentDocuments.documents.isEmpty {
                    Button("清除列表") {
                        recentDocuments.clear()
                    }
                    .buttonStyle(.link)
                    .font(.subheadline)
                }
            }

            if recentDocuments.documents.isEmpty {
                emptyRecentCard
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentDocuments.documents.enumerated()), id: \.element.id) { index, document in
                        recentRow(document)

                        if index < recentDocuments.documents.count - 1 {
                            Divider()
                                .padding(.leading, 62)
                        }
                    }
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08))
                }
            }
        }
    }

    private var emptyRecentCard: some View {
        VStack(spacing: 11) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.tertiary)

            Text("还没有最近打开的文件")
                .font(.headline)

            Text("选择一个文件夹，或打开一个 Markdown 文件开始工作。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        }
    }

    private func recentRow(_ document: RecentDocument) -> some View {
        Button {
            open(document.url)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: document.isAvailable ? "doc.text.fill" : "doc.text")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(document.isAvailable ? Color.accentColor : .secondary)
                    .frame(width: 34, height: 34)
                    .background(
                        (document.isAvailable ? Color.accentColor : Color.secondary)
                            .opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(document.fileName)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(document.directoryPath)
                            .lineLimit(1)

                        Text("·")

                        Text(relativeDate(for: document.lastOpened))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if !document.isAvailable {
                        Text("文件已移除或不可访问")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }

                Spacer(minLength: 10)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("从最近打开中移除") {
                recentDocuments.remove(document)
            }
        }
    }

    private func folderSection(for url: URL) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.orange)
                    .frame(width: 36, height: 36)
                    .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(url.lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)
                    Text(url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("更换") {
                    chooseFolder()
                }
                .buttonStyle(.link)
            }

            Divider()

            if folderFiles.isEmpty {
                Label("这个文件夹中没有找到 Markdown 文件", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                Text("文件夹中的文档")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVStack(spacing: 0) {
                    ForEach(folderFiles, id: \.path) { fileURL in
                        Button {
                            open(fileURL)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(Color.accentColor)
                                Text(relativePath(of: fileURL, from: url))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if folderFiles.count >= 40 {
                    Text("仅显示前 40 个 Markdown 文件")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
            }
        }
        .padding(17)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.18))
        }
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "打开文件夹"
        panel.prompt = "选择文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let files = Self.markdownFiles(in: url)
            Task { @MainActor in
                selectedFolderURL = url
                folderFiles = files
            }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "打开 Markdown 文件"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = MarkdownDocument.readableContentTypes

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                open(url)
            }
        }
    }

    private func open(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            errorMessage = "找不到文件：\n\(url.path)"
            recentDocuments.refresh()
            return
        }

        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            guard let error else { return }
            Task { @MainActor in
                errorMessage = error.localizedDescription
            }
        }
    }

    private func relativeDate(for date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func relativePath(of fileURL: URL, from folderURL: URL) -> String {
        let folderPath = folderURL.standardizedFileURL.path
        let filePath = fileURL.standardizedFileURL.path
        let prefix = folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
        return filePath.hasPrefix(prefix) ? String(filePath.dropFirst(prefix.count)) : fileURL.lastPathComponent
    }

    private static func markdownFiles(in folderURL: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var result: [URL] = []
        for case let url as URL in enumerator {
            guard ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased()) else {
                continue
            }
            result.append(url)
            if result.count == 40 { break }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}

private struct ActionCardLabel: View {
    let icon: String
    let title: String
    let subtitle: String
    let showsArrow: Bool
    let isProminent: Bool

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isProminent ? Color.white : Color.accentColor)
                .frame(width: 37, height: 37)
                .background(
                    (isProminent ? Color.white : Color.accentColor).opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(isProminent ? Color.white : Color.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(isProminent ? Color.white.opacity(0.76) : Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if showsArrow {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(
                        isProminent ? Color.white.opacity(0.8) : Color.secondary.opacity(0.55)
                    )
            }
        }
    }
}

private struct HomeActionButtonStyle: ButtonStyle {
    let isProminent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 17)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .background {
                if isProminent {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.regularMaterial)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isProminent ? Color.white.opacity(0.12) : Color.primary.opacity(0.08)
                    )
            }
            .shadow(
                color: isProminent ? Color.accentColor.opacity(0.20) : Color.black.opacity(0.04),
                radius: isProminent ? 12 : 6,
                y: isProminent ? 6 : 2
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
