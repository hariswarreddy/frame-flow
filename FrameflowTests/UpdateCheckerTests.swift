import XCTest
@testable import Frameflow

@MainActor
final class UpdateCheckerTests: XCTestCase {
    private let macOS = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testSemanticVersionPrecedence() throws {
        let ordered = ["v0.1.9", "0.1.10-alpha", "0.1.10-alpha.2", "0.1.10-alpha.10",
                       "0.1.10-beta", "0.1.10", "0.2.0"]
        let parsed = try ordered.map { try XCTUnwrap(UpdateVersion($0)) }
        XCTAssertEqual(parsed.reversed().sorted(), parsed)
        XCTAssertEqual(UpdateVersion("0.1.1+first"), UpdateVersion("v0.1.1+second"))
        for invalid in ["", "v", "latest", "v0.1", "0.01.1", "0.1.1-rc.01", "0.1.1+", "0.1.1/other"] {
            XCTAssertNil(UpdateVersion(invalid))
        }
    }

    func testSelectionFiltersDraftsChannelsOSArchitectureAndAssets() throws {
        let eligible = release("v0.1.9", notes: "Fixes scrubbing")
        let candidates = [
            release("v9.0.0", draft: true),
            release("v8.0.0", published: false),
            release("v7.0.0", minimum: "27.2.1"),
            release("v6.0.0", arch: "x86_64"),
            release("v5.0.0", includeAsset: false),
            release("v4.0.0", includeMarker: false),
            release("v3.0.0", assetState: "new"),
            release("v0.2.0-beta.2", prerelease: true),
            release("v0.2.0-beta.1"),
            eligible
        ]
        let current = try XCTUnwrap(UpdateVersion("0.1.1"))
        let stable = GitHubUpdates.bestOffer(in: candidates, newerThan: current, channel: .stable, macOS: macOS, architecture: "arm64")
        XCTAssertEqual(stable?.version.description, "0.1.9")
        XCTAssertEqual(stable?.notes, "Fixes scrubbing")
        XCTAssertEqual(stable?.page.absoluteString, "https://github.com/hariswarreddy/frame-flow/releases/tag/v0.1.9")
        let preview = GitHubUpdates.bestOffer(in: candidates, newerThan: current, channel: .preview, macOS: macOS, architecture: "arm64")
        XCTAssertEqual(preview?.version.description, "0.2.0-beta.2")
        XCTAssertTrue(preview?.isPreview == true)
    }

