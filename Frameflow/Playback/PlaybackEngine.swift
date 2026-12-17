import Foundation

struct PlaybackTrack: Equatable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case audio
        case subtitle = "sub"
    }

    let id: Int64
    let kind: Kind
    let title: String
}

struct PlaybackSnapshot: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case idle
        case loading
        case playing
        case paused
        case stopped
        case ended
        case failed(String)
    }

    var status: Status = .idle
    var mediaURL: URL?
    var subtitleDelay = 0.0
    var subtitleScale = 1.0
    var position: TimeInterval = 0
    var duration: TimeInterval?
    var speed = 1.0
    var volume = 100.0
    var muted = false
    var audioRoute = StudioAudioRoute()
    var audioIssue: String?
    var hasVideo = false
    var seeking = false
    var settledSeekID: UUID?
    var tracks: [PlaybackTrack] = []
    var audioTrack: Int64?
    var subtitleTrack: Int64?
}

struct PlaybackDiagnostics: Sendable {
    let version: String?
    let hardwareDecoder: String?
    let pitchCorrection: Bool?
    let audioOutput: String?
    let audioFilter: String?
    let nativeVolume: Double?
    let audioDelay: Double?
    let avSync: Double?
    let position: Double?
    let videoDrops: Int64?
    let decoderDrops: Int64?
    let presentedFrames: UInt64
}

protocol PlaybackEngine: Sendable {
    var snapshots: AsyncStream<PlaybackSnapshot> { get }
    func load(_ item: MediaItem)
    func setPaused(_ paused: Bool)
    func seek(to position: TimeInterval)
    func setSpeed(_ speed: Double)
    func setVolume(_ volume: Double)
    func setMuted(_ muted: Bool)
    func selectTrack(_ id: Int64?, kind: PlaybackTrack.Kind)
    func stop()
    func replay()
    func shutdown()
}
