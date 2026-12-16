import AppKit
import SwiftUI
import XCTest
@testable import Frameflow

@MainActor
final class PlaybackIntegrationTests: XCTestCase {
    func testMP4TransportRatesAndRendering() async throws {
        let rig = PlaybackRig()
        defer { rig.close() }
        let clock = ContinuousClock()
        let start = clock.now
        rig.engine.load(try fixture("Video.mp4", format: .video))
        try await rig.wait("MP4 playback") { $0.status == .playing && $0.hasVideo && $0.position > 0.15 }
        let startup = start.duration(to: clock.now)
        XCTAssertEqual(try XCTUnwrap(rig.snapshot.duration), 8, accuracy: 0.2)

        let initial = await rig.engine.diagnostics()
        XCTAssertEqual(initial.pitchCorrection, true)
        XCTAssertEqual(initial.audioOutput, "coreaudio")
        XCTAssertGreaterThan(initial.presentedFrames, 0)

        for rate in [1.0, 1.5, 2.0] {
            rig.engine.setSpeed(rate)
            try await rig.wait("rate \(rate)") { $0.speed == rate }
            let before = rig.snapshot.position
            let timing = clock.now
            try await Task.sleep(for: .milliseconds(800))
            let elapsed = timing.duration(to: clock.now)
            let advance = rig.snapshot.position - before
            XCTAssertGreaterThan(advance, 0.55 * rate)
            XCTAssertLessThan(advance, 1.1 * rate)
            let diagnostics = await rig.engine.diagnostics()
            print("FRAMEFLOW rate=\(rate) advance=\(advance)s wall=\(elapsed) \(diagnostics)")
        }

        rig.engine.setPaused(true)
        try await rig.wait("pause") { $0.status == .paused }
        let seekStart = clock.now
        rig.engine.seek(to: 5)
        try await rig.wait("seek") { !$0.seeking && abs($0.position - 5) < 0.2 && $0.status == .paused }
        print("FRAMEFLOW startup-to-position>0.15=\(startup) paused-seek=\(seekStart.duration(to: clock.now))")

        rig.engine.stop()
        try await rig.wait("stop") { $0.status == .stopped && $0.position == 0 }
        rig.engine.replay()
        try await rig.wait("replay") { $0.status == .playing && $0.position < 1 }
    }

    func testMKVTracksAndSoftwareDecode() async throws {
        let rig = PlaybackRig()
        defer { rig.close() }
        rig.engine.load(try fixture("Tracks.mkv", format: .video))
        try await rig.wait("MKV playback and tracks") {
            $0.status == .playing && $0.tracks.count == 3 && $0.position > 0.15
        }

        let audio = try XCTUnwrap(rig.snapshot.tracks.first { $0.title == "Alternate" })
        let subtitle = try XCTUnwrap(rig.snapshot.tracks.first { $0.kind == .subtitle })
        rig.engine.selectTrack(audio.id, kind: .audio)
        rig.engine.selectTrack(subtitle.id, kind: .subtitle)
        try await rig.wait("track selection") { $0.audioTrack == audio.id && $0.subtitleTrack == subtitle.id }
        rig.engine.selectTrack(nil, kind: .subtitle)
        try await rig.wait("subtitles off") { $0.subtitleTrack == nil }

        let diagnostics = await rig.engine.diagnostics()
        XCTAssertGreaterThan(diagnostics.presentedFrames, 0)
        XCTAssertEqual(diagnostics.hardwareDecoder, "no")
        print("FRAMEFLOW MKV \(diagnostics)")
    }

    func testAudioCompletionAndRecoveryFromInvalidFile() async throws {
        let rig = PlaybackRig(showingVideo: false)
        defer { rig.close() }
        let bad = try fixture("Invalid.mp4", format: .video)
        let audio = try fixture("Audio.wav", format: .audio)
        rig.engine.load(bad)
        try await rig.wait("invalid file error") {
            if case .failed = $0.status { return true }
            return false
        }

        rig.engine.setVolume(37)
        rig.engine.setMuted(false)
        try await rig.wait("unmute") { !$0.muted }
        rig.engine.setMuted(true)
        rig.engine.setSpeed(0.25)
        try await rig.wait("volume mute and minimum rate") { $0.volume == 37 && $0.muted && $0.speed == 0.25 }
        rig.engine.setSpeed(4)
        try await rig.wait("maximum rate") { $0.speed == 4 }
        rig.engine.setSpeed(1)
        rig.engine.load(audio)
        try await rig.wait("audio playback") { $0.status == .playing && !$0.hasVideo && $0.duration != nil }
        XCTAssertEqual(try XCTUnwrap(rig.snapshot.duration), 2, accuracy: 0.1)
        let diagnostics = await rig.engine.diagnostics()
        XCTAssertEqual(diagnostics.audioOutput, "coreaudio")
        try await rig.wait("natural completion") { $0.status == .ended }
        XCTAssertEqual(rig.snapshot.position, 2, accuracy: 0.1)
        print("FRAMEFLOW audio \(diagnostics)")
    }

    private func fixture(_ name: String, format: MediaFormat) throws -> MediaItem {
        let url = try XCTUnwrap(Bundle(for: Self.self).resourceURL?
            .appendingPathComponent("PlaybackFixtures").appendingPathComponent(name))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing generated fixture \(name)")
        return MediaItem(url: url, format: format)
    }
}

@MainActor
private final class PlaybackRig {
    let engine = MPVPlaybackEngine()
    private(set) var snapshot = PlaybackSnapshot()
    private let window: NSWindow
    private var observer: Task<Void, Never>?

    init(showingVideo: Bool = true) {
        window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 640, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Frameflow Playback Test"
        window.contentView = NSHostingView(rootView: VideoSurfaceView(surface: engine.surface, showsVideo: showingVideo))
        window.orderFront(nil)
        engine.setMuted(true)

        observer = Task { [weak self, snapshots = engine.snapshots] in
            for await snapshot in snapshots { self?.snapshot = snapshot }
        }
    }

    func wait(_ description: String, until condition: (PlaybackSnapshot) -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while !condition(snapshot) {
            guard clock.now < deadline else {
                throw MPVFailure("Timed out waiting for \(description). Last state: \(snapshot)")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func close() {
        observer?.cancel()
        window.close()
        engine.shutdown()
    }
}
