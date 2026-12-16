import Foundation
import Observation

@Observable
@MainActor
final class PlaybackModel {
    private(set) var item: MediaItem?
    private(set) var snapshot = PlaybackSnapshot()
    @ObservationIgnored private var observation: Task<Void, Never>?
    let engine: any PlaybackEngine
    let surface: MPVVideoSurface

    init() {
        let engine = MPVPlaybackEngine()
        self.engine = engine
        surface = engine.surface
        let snapshots = engine.snapshots
        observation = Task { [weak self] in
            for await snapshot in snapshots {
                self?.snapshot = snapshot
            }
        }
    }

    deinit {
        observation?.cancel()
        engine.shutdown()
    }

    func play(_ item: MediaItem) {
        self.item = item
        engine.load(item)
    }

    func togglePlayback() {
        switch snapshot.status {
        case .playing:
            engine.setPaused(true)
        case .paused:
            engine.setPaused(false)
        case .stopped, .ended, .failed:
            engine.replay()
        case .idle, .loading:
            break
        }
    }
}
