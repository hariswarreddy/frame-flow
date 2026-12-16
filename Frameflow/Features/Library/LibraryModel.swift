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

    private(set) var state: State = .empty
    private(set) var queue: [MediaItem] = []
    @ObservationIgnored private var intakeTask: Task<Void, Never>?

    func neighbor(of current: MediaItem?, offset: Int) -> MediaItem? {
        guard let current, let index = queue.firstIndex(where: { $0.id == current.id }) else {
            return offset > 0 ? queue.first : nil
        }
        let target = index + offset
        return queue.indices.contains(target) ? queue[target] : nil
    }

    func load(_ urls: [URL], includeHidden: Bool, openFile: @escaping (MediaItem) -> Void) {
        guard !urls.isEmpty else { return }
        intakeTask?.cancel()
        state = .loading
        intakeTask = Task { [weak self] in
            do {
                let selection = try await MediaIntake.read(urls, includeHidden: includeHidden)
                try Task.checkCancellation()
                if selection.items.isEmpty {
                    let message = selection.skippedCount > 0
                        ? "Choose an available local audio or video file, or a folder containing media."
                        : "Choose a folder with audio or video files directly inside it."
                    self?.state = .unavailable(message)
                } else {
                    self?.queue = selection.items
                    self?.state = .ready(selection)
                    let directURLs = Set(urls.map(\.standardizedFileURL))
                    if let item = selection.items.first(where: { directURLs.contains($0.id) }) {
                        openFile(item)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                self?.state = .unavailable("Check that the selected files are available and try again.")
            }
        }
    }
}
