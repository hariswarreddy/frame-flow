import Foundation
import Observation

struct UpdateVersion: Comparable, CustomStringConvertible, Sendable {
    private let core: [Int]
    private let prerelease: [String]

    init?(_ tag: String) {
        let raw = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let build = raw.split(separator: "+", omittingEmptySubsequences: false)
        guard let precedence = build.first, !precedence.isEmpty, build.count <= 2,
              build.count == 1 || Self.identifiers(build[1], strictNumbers: false) != nil else { return nil }
        let fields = precedence.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = fields[0].split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count == 3, numbers.allSatisfy({ Self.isNumber($0) && ($0.count == 1 || $0.first != "0") }) else { return nil }
        let core = numbers.compactMap { Int($0) }
        guard core.count == 3 else { return nil }
        if fields.count == 2 {
            guard let identifiers = Self.identifiers(fields[1], strictNumbers: true) else { return nil }
            prerelease = identifiers
        } else {
            prerelease = []
        }
        self.core = core
    }

    var isPreview: Bool { !prerelease.isEmpty }

    var description: String {
        core.map(String.init).joined(separator: ".") +
        (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: "."))
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.core != rhs.core { return lhs.core.lexicographicallyPrecedes(rhs.core) }
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty }
        return lhs.prerelease.lexicographicallyPrecedes(rhs.prerelease) { a, b in
            let aNumeric = isNumber(a)
            let bNumeric = isNumber(b)
            if aNumeric != bNumeric { return aNumeric }
            if aNumeric && a.count != b.count { return a.count < b.count }
            return a < b
        }
    }

    private static func isNumber(_ value: some StringProtocol) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func identifiers(_ value: Substring, strictNumbers: Bool) -> [String]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ part in
            !part.isEmpty && part.utf8.allSatisfy { byte in
                (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || byte == 45
            } && (!strictNumbers || !isNumber(part) || part.count == 1 || part.first != "0")
        }) else { return nil }
        return parts.map(String.init)
    }
}

enum UpdateChannel: String, CaseIterable {
    case stable, preview
    var title: String { self == .stable ? "Stable" : "Stable and Previews" }
}

struct UpdateOffer: Equatable, Sendable {
    let version: UpdateVersion
    let page: URL
    let notes: String
    let isPreview: Bool
}

struct GitHubUpdateRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let state: String
        let size: Int
    }

    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let publishedAt: String?
    let body: String?
    let assets: [Asset]
}

enum GitHubUpdates {
    private static let path = "/repos/hariswarreddy/frame-flow/releases"
    private static let endpoint = URL(string: "https://api.github.com\(path)?per_page=100")!
    private static let releaseRoot = "https://github.com/hariswarreddy/frame-flow/releases/tag"

    static func fetch() async throws -> [GitHubUpdateRelease] {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: ReleaseRedirectPolicy(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var releases: [GitHubUpdateRelease] = []
        var url: URL? = endpoint
        var visited = Set<URL>()
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        while let page = url {
            guard visited.insert(page).inserted else { throw URLError(.badServerResponse) }
            var request = URLRequest(url: page)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            let (body, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            releases += try decoder.decode([GitHubUpdateRelease].self, from: body)
            url = nextPage(response.value(forHTTPHeaderField: "Link"))
        }
        return releases
    }

    static func bestOffer(in releases: [GitHubUpdateRelease], newerThan current: UpdateVersion,
                          channel: UpdateChannel, macOS: OperatingSystemVersion, architecture: String) -> UpdateOffer? {
        let system = [macOS.majorVersion, macOS.minorVersion, macOS.patchVersion]
        return releases.compactMap { release -> UpdateOffer? in
            guard !release.draft, release.publishedAt != nil,
                  let version = UpdateVersion(release.tagName), version > current else { return nil }
            let isPreview = release.prerelease || version.isPreview
            guard channel == .preview || !isPreview else { return nil }

            let body = release.body ?? ""
            // GitHub release assets have no OS or architecture metadata. Require
            // our build-derived marker and a matching uploaded installer.
            let marker = /(?m)^<!-- frameflow-update: minimumMacOS=([0-9]+\.[0-9]+(?:\.[0-9]+)?); architectures=((?:arm64|x86_64)(?:,(?:arm64|x86_64))*) -->\r?$/
            let markers = body.matches(of: marker)
            guard markers.count == 1, let match = markers.first else { return nil }
            var minimum = match.1.split(separator: ".").compactMap { Int($0) }
            guard minimum.count == match.1.split(separator: ".").count else { return nil }
            if minimum.count == 2 { minimum.append(0) }
            guard !system.lexicographicallyPrecedes(minimum), match.2.split(separator: ",").contains(where: { $0 == architecture })
            else { return nil }

            let rawVersion = release.tagName.hasPrefix("v") ? String(release.tagName.dropFirst()) : release.tagName
            let names = ["Frameflow-\(rawVersion)-\(architecture).dmg", "Frameflow-\(rawVersion)-universal.dmg"]
            guard release.assets.contains(where: { names.contains($0.name) && $0.state == "uploaded" && $0.size > 0 }),
                  let page = URL(string: "\(releaseRoot)/\(release.tagName)") else { return nil }
            let notes = body.replacing(marker, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return UpdateOffer(version: version, page: page, notes: String(notes.prefix(12_000)), isPreview: isPreview)
        }.max { $0.version < $1.version }
    }

    private static func nextPage(_ link: String?) -> URL? {
        guard let next = link?.split(separator: ",").first(where: { $0.contains("rel=\"next\"") }),
              let start = next.firstIndex(of: "<"), let end = next.firstIndex(of: ">"), start < end,
              let url = URL(string: String(next[next.index(after: start)..<end])), allows(url)
        else { return nil }
        return url
    }

    fileprivate static func allows(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host == "api.github.com" && url.path == path &&
               url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }
}

private final class ReleaseRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(GitHubUpdates.allows(request.url) ? request : nil)
    }
}

@Observable
@MainActor
final class UpdateChecker {
    enum Status: Equatable {
        case idle, checking, current, unavailable, available(UpdateOffer)
    }

