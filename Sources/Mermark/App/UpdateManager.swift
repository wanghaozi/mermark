import AppKit
import Combine
import Foundation

@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    static let repositoryOwner = "wanghaozi"
    static let repositoryName = "mermark"
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/wanghaozi/mermark/releases/latest")!
    static let repositoryURL = URL(string: "https://github.com/wanghaozi/mermark")!
    static let releasesPageURL = URL(string: "https://github.com/wanghaozi/mermark/releases")!
    static let issuesURL = URL(string: "https://github.com/wanghaozi/mermark/issues")!
    static let readmeURL = URL(string: "https://github.com/wanghaozi/mermark#readme")!
    static let automaticCheckInterval: TimeInterval = 24 * 60 * 60

    enum Status: Equatable, Sendable {
        case idle
        case checking
        case upToDate(latestVersion: String)
        case available(AppUpdateInfo)
        case failed(String)
    }

    typealias DataFetcher = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private enum Keys {
        static let automaticChecksEnabled = "automaticUpdateChecksEnabled"
        static let lastCheckedTimestamp = "lastUpdateCheckTimestamp"
        static let skippedVersion = "skippedUpdateVersion"
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var availableUpdate: AppUpdateInfo?
    @Published var automaticChecksEnabled: Bool {
        didSet {
            defaults.set(automaticChecksEnabled, forKey: Keys.automaticChecksEnabled)
        }
    }
    @Published private(set) var lastCheckedDate: Date? {
        didSet {
            if let lastCheckedDate {
                defaults.set(lastCheckedDate.timeIntervalSince1970, forKey: Keys.lastCheckedTimestamp)
            } else {
                defaults.removeObject(forKey: Keys.lastCheckedTimestamp)
            }
        }
    }

    var onPresentUpdate: (@MainActor (AppUpdateInfo) -> Void)?

    private let defaults: UserDefaults
    private let architecture: AppArchitecture
    private let currentVersionProvider: () -> String
    private let currentBuildProvider: () -> String
    private let buildArchitectureProvider: () -> BuildArchitecture
    private let nowProvider: () -> Date
    private let fetcher: DataFetcher

    var skippedVersion: String? {
        get {
            defaults.string(forKey: Keys.skippedVersion)
        }
        set {
            if let newValue, !newValue.isEmpty {
                defaults.set(newValue, forKey: Keys.skippedVersion)
            } else {
                defaults.removeObject(forKey: Keys.skippedVersion)
            }
        }
    }

    var currentVersionString: String {
        currentVersionProvider()
    }

    var currentBuildString: String {
        currentBuildProvider()
    }

    var currentBuildArchitecture: BuildArchitecture {
        buildArchitectureProvider()
    }

    var versionDisplayString: String {
        BuildArchitecture.formatVersionDisplay(
            version: currentVersionString,
            build: currentBuildString,
            architecture: currentBuildArchitecture
        )
    }

    var aboutVersionField: String {
        BuildArchitecture.aboutVersionLine(
            build: currentBuildString,
            architecture: currentBuildArchitecture
        )
    }

    init(
        defaults: UserDefaults = .standard,
        architecture: AppArchitecture = .current,
        currentVersionProvider: @escaping () -> String = {
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.3.4"
        },
        currentBuildProvider: @escaping () -> String = {
            Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        },
        buildArchitectureProvider: @escaping () -> BuildArchitecture = {
            BuildArchitecture.resolve(bundleValue: Bundle.main.infoDictionary?["MermarkBuildArchitecture"] as? String)
        },
        nowProvider: @escaping () -> Date = { Date() },
        fetcher: @escaping DataFetcher = { request in
            try await URLSession.shared.data(for: request)
        }
    ) {
        self.defaults = defaults
        self.architecture = architecture
        self.currentVersionProvider = currentVersionProvider
        self.currentBuildProvider = currentBuildProvider
        self.buildArchitectureProvider = buildArchitectureProvider
        self.nowProvider = nowProvider
        self.fetcher = fetcher

        if defaults.object(forKey: Keys.automaticChecksEnabled) == nil {
            self.automaticChecksEnabled = true
        } else {
            self.automaticChecksEnabled = defaults.bool(forKey: Keys.automaticChecksEnabled)
        }

        if let timestamp = defaults.object(forKey: Keys.lastCheckedTimestamp) as? Double, timestamp > 0 {
            self.lastCheckedDate = Date(timeIntervalSince1970: timestamp)
        } else {
            self.lastCheckedDate = nil
        }
    }

    func shouldPerformAutomaticCheck() -> Bool {
        guard automaticChecksEnabled else { return false }
        guard let lastCheckedDate else { return true }
        return nowProvider().timeIntervalSince(lastCheckedDate) >= Self.automaticCheckInterval
    }

    func checkForUpdatesOnLaunchIfNeeded() async {
        guard shouldPerformAutomaticCheck() else { return }
        await checkForUpdates(manual: false, presentAlerts: false)
    }

    @discardableResult
    func checkForUpdatesManually(presentAlerts: Bool = true) async -> Status {
        await checkForUpdates(manual: true, presentAlerts: presentAlerts)
    }

    @discardableResult
    func checkForUpdates(manual: Bool, presentAlerts: Bool = false) async -> Status {
        if status == .checking {
            return status
        }

        status = .checking

        var request = URLRequest(
            url: Self.latestReleaseAPIURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Mermark/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await fetcher(request)

            if let http = response as? HTTPURLResponse {
                switch http.statusCode {
                case 200..<300:
                    break
                case 404:
                    let message = "当前仓库尚未发布任何 GitHub Release 版本。"
                    status = .failed(message)
                    if manual && presentAlerts {
                        presentFailureAlert(message: message)
                    }
                    return status
                case 403, 429:
                    let message = "GitHub API 请求频率受限，请稍后再试或直接打开发布页查看。"
                    status = .failed(message)
                    if manual && presentAlerts {
                        presentFailureAlert(message: message)
                    }
                    return status
                default:
                    let message = "无法获取更新信息（HTTP \(http.statusCode)）。"
                    status = .failed(message)
                    if manual && presentAlerts {
                        presentFailureAlert(message: message)
                    }
                    return status
                }
            }

            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            lastCheckedDate = nowProvider()

            guard let evaluation = AppUpdateEvaluator.evaluate(
                release: release,
                currentVersionString: currentVersionString,
                architecture: architecture,
                skippedVersion: skippedVersion,
                ignoreSkipped: manual
            ) else {
                let message = "无法解析最新发布版本号（\(release.tagName)）。"
                status = .failed(message)
                if manual && presentAlerts {
                    presentFailureAlert(message: message)
                }
                return status
            }

            switch evaluation {
            case .updateAvailable(let info):
                availableUpdate = info
                status = .available(info)
                if presentAlerts || !manual {
                    onPresentUpdate?(info)
                }
            case .skipped(let info):
                availableUpdate = info
                status = .available(info)
            case .upToDate(_, let latest):
                availableUpdate = nil
                status = .upToDate(latestVersion: latest)
                if manual && presentAlerts {
                    presentUpToDateAlert()
                }
            }

            return status
        } catch {
            let message = "检查更新失败：\(error.localizedDescription)"
            status = .failed(message)
            if manual && presentAlerts {
                presentFailureAlert(message: message)
            }
            return status
        }
    }

    func skipVersion(_ version: String) {
        skippedVersion = version
    }

    func clearSkippedVersion() {
        skippedVersion = nil
    }

    func openDownload(for update: AppUpdateInfo) {
        NSWorkspace.shared.open(update.downloadURL)
    }

    func openReleasePage(for update: AppUpdateInfo) {
        NSWorkspace.shared.open(update.releasePageURL)
    }

    func openReleasesPage() {
        NSWorkspace.shared.open(Self.releasesPageURL)
    }

    private func presentUpToDateAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "当前已是最新版本"
        alert.informativeText = "Mermark \(versionDisplayString) 已是最新发布版本。"
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func presentFailureAlert(message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "检查更新失败"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.addButton(withTitle: "打开发布页")
        if alert.runModal() == .alertSecondButtonReturn {
            openReleasesPage()
        }
    }
}
