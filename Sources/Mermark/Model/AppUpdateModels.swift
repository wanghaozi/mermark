import Foundation

struct SemanticVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: String?

    init?(major: Int, minor: Int, patch: Int = 0, prerelease: String? = nil) {
        guard major >= 0, minor >= 0, patch >= 0 else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
        if let prerelease, !prerelease.isEmpty {
            self.prerelease = prerelease
        } else {
            self.prerelease = nil
        }
    }

    init?(_ raw: String) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }

        if let plusIndex = value.firstIndex(of: "+") {
            value = String(value[..<plusIndex])
        }

        let corePart: String
        let prereleasePart: String?
        if let dashIndex = value.firstIndex(of: "-") {
            corePart = String(value[..<dashIndex])
            let suffix = String(value[value.index(after: dashIndex)...])
            guard !suffix.isEmpty else { return nil }
            prereleasePart = suffix
        } else {
            corePart = value
            prereleasePart = nil
        }

        let components = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 2 || components.count == 3 else { return nil }

        guard let major = Int(components[0]), major >= 0,
              let minor = Int(components[1]), minor >= 0 else {
            return nil
        }

        let patch: Int
        if components.count == 3 {
            guard let parsedPatch = Int(components[2]), parsedPatch >= 0 else {
                return nil
            }
            patch = parsedPatch
        } else {
            patch = 0
        }

        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prereleasePart
    }

    var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case let (left?, right?):
            let leftIDs = left.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            let rightIDs = right.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            let count = min(leftIDs.count, rightIDs.count)

            for index in 0..<count {
                let l = leftIDs[index]
                let r = rightIDs[index]
                if l == r { continue }

                if let li = Int(l), let ri = Int(r) {
                    return li < ri
                }
                if Int(l) != nil && Int(r) == nil {
                    return true
                }
                if Int(l) == nil && Int(r) != nil {
                    return false
                }
                return l < r
            }

            return leftIDs.count < rightIDs.count
        }
    }
}

enum BuildArchitecture: String, Equatable, Sendable {
    case arm64
    case x86_64
    case universal

    var shortLabel: String { rawValue }

    var displayName: String {
        switch self {
        case .arm64:
            return "Apple Silicon (arm64)"
        case .x86_64:
            return "Intel (x86_64)"
        case .universal:
            return "Universal (arm64 + x86_64)"
        }
    }

    static func resolve(bundleValue: String?, runtime: AppArchitecture = .current) -> BuildArchitecture {
        let normalized = bundleValue?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        if let matched = BuildArchitecture(rawValue: normalized) {
            return matched
        }
        return runtime == .arm64 ? .arm64 : .x86_64
    }

    static func formatVersionDisplay(version: String, build: String, architecture: BuildArchitecture) -> String {
        if build.isEmpty {
            return "v\(version) · \(architecture.displayName)"
        }
        return "v\(version) (\(build)) · \(architecture.displayName)"
    }

    static func aboutVersionLine(build: String, architecture: BuildArchitecture) -> String {
        if build.isEmpty {
            return architecture.shortLabel
        }
        return "\(build) · \(architecture.shortLabel)"
    }
}

enum AppArchitecture: String, Sendable {
    case arm64
    case x86_64

    static var current: AppArchitecture {
        #if arch(arm64)
        return .arm64
        #else
        return .x86_64
        #endif
    }

    var assetTokens: [String] {
        switch self {
        case .arm64:
            return ["arm64", "apple-silicon"]
        case .x86_64:
            return ["x86_64", "x64", "intel"]
        }
    }
}

struct ReleaseAsset: Decodable, Equatable, Sendable {
    let name: String
    let browserDownloadURL: URL
    let size: Int

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }
}

struct GitHubRelease: Decodable, Equatable, Sendable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let publishedAt: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [ReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case draft
        case prerelease
        case assets
    }
}

struct AppUpdateInfo: Equatable, Sendable {
    let currentVersion: String
    let latestVersion: String
    let tagName: String
    let releaseTitle: String
    let releaseNotes: String
    let releasePageURL: URL
    let downloadURL: URL
    let downloadAssetName: String?
    let publishedDateText: String?
}

enum UpdateEvaluation: Equatable, Sendable {
    case upToDate(currentVersion: String, latestVersion: String)
    case updateAvailable(AppUpdateInfo)
    case skipped(AppUpdateInfo)
}

enum AppUpdateEvaluator {
    static let defaultReleaseNotesFallback = "本次发布未附带详细更新说明，可前往 GitHub Release 页面查看。"

    static func selectDownloadAsset(
        from assets: [ReleaseAsset],
        architecture: AppArchitecture
    ) -> ReleaseAsset? {
        let packages = assets.filter { asset in
            let lower = asset.name.lowercased()
            return lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")
        }
        guard !packages.isEmpty else { return nil }

        let tokens = architecture.assetTokens
        if let matched = packages.first(where: { asset in
            let lower = asset.name.lowercased()
            return tokens.contains { lower.contains($0) }
        }) {
            return matched
        }

        if let universal = packages.first(where: { $0.name.lowercased().contains("universal") }) {
            return universal
        }

        return packages.first
    }

    static func evaluate(
        release: GitHubRelease,
        currentVersionString: String,
        architecture: AppArchitecture = .current,
        skippedVersion: String?,
        ignoreSkipped: Bool
    ) -> UpdateEvaluation? {
        guard !release.draft, !release.prerelease else {
            return nil
        }

        guard let current = SemanticVersion(currentVersionString),
              let latest = SemanticVersion(release.tagName) else {
            return nil
        }

        if latest <= current {
            return .upToDate(currentVersion: current.description, latestVersion: latest.description)
        }

        let trimmedBody = release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notes = trimmedBody.isEmpty ? defaultReleaseNotesFallback : trimmedBody
        let trimmedTitle = release.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = trimmedTitle.isEmpty ? "Mermark \(release.tagName)" : trimmedTitle
        let asset = selectDownloadAsset(from: release.assets, architecture: architecture)

        let info = AppUpdateInfo(
            currentVersion: current.description,
            latestVersion: latest.description,
            tagName: release.tagName,
            releaseTitle: title,
            releaseNotes: notes,
            releasePageURL: release.htmlURL,
            downloadURL: asset?.browserDownloadURL ?? release.htmlURL,
            downloadAssetName: asset?.name,
            publishedDateText: formatPublishedDate(release.publishedAt)
        )

        if !ignoreSkipped, let skippedVersion {
            let trimmedSkipped = skippedVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedSkipped == latest.description || SemanticVersion(trimmedSkipped) == latest {
                return .skipped(info)
            }
        }

        return .updateAvailable(info)
    }

    private static func formatPublishedDate(_ isoString: String?) -> String? {
        guard let isoString, !isoString.isEmpty else { return nil }

        let fractionalParser = ISO8601DateFormatter()
        fractionalParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let standardParser = ISO8601DateFormatter()
        standardParser.formatOptions = [.withInternetDateTime]

        guard let date = fractionalParser.date(from: isoString) ?? standardParser.date(from: isoString) else {
            return nil
        }

        let output = DateFormatter()
        output.locale = Locale(identifier: "en_US_POSIX")
        output.timeZone = .current
        output.dateFormat = "yyyy-MM-dd"
        return output.string(from: date)
    }
}
