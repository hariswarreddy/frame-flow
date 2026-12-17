import Foundation
import Observation
import os

struct PlayerTransport: Equatable {
    var status: PlaybackSnapshot.Status = .idle
    var speed = 1.0
    var volume = 100.0
    var muted = false
    var hasVideo = false
    var tracks: [PlaybackTrack] = []
    var audioTrack: Int64?
    var subtitleTrack: Int64?
    var subtitleDelay = 0.0
    var subtitleScale = 1.0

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
        subtitleDelay = snapshot.subtitleDelay
        subtitleScale = snapshot.subtitleScale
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
    private var pendingSeek: (id: UUID, position: Double)?
    var displayedPosition: Double { pendingSeek?.position ?? timeline.position }
    private(set) var media = MediaPresentation()
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var metadataTask: Task<Void, Never>?
    @ObservationIgnored private var rateBeforeHold: Double?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var currentRecord: HistoryEntry?
    @ObservationIgnored private var lastCheckpoint: ContinuousClock.Instant?
    @ObservationIgnored private var historyPublished = false
    @ObservationIgnored private var reportedPlayback = false
    private static let logger = Logger(subsystem: "app.frameflow.player", category: "Playback")
    @ObservationIgnored private var previousSubtitle: Int64?
    let engine: MPVPlaybackEngine
    let history: PlaybackHistory?
    private let settings: AppSettings?
    let audioStudio: AudioStudio
    @ObservationIgnored private let powerManager = PlaybackPowerManager()
    @ObservationIgnored private var playbackWindowOpen = false
    @ObservationIgnored private var terminating = false

    init(engine: MPVPlaybackEngine = MPVPlaybackEngine(), history: PlaybackHistory? = nil, audioDefaults: UserDefaults? = nil,
         settings: AppSettings? = nil) {
        self.engine = engine
        self.history = history
        self.settings = settings
        audioStudio = AudioStudio(engine: engine, defaults: audioDefaults)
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
        historyTask?.cancel()
        engine.shutdown()
    }

    var videoVisible: Bool {
        item?.format == .video && transport.hasVideo && transport.active
    }

    func setPlaybackWindowOpen(_ open: Bool) {
        playbackWindowOpen = open
        refreshPowerAssertion()
    }

    func refreshPowerAssertion() {
        powerManager.setRequired(!terminating && playbackWindowOpen && transport.playing &&
                                 videoVisible && (settings?.keepDisplayAwake ?? true))
    }

    func releasePowerForTermination() {
        terminating = true
        refreshPowerAssertion()
    }

    func play(_ item: MediaItem) { play(item, resume: nil) }

    func play(_ item: MediaItem, resume: Double?) {
        endRateHold()
        checkpoint(force: true)
        historyTask?.cancel()
        currentRecord = nil
        lastCheckpoint = nil
        historyPublished = false
        reportedPlayback = false
        previousSubtitle = nil
        self.item = item
        pendingSeek = nil
        let shouldResume = settings?.resumePlayback ?? true
        let explicitStart = shouldResume ? resume : 0
        let start = explicitStart ?? history?.entry(for: item.id)?.resumePosition
        let waitsForHistory = explicitStart == nil && history?.ready == false
        transport.status = .loading
        refreshPowerAssertion()
        timeline = PlayerTimeline(position: start ?? 0)
        if let history {
            historyTask = Task { [weak self] in
                await history.waitUntilReady()
                guard !Task.isCancelled, let self else { return }
                let resumeAt = waitsForHistory ? history.entry(for: item.id)?.resumePosition : start
                if waitsForHistory { loadMedia(item, start: resumeAt) }
                guard var record = await history.prepare(item), !Task.isCancelled else { return }
                record.position = resumeAt ?? 0
                currentRecord = record
                if transport.active || transport.status == .ended { checkpoint(force: true) }
            }
        }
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
        if !waitsForHistory { loadMedia(item, start: start) }
    }

    var seekInterval: Int { settings?.seekInterval ?? 10 }

