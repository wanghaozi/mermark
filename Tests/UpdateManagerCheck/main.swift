import Foundation

@main
struct UpdateManagerCheck {
    @MainActor
    static func main() async {
        // 1. SemanticVersion parsing & ordering.
        require(SemanticVersion("v0.3.0")?.description == "0.3.0", "parse v0.3.0")
        require(SemanticVersion("0.3.0")?.description == "0.3.0", "parse 0.3.0")
        require(SemanticVersion("0.3")?.description == "0.3.0", "parse 0.3")
        require(SemanticVersion("0.3.0-beta.1")?.description == "0.3.0-beta.1", "parse prerelease")
        require(SemanticVersion("1.2.3+build.42")?.description == "1.2.3", "ignore build metadata")
        require(SemanticVersion("") == nil, "empty string must be invalid")
        require(SemanticVersion("invalid") == nil, "non-version string must be invalid")
        require(SemanticVersion("1.2.3-") == nil, "trailing dash must be invalid")
        require(SemanticVersion("1") == nil, "single component must be invalid")

        require(SemanticVersion("0.3.0")! > SemanticVersion("0.2.5")!, "0.3.0 > 0.2.5")
        require(SemanticVersion("0.10.0")! > SemanticVersion("0.3.0")!, "0.10.0 > 0.3.0")
        require(SemanticVersion("0.3.0")! > SemanticVersion("0.3.0-rc.1")!, "stable > rc")
        require(SemanticVersion("0.3.0-beta.10")! > SemanticVersion("0.3.0-beta.2")!, "beta.10 > beta.2")
        require(SemanticVersion("1.0.0")! > SemanticVersion("0.99.9")!, "1.0.0 > 0.99.9")

        // 2. Asset selection by architecture.
        let armAsset = ReleaseAsset(
            name: "Mermark-0.4.0-macos-arm64.zip",
            browserDownloadURL: URL(string: "https://example.com/arm64.zip")!,
            size: 100
        )
        let intelAsset = ReleaseAsset(
            name: "Mermark-0.4.0-macos-x86_64.zip",
            browserDownloadURL: URL(string: "https://example.com/x86_64.zip")!,
            size: 100
        )
        let universalAsset = ReleaseAsset(
            name: "Mermark-0.4.0-macos-universal.zip",
            browserDownloadURL: URL(string: "https://example.com/universal.zip")!,
            size: 200
        )
        let checksumAsset = ReleaseAsset(
            name: "SHA256SUMS.txt",
            browserDownloadURL: URL(string: "https://example.com/SHA256SUMS.txt")!,
            size: 10
        )

        require(
            AppUpdateEvaluator.selectDownloadAsset(
                from: [checksumAsset, universalAsset, intelAsset, armAsset],
                architecture: .arm64
            ) == armAsset,
            "arm64 should select arm64 zip"
        )
        require(
            AppUpdateEvaluator.selectDownloadAsset(
                from: [checksumAsset, universalAsset, intelAsset, armAsset],
                architecture: .x86_64
            ) == intelAsset,
            "x86_64 should select x86_64 zip"
        )
        require(
            AppUpdateEvaluator.selectDownloadAsset(
                from: [checksumAsset, universalAsset],
                architecture: .arm64
            ) == universalAsset,
            "should fall back to universal zip"
        )
        require(
            AppUpdateEvaluator.selectDownloadAsset(from: [checksumAsset], architecture: .arm64) == nil,
            "should ignore non-package assets"
        )

        // 3. AppUpdateEvaluator evaluation.
        let releaseURL = URL(string: "https://github.com/wanghaozi/mermark/releases/tag/v0.4.0")!
        let newerRelease = GitHubRelease(
            tagName: "v0.4.0",
            name: "Mermark v0.4.0",
            body: "  ### Added\n- New feature  \n",
            htmlURL: releaseURL,
            publishedAt: "2026-12-30T08:00:00Z",
            draft: false,
            prerelease: false,
            assets: [checksumAsset, universalAsset, intelAsset, armAsset]
        )

        if case let .updateAvailable(info)? = AppUpdateEvaluator.evaluate(
            release: newerRelease,
            currentVersionString: "0.3.0",
            architecture: .arm64,
            skippedVersion: nil,
            ignoreSkipped: false
        ) {
            require(info.latestVersion == "0.4.0", "latestVersion mismatch")
            require(info.releaseNotes == "### Added\n- New feature", "releaseNotes should be trimmed")
            require(info.downloadURL == armAsset.browserDownloadURL, "downloadURL should match arm64")
            require(info.downloadAssetName == armAsset.name, "downloadAssetName mismatch")
            require(info.publishedDateText != nil, "publishedDateText should parse ISO8601")
        } else {
            require(false, "expected updateAvailable for newer release")
        }

        if case .upToDate(currentVersion: "0.4.0", latestVersion: "0.4.0")? = AppUpdateEvaluator.evaluate(
            release: newerRelease,
            currentVersionString: "0.4.0",
            architecture: .arm64,
            skippedVersion: nil,
            ignoreSkipped: false
        ) {
            // ok
        } else {
            require(false, "expected upToDate for equal version")
        }

        if case .upToDate(currentVersion: "0.5.0", latestVersion: "0.4.0")? = AppUpdateEvaluator.evaluate(
            release: newerRelease,
            currentVersionString: "0.5.0",
            architecture: .arm64,
            skippedVersion: nil,
            ignoreSkipped: false
        ) {
            // ok
        } else {
            require(false, "expected upToDate for older release")
        }

        let draftRelease = GitHubRelease(
            tagName: "v0.9.0",
            name: nil,
            body: nil,
            htmlURL: releaseURL,
            publishedAt: nil,
            draft: true,
            prerelease: false,
            assets: []
        )
        let preRelease = GitHubRelease(
            tagName: "v0.9.0-beta.1",
            name: nil,
            body: nil,
            htmlURL: releaseURL,
            publishedAt: nil,
            draft: false,
            prerelease: true,
            assets: []
        )
        require(
            AppUpdateEvaluator.evaluate(
                release: draftRelease,
                currentVersionString: "0.3.0",
                architecture: .arm64,
                skippedVersion: nil,
                ignoreSkipped: true
            ) == nil,
            "draft release must be ignored"
        )
        require(
            AppUpdateEvaluator.evaluate(
                release: preRelease,
                currentVersionString: "0.3.0",
                architecture: .arm64,
                skippedVersion: nil,
                ignoreSkipped: true
            ) == nil,
            "prerelease must be ignored"
        )

        if case .skipped? = AppUpdateEvaluator.evaluate(
            release: newerRelease,
            currentVersionString: "0.3.0",
            architecture: .arm64,
            skippedVersion: "0.4.0",
            ignoreSkipped: false
        ) {
            // ok
        } else {
            require(false, "expected skipped when version matches skippedVersion")
        }

        if case .updateAvailable? = AppUpdateEvaluator.evaluate(
            release: newerRelease,
            currentVersionString: "0.3.0",
            architecture: .arm64,
            skippedVersion: "0.4.0",
            ignoreSkipped: true
        ) {
            // ok
        } else {
            require(false, "manual check should ignore skippedVersion")
        }

        // 4. UpdateManager behavior with isolated UserDefaults & mock fetcher.
        let suiteName = "Mermark.UpdateManagerCheck"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        final class ClockBox: @unchecked Sendable {
            var now: Date
            init(_ now: Date) { self.now = now }
        }
        let clock = ClockBox(Date(timeIntervalSince1970: 1_760_000_000))

        let releaseJSON = """
        {
          "tag_name": "v0.4.0",
          "name": "Mermark v0.4.0",
          "body": "### Added\\n- Fast update check",
          "html_url": "https://github.com/wanghaozi/mermark/releases/tag/v0.4.0",
          "published_at": "2026-12-30T08:00:00Z",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Mermark-0.4.0-macos-arm64.zip",
              "browser_download_url": "https://github.com/wanghaozi/mermark/releases/download/v0.4.0/Mermark-0.4.0-macos-arm64.zip",
              "size": 12345
            }
          ]
        }
        """.data(using: .utf8)!

        let manager = UpdateManager(
            defaults: defaults,
            architecture: .arm64,
            currentVersionProvider: { "0.3.0" },
            currentBuildProvider: { "8" },
            nowProvider: { clock.now },
            fetcher: { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (releaseJSON, response)
            }
        )

        var presentedVersions: [String] = []
        manager.onPresentUpdate = { info in
            presentedVersions.append(info.latestVersion)
        }

        require(manager.automaticChecksEnabled == true, "automatic checks default must be true")
        require(manager.shouldPerformAutomaticCheck() == true, "should check on first launch")

        await manager.checkForUpdatesOnLaunchIfNeeded()
        require(presentedVersions == ["0.4.0"], "launch check should present available update")
        require(manager.lastCheckedDate == clock.now, "lastCheckedDate should be persisted")
        require(manager.shouldPerformAutomaticCheck() == false, "should throttle within 24 hours")

        clock.now = clock.now.addingTimeInterval(24 * 60 * 60 + 1)
        require(manager.shouldPerformAutomaticCheck() == true, "should check again after 24 hours")

        manager.skipVersion("0.4.0")
        await manager.checkForUpdatesOnLaunchIfNeeded()
        require(presentedVersions == ["0.4.0"], "skipped version must not auto-present")

        let manualStatus = await manager.checkForUpdatesManually(presentAlerts: false)
        if case let .available(info) = manualStatus {
            require(info.latestVersion == "0.4.0", "manual check should still report available update")
        } else {
            require(false, "expected .available status from manual check")
        }

        // HTTP 404 friendly error handling.
        let notFoundManager = UpdateManager(
            defaults: defaults,
            architecture: .arm64,
            currentVersionProvider: { "0.3.0" },
            currentBuildProvider: { "8" },
            nowProvider: { clock.now },
            fetcher: { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 404,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(), response)
            }
        )
        let notFoundStatus = await notFoundManager.checkForUpdatesManually(presentAlerts: false)
        if case let .failed(message) = notFoundStatus {
            require(message.contains("Release"), "404 message should explain missing release")
        } else {
            require(false, "expected .failed status for HTTP 404")
        }

