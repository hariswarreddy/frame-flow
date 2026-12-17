import Foundation
import Observation

enum MediaTime {
    static func label(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–:––" }
        let whole = seconds.rounded(.down)
        return Duration.seconds(whole).formatted(.time(pattern: whole >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
    var url: URL
    var format: String
    var bookmark: Data?
    var relativeName: String?
    var position: Double
    var duration: Double?
    var opened: Date
    var completed: Bool

    var id: URL { url.standardizedFileURL }
    var name: String { url.lastPathComponent }
    var remaining: Double? {
        guard let duration, duration.isFinite, position.isFinite, duration > 0 else { return nil }
        return max(0, duration - max(0, position))
    }

    var playbackDetail: String {
        if let remaining {
            return "At \(MediaTime.label(position)) · \(MediaTime.label(remaining)) left"
        }
        return "At \(MediaTime.label(position))"
    }

    var resumePosition: Double? {
        guard format == MediaFormat.video.rawValue, !completed, position >= 5,
              duration.map({ $0 - position >= 3 }) ?? true else { return nil }
        return position
    }

    static func record(_ item: MediaItem, at date: Date) -> Self {
        let anchor = item.accessURL
        let scoped = anchor.startAccessingSecurityScopedResource()
        defer { if scoped { anchor.stopAccessingSecurityScopedResource() } }
        let bookmark = try? anchor.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                includingResourceValuesForKeys: nil, relativeTo: nil)
        return .init(url: item.id, format: item.format.rawValue, bookmark: bookmark,
                     relativeName: anchor.standardizedFileURL == item.id ? nil : item.name,
                     position: 0, duration: nil, opened: date, completed: false)
    }

    func resolve() -> MediaItem? {
        guard let type = MediaFormat(rawValue: format), url.isFileURL else { return nil }
        var anchor = url
        if let bookmark {
            var stale = false
            guard let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                          relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            anchor = resolved
        }
        var target = anchor
        if bookmark != nil, let relativeName {
            guard relativeName == URL(fileURLWithPath: relativeName).lastPathComponent,
                  relativeName != ".", relativeName != ".." else { return nil }
            target = anchor.appendingPathComponent(relativeName)
        }
        let scoped = anchor.startAccessingSecurityScopedResource()
        defer { if scoped { anchor.stopAccessingSecurityScopedResource() } }
        guard (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: target.path) else { return nil }
        return MediaItem(url: target, format: type, accessURL: anchor)
    }
}

final class HistoryStore: Sendable {
    private let file: URL?
    private let queue = DispatchQueue(label: "app.frameflow.history", qos: .utility)

    init(file: URL?) { self.file = file }

    func read() async -> [HistoryEntry] {
        await withCheckedContinuation { continuation in
            queue.async {
                let entries = self.file.flatMap { try? Data(contentsOf: $0) }
                    .flatMap { try? JSONDecoder().decode([HistoryEntry].self, from: $0) } ?? []
                continuation.resume(returning: Array(entries.prefix(120)))
            }
        }
    }

    func write(_ entries: [HistoryEntry]) {
        queue.async {
            guard let file = self.file else { return }
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(entries).write(to: file, options: .atomic)
            } catch {
                NSLog("Frameflow could not save playback history: %@", error.localizedDescription)
            }
        }
    }

    func flush() { queue.sync {} }
}

@Observable
@MainActor
final class PlaybackHistory {
    private(set) var entries: [HistoryEntry] = []
    private(set) var ready = false
    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private var loading: Task<[HistoryEntry], Never>
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var revision = 0

    convenience init() {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["FRAMEFLOW_UI_TEST_HISTORY"],
           let identifier = UUID(uuidString: value) {
            self.init(store: HistoryStore(file: FileManager.default.temporaryDirectory
                .appendingPathComponent("Frameflow-UI-\(identifier.uuidString)/History.json")))
            return
        }
        #endif
        let location = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("Frameflow/History.json")
        self.init(store: HistoryStore(file: location))
    }

    init(store: HistoryStore) {
        self.store = store
        loading = Task { await store.read() }
        preparation = Task { [weak self, loading] in
            let entries = await loading.value
            guard let self, !self.ready else { return }
            self.entries = entries
            self.ready = true
        }
    }

    var continuing: [HistoryEntry] { entries.filter { $0.resumePosition != nil } }

    func entry(for url: URL) -> HistoryEntry? { entries.first { $0.id == url.standardizedFileURL } }

    func waitUntilReady() async {
        await preparation?.value
    }

    func prepare(_ item: MediaItem) async -> HistoryEntry? {
        let generation = revision
        let date = Date()
        let record = await Task.detached(priority: .utility) { HistoryEntry.record(item, at: date) }.value
        guard generation == revision, !Task.isCancelled else { return nil }
        return record
    }

    func save(_ record: HistoryEntry) {
        entries.removeAll { $0.id == record.id }
        entries.append(record)
        entries.sort { $0.opened > $1.opened }
        if entries.count > 120 { entries.removeLast(entries.count - 120) }
        store.write(entries)
    }

    func remove(_ id: URL) {
        revision &+= 1
        entries.removeAll { $0.id == id }
        store.write(entries)
    }

    func clear() {
        revision &+= 1
        entries = []
        ready = true
        store.write([])
    }

    func flush() { store.flush() }
}
