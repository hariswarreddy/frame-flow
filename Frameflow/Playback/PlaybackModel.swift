import Foundation
import Observation

struct PlayerTransport: Equatable {
    var status: PlaybackSnapshot.Status = .idle
    var speed = 1.0
    var volume = 100.0
    var muted = false
    var hasVideo = false
    var tracks: [PlaybackTrack] = []
    var audioTrack: Int64?
    var subtitleTrack: Int64?

    var active: Bool { status == .playing || status == .paused }
    var playing: Bool { status == .playing }

    init() {}

    init(_ snapshot: PlaybackSnapshot) {
        status = snapshot.status
        speed = snapshot.speed
        volume = snapshot.volume
        muted = snapshot.muted
        hasVideo = snapshot.hasVideo
        tracks = snapshot.tracks
        audioTrack = snapshot.audioTrack
        subtitleTrack = snapshot.subtitleTrack
    }
}

struct PlayerTimeline: Equatable {
    var position = 0.0
    var duration: Double?
}

@Observable
@MainActor
final class PlaybackModel {
    private(set) var item: MediaItem?
    private(set) var transport = PlayerTransport()
    private(set) var timeline = PlayerTimeline()
    private(set) var media = MediaPresentation()
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var metadataTask: Task<Void, Never>?
    @ObservationIgnored private var rateBeforeHold: Double?
    let engine: MPVPlaybackEngine

    init(engine: MPVPlaybackEngine = MPVPlaybackEngine()) {
        self.engine = engine
        let snapshots = engine.snapshots
        observation = Task { [weak self] in
            for await snapshot in snapshots {
                self?.apply(snapshot)
            }
        }
    }

    deinit {
        observation?.cancel()
        metadataTask?.cancel()
        engine.shutdown()
    }

    var videoVisible: Bool {
        item?.format == .video && transport.hasVideo && transport.active
    }

    func play(_ item: MediaItem) {
        endRateHold()
        self.item = item
        media = MediaPresentation()
        let worker = Task.detached(priority: .utility) { await MediaPresentation.load(item) }
        metadataTask?.cancel()
        metadataTask = Task { [weak self] in
            let presentation = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            self?.media = presentation
        }
        engine.load(item)
    }

    func togglePlayback() {
        switch transport.status {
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

    func seek(by seconds: Double) {
        guard transport.active else { return }
        engine.seek(to: timeline.position + seconds)
    }

    func adjustVolume(by amount: Double) {
        engine.setVolume(transport.volume + amount)
    }

    func toggleMute() { engine.setMuted(!transport.muted) }

    func setRate(_ rate: Double) {
        endRateHold()
        engine.setSpeed(rate)
    }

    func beginRateHold() -> Bool {
        guard rateBeforeHold == nil, transport.playing else { return false }
        rateBeforeHold = transport.speed
        engine.setSpeed(min(4, max(2, transport.speed * 2)))
        return true
    }

    func endRateHold() {
        guard let rate = rateBeforeHold else { return }
        rateBeforeHold = nil
        engine.setSpeed(rate)
    }

    private func apply(_ snapshot: PlaybackSnapshot) {
        let nextTransport = PlayerTransport(snapshot)
        if nextTransport != transport { transport = nextTransport }
        let nextTimeline = PlayerTimeline(position: snapshot.position, duration: snapshot.duration)
        if nextTimeline != timeline { timeline = nextTimeline }
    }
}