        // Build architecture resolution & version formatting.
        require(BuildArchitecture.resolve(bundleValue: "arm64", runtime: .x86_64) == .arm64, "resolve arm64")
        require(BuildArchitecture.resolve(bundleValue: "x86_64", runtime: .arm64) == .x86_64, "resolve x86_64")
        require(BuildArchitecture.resolve(bundleValue: "UNIVERSAL", runtime: .x86_64) == .universal, "resolve UNIVERSAL case-insensitively")
        require(BuildArchitecture.resolve(bundleValue: nil, runtime: .arm64) == .arm64, "nil fallback arm64")
        require(BuildArchitecture.resolve(bundleValue: nil, runtime: .x86_64) == .x86_64, "nil fallback x86_64")
        require(
            BuildArchitecture.formatVersionDisplay(version: "0.3.3", build: "11", architecture: .arm64) == "v0.3.3 (11) · Apple Silicon (arm64)",
            "formatVersionDisplay with build"
        )
        require(
            BuildArchitecture.formatVersionDisplay(version: "0.3.3", build: "", architecture: .universal) == "v0.3.3 · Universal (arm64 + x86_64)",
            "formatVersionDisplay without build"
        )
        require(BuildArchitecture.aboutVersionLine(build: "11", architecture: .x86_64) == "11 · x86_64", "aboutVersionLine with build")
        require(BuildArchitecture.aboutVersionLine(build: "", architecture: .universal) == "universal", "aboutVersionLine without build")

        let archManager = UpdateManager(
            defaults: defaults,
            architecture: .arm64,
            currentVersionProvider: { "0.3.3" },
            currentBuildProvider: { "11" },
            buildArchitectureProvider: { .universal },
            nowProvider: { clock.now },
            fetcher: { _ in throw URLError(.badURL) }
        )
        require(archManager.currentBuildArchitecture == .universal, "manager build architecture")
        require(archManager.versionDisplayString == "v0.3.3 (11) · Universal (arm64 + x86_64)", "manager versionDisplayString")
        require(archManager.aboutVersionField == "11 · universal", "manager aboutVersionField")

        print("Update manager checks passed.")
    }
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Check failed: \(message)\n".utf8))
        exit(1)
    }
}
