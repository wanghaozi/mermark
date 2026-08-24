import AppKit
import Combine
import Foundation

struct RecentDocument: Codable, Equatable, Identifiable {
    let path: String
    let lastOpened: Date

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var fileName: String { url.lastPathComponent }
    var directoryPath: String { url.deletingLastPathComponent().path }
    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

@MainActor
final class RecentDocumentsStore: ObservableObject {
    static let shared = RecentDocumentsStore()

    private enum Keys {
        static let documents = "recentDocuments"
        static let didSeedFromSystemRecents = "recentDocuments.didSeedFromSystemRecents"
    }

    private let defaults: UserDefaults
    private let maxDocuments = 8

    @Published private(set) var documents: [RecentDocument] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    func refresh() {
        load()

        // Seed the list once from AppKit so existing users do not start with
        // an unexpectedly empty screen. Afterwards this store owns the list,
        // which makes “清除列表” deterministic.
        guard documents.isEmpty,
              !defaults.bool(forKey: Keys.didSeedFromSystemRecents)
        else {
            return
        }

        documents = NSDocumentController.shared.recentDocumentURLs
            .filter(isMarkdownURL)
            .prefix(maxDocuments)
            .map { RecentDocument(path: $0.path, lastOpened: Date()) }
        defaults.set(true, forKey: Keys.didSeedFromSystemRecents)
        save()
    }

    func record(url: URL) {
        guard url.isFileURL, isMarkdownURL(url) else { return }

        documents.removeAll { $0.path == url.path }
        documents.insert(
            RecentDocument(path: url.path, lastOpened: Date()),
            at: 0
        )
        documents = Array(documents.prefix(maxDocuments))
        defaults.set(true, forKey: Keys.didSeedFromSystemRecents)
        save()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    func remove(_ document: RecentDocument) {
        documents.removeAll { $0.id == document.id }
        save()
    }

    func clear() {
        documents.removeAll()
        defaults.set(true, forKey: Keys.didSeedFromSystemRecents)
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: Keys.documents),
              let decoded = try? JSONDecoder().decode([RecentDocument].self, from: data)
        else {
            documents = []
            return
        }

        documents = decoded
            .sorted { $0.lastOpened > $1.lastOpened }
            .prefix(maxDocuments)
            .map { $0 }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(documents) else { return }
        defaults.set(data, forKey: Keys.documents)
    }

    private func isMarkdownURL(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased())
    }
}
