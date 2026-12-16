import Foundation

struct PlaybackSnapshot: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case idle
        case loading
        case playing
        case paused
        case ended
        case failed(String)
    }

    let status: Status
    let position: TimeInterval
    let duration: TimeInterval?
}

protocol PlaybackEngine: Sendable {
    // State updates are independent of the video renderer's frame callbacks.
    func snapshots() async -> AsyncStream<PlaybackSnapshot>
    func load(_ localFile: URL) async throws
    func setPaused(_ paused: Bool) async throws
    func seek(to position: TimeInterval) async throws
    func stop() async
}