    private func loadMedia(_ item: MediaItem, start: Double?) {
        if let settings { engine.setSpeed(settings.defaultSpeed) }
        engine.load(item, start: start)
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

    func seek(by seconds: Double) { seek(to: displayedPosition + seconds) }

    func seek(to seconds: Double) {
        guard transport.active, seconds.isFinite else { return }
        let position = max(0, min(seconds, timeline.duration ?? seconds))
        let request = UUID()
        pendingSeek = (request, position)
        engine.seek(to: position, requestID: request)
    }

    func adjustVolume(by amount: Double) {
        engine.adjustVolume(by: amount)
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

    @discardableResult
    func endRateHold() -> Double? {
        guard let rate = rateBeforeHold else { return nil }
        rateBeforeHold = nil
        engine.setSpeed(rate)
        return rate
    }

    var presentationAllowsAudioPicker: Bool {
        transport.active && transport.tracks.contains { $0.kind == .audio }
    }

    func stop() {
        checkpoint(force: true)
        engine.stop()
    }

    func cycleAudio() -> String? {
        let tracks = transport.tracks.filter { $0.kind == .audio }
        guard transport.active, !tracks.isEmpty else { return nil }
        let index = tracks.firstIndex { $0.id == transport.audioTrack }.map { ($0 + 1) % tracks.count } ?? 0
        engine.selectTrack(tracks[index].id, kind: .audio)
        return tracks[index].title
    }

    func changeSubtitles(cycle: Bool) -> String? {
        let tracks = transport.tracks.filter { $0.kind == .subtitle }
        guard transport.active, !tracks.isEmpty else { return nil }
        if !cycle, let selected = transport.subtitleTrack {
            previousSubtitle = selected
            engine.selectTrack(nil, kind: .subtitle)
            return "Subtitles Off"
        }
        let next = cycle
            ? tracks.firstIndex { $0.id == transport.subtitleTrack }.map { ($0 + 1) % tracks.count } ?? 0
            : tracks.firstIndex { $0.id == previousSubtitle } ?? 0
        previousSubtitle = tracks[next].id
        engine.selectTrack(tracks[next].id, kind: .subtitle)
        return "Subtitles: \(tracks[next].title)"
    }

    func checkpoint(force: Bool = false) {
        guard let history, var record = currentRecord, item?.id == record.id,
              transport.active || transport.status == .ended || transport.status == .stopped else { return }
        if historyPublished, history.entry(for: record.id)?.opened != record.opened {
            currentRecord = nil
            return
        }
        let now = ContinuousClock.Instant.now
        if !force, let lastCheckpoint, lastCheckpoint.duration(to: now) < .seconds(10) { return }
        if transport.status != .stopped {
            record.position = timeline.position
            record.duration = timeline.duration ?? record.duration
            record.completed = transport.status == .ended
        }
        lastCheckpoint = now
        historyPublished = true
        currentRecord = record
        history.save(record)
    }

    private func apply(_ snapshot: PlaybackSnapshot) {
        audioStudio.receive(route: snapshot.audioRoute, issue: snapshot.audioIssue)
        if let item, snapshot.mediaURL != item.id { return }
        let was = transport.status
        let nextTransport = PlayerTransport(snapshot)
        let videoEligibilityChanged = transport.status != nextTransport.status || transport.hasVideo != nextTransport.hasVideo
        if nextTransport != transport { transport = nextTransport }
        if videoEligibilityChanged { refreshPowerAssertion() }
        let nextTimeline = PlayerTimeline(position: snapshot.position, duration: snapshot.duration)
        if nextTimeline != timeline, snapshot.status != .loading { timeline = nextTimeline }
        if let pendingSeek, snapshot.settledSeekID == pendingSeek.id || !nextTransport.active {
            self.pendingSeek = nil
        }
        if !reportedPlayback, snapshot.status == .playing, snapshot.position > 0.15 {
            reportedPlayback = true
            Self.logger.notice("Local media playback advanced")
        }
        if currentRecord != nil { checkpoint(force: !historyPublished || (was != snapshot.status && snapshot.status != .playing)) }
    }
}