    func testGitHubPayloadDecodesFromWireKeys() throws {
        let fixture = """
        [{"tag_name":"v0.2.0","draft":false,"prerelease":false,"published_at":"2026-12-18T00:00:00Z",
          "body":"<!-- frameflow-update: minimumMacOS=27.2; architectures=arm64 -->",
          "assets":[{"name":"Frameflow-0.2.0-arm64.dmg","state":"uploaded","size":1}]}]
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode([GitHubUpdateRelease].self, from: Data(fixture.utf8))
        let current = try XCTUnwrap(UpdateVersion("0.1.1"))
        XCTAssertEqual(GitHubUpdates.bestOffer(in: response, newerThan: current, channel: .stable,
                                               macOS: macOS, architecture: "arm64")?.version.description, "0.2.0")
    }

    func testStartupThrottlePersistsAndManualCheckWorksWithAutomaticDisabled() async throws {
        let (suite, defaults) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = Stub([release("v0.2.0")])
        let first = checker(defaults, service)
        await first.check(now: now)
        XCTAssertEqual(first.notice?.version.description, "0.2.0")
        let reopened = checker(defaults, service)
        await reopened.check(now: now.addingTimeInterval(86_399))
        let afterThrottle = await service.calls
        XCTAssertEqual(afterThrottle, 1)
        await reopened.check(now: now.addingTimeInterval(86_400))
        let afterDay = await service.calls
        XCTAssertEqual(afterDay, 2)
        reopened.automatic = false
        reopened.channel = .preview
        let optedOut = checker(defaults, service)
        XCTAssertFalse(optedOut.automatic)
        XCTAssertEqual(optedOut.channel, .preview)
        await optedOut.check(now: now.addingTimeInterval(172_800))
        let afterOptOut = await service.calls
        XCTAssertEqual(afterOptOut, 2)
        await optedOut.check(manually: true, now: now.addingTimeInterval(172_800))
        guard case .available = optedOut.status else { return XCTFail("A manual check should show the update.") }
        XCTAssertNil(optedOut.notice)
    }

    func testRemindAndSkipPersistForThatVersion() async throws {
        let (suite, defaults) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = Stub([release("v0.2.0")])
        let first = checker(defaults, service)
        await first.check(now: now)
        let offer = try XCTUnwrap(first.notice)
        first.remindLater(offer, now: now.addingTimeInterval(1800))
        let reopened = checker(defaults, service)
        await reopened.check(now: now.addingTimeInterval(86_400))
        XCTAssertNil(reopened.notice)
        await reopened.check(now: now.addingTimeInterval(172_800))
        XCTAssertEqual(reopened.notice, offer)
        reopened.skip(offer)
        await checker(defaults, service).check(now: now.addingTimeInterval(259_200))
        let skipped = checker(defaults, service)
        await skipped.check(now: now.addingTimeInterval(345_600))
        XCTAssertNil(skipped.notice)
        await service.replace(with: [release("v0.2.1")])
        await skipped.check(now: now.addingTimeInterval(432_000))
        XCTAssertEqual(skipped.notice?.version.description, "0.2.1")
    }

    func testOfflineAttemptsAreThrottledAndDoNotPresentANotice() async throws {
        let (suite, defaults) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let checker = UpdateChecker(defaults: defaults, currentVersion: "0.1.1", macOS: macOS,
                                    architecture: "arm64") { throw URLError(.notConnectedToInternet) }
        await checker.check(now: now)
        XCTAssertEqual(checker.status, .unavailable)
        XCTAssertNil(checker.notice)
        await checker.check(now: now.addingTimeInterval(120))
        XCTAssertEqual(checker.lastAttempt, now)
    }

    private func preferences() throws -> (String, UserDefaults) {
        let suite = "Frameflow.Updates.\(UUID())"
        return (suite, try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    private func checker(_ defaults: UserDefaults, _ service: Stub) -> UpdateChecker {
        UpdateChecker(defaults: defaults, currentVersion: "0.1.1", macOS: macOS,
                      architecture: "arm64", fetch: { await service.fetch() })
    }

    private func release(_ tag: String, draft: Bool = false, published: Bool = true, prerelease: Bool = false,
                         minimum: String = "27.2", arch: String = "arm64", includeAsset: Bool = true,
                         includeMarker: Bool = true, assetState: String = "uploaded", notes: String = "") -> GitHubUpdateRelease {
        let assets = includeAsset
            ? [GitHubUpdateRelease.Asset(name: "Frameflow-\(tag.dropFirst())-\(arch).dmg", state: assetState, size: 25)]
            : []
        let body = includeMarker ? "<!-- frameflow-update: minimumMacOS=\(minimum); architectures=\(arch) -->\n\(notes)" : notes
        return GitHubUpdateRelease(tagName: tag, draft: draft, prerelease: prerelease,
                                    publishedAt: published ? "2026-12-18T00:00:00Z" : nil, body: body, assets: assets)
    }

    private actor Stub {
        private(set) var calls = 0
        var releases: [GitHubUpdateRelease]
        init(_ releases: [GitHubUpdateRelease]) { self.releases = releases }
        func fetch() -> [GitHubUpdateRelease] { calls += 1; return releases }
        func replace(with releases: [GitHubUpdateRelease]) { self.releases = releases }
    }
}