    private let defaults: UserDefaults
    private let macOS: OperatingSystemVersion
    private let architecture: String
    private let fetch: @Sendable () async throws -> [GitHubUpdateRelease]
    let currentVersion: String
    private(set) var status: Status = .idle
    private(set) var notice: UpdateOffer?
    private(set) var lastAttempt: Date?
    var showUpdatesSettings = false

    var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "updates.automatic")
            if !automatic { notice = nil }
        }
    }

    var channel: UpdateChannel {
        didSet {
            guard channel != oldValue else { return }
            channelRevision &+= 1
            defaults.set(channel.rawValue, forKey: "updates.channel")
            notice = nil
            if status != .checking { status = .idle }
        }
    }

    @ObservationIgnored private var channelRevision = 0
    private static let interval: TimeInterval = 24 * 60 * 60

    init(defaults: UserDefaults = .standard,
         currentVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
         macOS: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
         architecture: String = UpdateChecker.nativeArchitecture,
         fetch: @escaping @Sendable () async throws -> [GitHubUpdateRelease] = GitHubUpdates.fetch) {
        self.defaults = defaults
        self.currentVersion = currentVersion
        self.macOS = macOS
        self.architecture = architecture
        self.fetch = fetch
        automatic = defaults.object(forKey: "updates.automatic") as? Bool ?? true
        channel = defaults.string(forKey: "updates.channel").flatMap(UpdateChannel.init(rawValue:)) ?? .stable
        lastAttempt = defaults.object(forKey: "updates.lastAttempt") as? Date
    }

    nonisolated static var nativeArchitecture: String {
        #if arch(arm64)
        "arm64"
        #elseif arch(x86_64)
        "x86_64"
        #else
        "unknown"
        #endif
    }

    func check(manually: Bool = false, now: Date = .now) async {
        guard status != .checking else { return }
        if !manually {
            guard automatic, lastAttempt.map({ now.timeIntervalSince($0) >= Self.interval }) ?? true else { return }
        }
        guard let current = UpdateVersion(currentVersion) else { status = .unavailable; return }

        lastAttempt = now
        defaults.set(now, forKey: "updates.lastAttempt")
        let revision = channelRevision
        status = .checking
        notice = nil
        do {
            let releases = try await fetch()
            try Task.checkCancellation()
            guard revision == channelRevision else { status = .idle; return }
            guard let offer = GitHubUpdates.bestOffer(in: releases, newerThan: current, channel: channel,
                                                      macOS: macOS, architecture: architecture) else {
                status = .current
                return
            }
            status = .available(offer)
            if !manually, automatic, shouldNotify(offer, now: now) { notice = offer }
        } catch {
            status = Task.isCancelled || revision != channelRevision ? .idle : .unavailable
        }
    }

    func remindLater(_ offer: UpdateOffer, now: Date = .now) {
        defaults.set(offer.version.description, forKey: "updates.reminderVersion")
        defaults.set(now.addingTimeInterval(Self.interval), forKey: "updates.remindAfter")
        dismissNotice()
        status = .idle
    }

    func skip(_ offer: UpdateOffer) {
        defaults.set(offer.version.description, forKey: "updates.skippedVersion")
        notice = nil
        status = .idle
    }

    func dismissNotice() { notice = nil }

    private func shouldNotify(_ offer: UpdateOffer, now: Date) -> Bool {
        let version = offer.version.description
        if defaults.string(forKey: "updates.skippedVersion") == version { return false }
        if defaults.string(forKey: "updates.reminderVersion") == version,
           let deadline = defaults.object(forKey: "updates.remindAfter") as? Date, now < deadline { return false }
        return true
    }
}
