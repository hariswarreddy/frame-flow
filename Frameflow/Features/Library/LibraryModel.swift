import Foundation
import Observation

@Observable
@MainActor
final class LibraryModel {
    enum State: Equatable {
        case empty
        case loading
        case ready(MediaSelection)
        case unavailable(String)
    }

    enum Filter: String, CaseIterable {
        case all = "All", video = "Videos", music = "Music"
    }

    enum Sort: String, CaseIterable {
        case name = "Name", date = "Date", duration = "Duration"
    }

    enum Repeat: String, CaseIterable {
        case off = "Off", one = "Repeat One", all = "Repeat All"
    }

    private(set) var state: State = .empty
    private(set) var queue: [MediaItem] = []
    private(set) var needsFolderAccess = false
    private(set) var durations: [URL: Double] = [:]
    private var shuffledIDs: [URL] = []
    var search = ""
    var filter: Filter = .all
    var sort: Sort = .name
    var shuffle = false {
        didSet { shuffledIDs = shuffle ? queue.map(\.id).shuffled() : [] }
    }
    var repeatMode: Repeat = .off
    private let settings: AppSettings?
    private var sessionAutoplay = false
    var autoplay: Bool {
        get { settings?.autoplay ?? sessionAutoplay }
        set {
            if let settings { settings.autoplay = newValue }
            else { sessionAutoplay = newValue }
        }
    }

    init(settings: AppSettings? = nil) { self.settings = settings }
    @ObservationIgnored private var intakeTask: Task<Void, Never>?

    deinit { intakeTask?.cancel() }

    var visibleQueue: [MediaItem] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = term.isEmpty && filter == .all ? queue : queue.filter { item in
            (term.isEmpty || item.name.localizedStandardContains(term))
                && (filter == .all || (filter == .video ? item.format == .video : item.format == .audio))
        }
        switch sort {
        case .name: return filtered
        case .date:
            return filtered.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        case .duration:
            return filtered.sorted { (durations[$0.id] ?? .infinity) < (durations[$1.id] ?? .infinity) }
        }
    }

    func recordDuration(_ duration: Double?, for item: MediaItem) {
        guard let duration, duration.isFinite, duration > 0,
              queue.contains(where: { $0.id == item.id && $0.modified == item.modified }),
              durations[item.id] != duration else { return }
        durations[item.id] = duration
    }

    func neighbor(of current: MediaItem?, offset: Int) -> MediaItem? {
        let items: [MediaItem]
        if shuffle {
            let lookup = Dictionary(uniqueKeysWithValues: visibleQueue.map { ($0.id, $0) })
            items = shuffledIDs.compactMap { lookup[$0] }
        } else {
            items = visibleQueue
        }
        guard !items.isEmpty else { return nil }
        guard let current, let index = items.firstIndex(where: { $0.id == current.id }) else {
            return offset > 0 ? items.first : nil
        }
        let next = index + offset
        if items.indices.contains(next) { return items[next] }
        if repeatMode == .all { return offset > 0 ? items.first : items.last }
        return nil
    }

    func nextAfterCompletion(_ item: MediaItem?) -> MediaItem? {
        if repeatMode == .one { return item }
        guard autoplay || repeatMode == .all else { return nil }
        return neighbor(of: item, offset: 1)
    }

    func load(_ urls: [URL], includeHidden: Bool, openFile: @escaping (MediaItem) -> Void) {
        guard !urls.isEmpty else { return }
        intakeTask?.cancel()
        needsFolderAccess = false
        state = .loading
        intakeTask = Task { [weak self] in
            do {
                let selection = try await MediaIntake.read(urls, includeHidden: includeHidden)
                try Task.checkCancellation()
                guard let self else { return }
                guard !selection.items.isEmpty else {
                    state = .unavailable("Choose an available file or a folder containing audio or video.")
                    return
                }

                let directURLs = Set(urls.map(\.standardizedFileURL))
                if let item = selection.items.first(where: { directURLs.contains($0.id) }) {
                    let authorized = selection.items.first(where: { $0.id == item.id }) ?? item
                    install(selection.items, skipped: selection.skippedCount)
                    openFile(authorized)
                    await extendQueue(for: authorized, alongside: selection.items,
                                      includeHidden: includeHidden, skipped: selection.skippedCount)
                } else {
                    install(selection.items, skipped: selection.skippedCount)
                }
            } catch is CancellationError {
                return
            } catch {
                self?.state = .unavailable("Check that the selected files are available and try again.")
            }
        }
    }

    func openRecent(_ entry: HistoryEntry, includeHidden: Bool,
                    openFile: @escaping (MediaItem, Double?) -> Void) {
        intakeTask?.cancel()
        state = .loading
        needsFolderAccess = false
        intakeTask = Task { [weak self] in
            let item = await Task.detached(priority: .utility) { entry.resolve() }.value
            guard !Task.isCancelled, let self else { return }
            guard let item else {
                state = .unavailable("This file is unavailable. If it moved, open it from its new location.")
                return
            }
            install([item], skipped: 0)
            openFile(item, entry.resumePosition)
            await extendQueue(for: item, alongside: [item], includeHidden: includeHidden, skipped: 0)
        }
    }

    private func extendQueue(for item: MediaItem, alongside selected: [MediaItem],
                             includeHidden: Bool, skipped: Int) async {
        do {
            let siblings = try await MediaIntake.related(to: item, includeHidden: includeHidden)
            try Task.checkCancellation()
            var combined = Dictionary(uniqueKeysWithValues: siblings.map { ($0.id, $0) })
            for selection in selected { combined[selection.id] = selection }
            let items = combined.values.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id.path < $1.id.path : order == .orderedAscending
            }
            install(items, skipped: skipped)
        } catch is CancellationError {
            return
        } catch {
            needsFolderAccess = true
        }
    }

    private func install(_ items: [MediaItem], skipped: Int) {
        let previous = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0.modified) })
        let compatible = Set(items.filter { previous[$0.id] == .some($0.modified) }.map(\.id))
        if !durations.isEmpty { durations = durations.filter { compatible.contains($0.key) } }
        queue = items
        if shuffle {
            let ids = Set(items.map(\.id))
            shuffledIDs = shuffledIDs.filter { ids.contains($0) }
            shuffledIDs += Array(ids.subtracting(shuffledIDs)).shuffled()
        }
        state = .ready(MediaSelection(items: items, skippedCount: skipped))
    }
}
