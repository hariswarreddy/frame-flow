import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Frameflow

@MainActor
final class AudioStudioTests: XCTestCase {
    func testBoundedPresetsAndSeparateProfilePersistence() throws {
        let domain = "FrameflowAudioTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let engine = MPVPlaybackEngine()
        defer { engine.shutdown() }
        let studio = AudioStudio(engine: engine, defaults: defaults)
        XCTAssertNil(AudioDSPPlan.make(studio.settings, volume: 100))
        XCTAssertEqual(studio.volumeMaximum, 100)

        studio.edit {
            $0.equalizer = true
            $0.gains = [900, -400, .infinity]
            $0.bass = 12
            $0.treble = -12
            $0.delay = 10
        }
        XCTAssertEqual(studio.settings.gains, [6, -6, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(studio.settings.bass, 6)
        XCTAssertEqual(studio.settings.treble, -6)
        XCTAssertEqual(studio.settings.delay, 0.5)
        let preset = try XCTUnwrap(studio.savePreset(name: "  Test Preset  "))
        studio.renamePreset(preset, name: "Listening")
        studio.setAmplificationAllowed(true)
        XCTAssertEqual(studio.volumeMaximum, 200)

        studio.assignProfile(.headphones)
        XCTAssertEqual(studio.settings, AudioEnhancements())
        XCTAssertEqual(studio.volumeMaximum, 100)
        studio.applyPreset("night")
        XCTAssertTrue(studio.settings.night)
        studio.assignProfile(.speakers)
        XCTAssertEqual(studio.settings.bass, 6)
        studio.persist()

        let restored = AudioStudio(engine: engine, defaults: defaults)
        XCTAssertEqual(restored.library.speakers.enhancements.bass, 6)
        XCTAssertTrue(restored.library.headphones.enhancements.night)
        XCTAssertEqual(restored.presets.first { $0.id == preset }?.name, "Listening")
        restored.applyPreset("flat")
        restored.updatePreset(preset)
        XCTAssertEqual(restored.presets.first { $0.id == preset }?.settings, AudioEnhancements())
        restored.deletePreset(preset)
        XCTAssertFalse(restored.presets.contains { $0.id == preset })
    }

    func testFilterCommandsReuseGraphAndFallBackAfterFailure() throws {
        var settings = AudioEnhancements()
        settings.equalizer = true
        settings.limiter = true
        let initial = try XCTUnwrap(AudioDSPPlan.make(settings, volume: 100))
        settings.gains[3] = 2
        let changed = try XCTUnwrap(AudioDSPPlan.make(settings, volume: 150))
        XCTAssertEqual(initial.stages, changed.stages)
        var session = AudioFilterSession()
        var commands: [[String]] = []
        XCTAssertTrue(session.install(initial) { commands.append($0); return true })
        XCTAssertTrue(session.update(changed) { commands.append($0); return true })
        XCTAssertTrue(commands.contains { $0.first == "af-command" && $0.last == "equalizer@band3" })
        XCTAssertEqual(commands.filter { $0.first == "af" }.count, 1)
        XCTAssertTrue(changed.graph.hasSuffix("alimiter=limit=0.89:attack=5:release=80:level=0:latency=1"))

        settings.normalization = true
        let different = try XCTUnwrap(AudioDSPPlan.make(settings, volume: 100))
        XCTAssertFalse(session.update(different) { request in
            commands.append(request)
            return request.prefix(2).elementsEqual(["af", "remove"])
        })
        XCTAssertNil(session.applied)
        XCTAssertEqual(commands.last, ["af", "remove", "@frameflow-studio"])
        XCTAssertTrue(session.install(initial) { _ in true })
        XCTAssertTrue(session.install(nil) { _ in true })
        XCTAssertNil(session.installed)
    }

    func testVolumeGateMuteAndNeutralBypass() async throws {
        let playback = PlaybackModel()
        let engine = playback.engine
        defer { engine.shutdown() }
        engine.setVolume(180)
        try await wait { playback.transport.volume == 100 }
        var report = await engine.diagnostics()
        XCTAssertEqual(report.nativeVolume, 100)
        XCTAssertFalse(report.audioFilter?.contains("frameflow-studio") == true)

        playback.audioStudio.setAmplificationAllowed(true)
        engine.setVolume(180)
        try await wait { playback.transport.volume == 180 }
        report = await engine.diagnostics()
        XCTAssertEqual(report.nativeVolume, 100)
        XCTAssertTrue(report.audioFilter?.contains("alimiter") == true)

        engine.setMuted(true)
        try await wait { playback.transport.muted }
        engine.setMuted(false)
        try await wait { !playback.transport.muted }
        XCTAssertEqual(playback.transport.volume, 180)

        playback.audioStudio.edit { $0.enabled = false }
        try await wait { playback.transport.volume == 100 }
        report = await engine.diagnostics()
        XCTAssertFalse(report.audioFilter?.contains("frameflow-studio") == true)
        engine.setVolume(37)
        try await wait { playback.transport.volume == 37 }
        let normal = await engine.diagnostics()
        XCTAssertEqual(normal.nativeVolume, 37)
    }

    func testPresetChangesDuringVideo() async throws {
        let playback = PlaybackModel()
        let engine = playback.engine
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 660, height: 420),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VideoSurfaceView(surface: engine.surface))
        window.orderFront(nil)
        defer { window.close(); engine.shutdown() }

        engine.setMuted(true)
        let root = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        let item = MediaItem(url: root.appending(path: "PlaybackFixtures/Extended.mp4"), format: .video)
        playback.play(item)
        try await wait { playback.videoVisible && playback.timeline.position > 0.3 }
        let surface = try XCTUnwrap(drawable(window.contentView))
        let initial = await engine.diagnostics()
        XCTAssertGreaterThan(initial.presentedFrames, 0)
        let baselineStart = ContinuousClock.now
        let baselineCPU = processCPU()
        try await Task.sleep(for: .milliseconds(480))
        print("FRAMEFLOW STUDIO neutral 1x wall=\(baselineStart.duration(to: .now)) cpu=\(processCPU() - baselineCPU)")

        for (rate, preset) in [(1.0, "cinema"), (1.5, "music"), (2.0, "night")] {
            playback.setRate(rate)
            try await wait { playback.transport.speed == rate }
            let before = playback.timeline.position
            let wall = ContinuousClock.now
            let cpu = processCPU()
            playback.audioStudio.applyPreset(preset)
            try await Task.sleep(for: .milliseconds(480))
            let report = await engine.diagnostics()
            print("FRAMEFLOW STUDIO preset=\(preset) rate=\(rate) wall=\(wall.duration(to: .now)) cpu=\(processCPU() - cpu) avsync=\(String(describing: report.avSync)) drops=\(String(describing: report.videoDrops))/\(String(describing: report.decoderDrops))")
            XCTAssertEqual(report.pitchCorrection, true)
            XCTAssertGreaterThan(playback.timeline.position, before + 0.1)
            XCTAssertLessThan(playback.timeline.position - before, 2.5)
            XCTAssertTrue(report.audioFilter?.contains("frameflow-studio") == true)
            XCTAssertEqual(playback.item?.id, item.id)
            XCTAssertTrue(drawable(window.contentView) === surface)
            if let sync = report.avSync { XCTAssertLessThan(abs(sync), 0.25) }
        }

        let final = await engine.diagnostics()
        XCTAssertGreaterThan(final.presentedFrames, initial.presentedFrames)
    }

    func testBypassRemovesGraphAndDelay() async throws {
        let (playback, window) = try startVideo()
        let engine = playback.engine
        defer { window.close(); engine.shutdown() }
        try await wait { playback.videoVisible && playback.timeline.position > 0.3 }
        let surface = try XCTUnwrap(drawable(window.contentView))

        playback.audioStudio.edit {
            $0.normalization = true
            $0.delay = 0.1
        }
        let enhanced = try await waitForGraph(engine, active: true)
        XCTAssertTrue(enhanced.audioFilter?.contains("dynaudnorm") == true)
        XCTAssertEqual(enhanced.audioDelay ?? -1, 0.1, accuracy: 0.001)

        for _ in 0..<3 {
            playback.audioStudio.edit { $0.enabled = false }
            let bypass = try await waitForGraph(engine, active: false)
            XCTAssertEqual(bypass.audioDelay, 0)
            playback.audioStudio.edit { $0.enabled = true }
            _ = try await waitForGraph(engine, active: true)
        }

        XCTAssertTrue(drawable(window.contentView) === surface)
        XCTAssertTrue(playback.transport.playing)
    }

    func testDeviceSwitchCancelsAmplification() async throws {
        let (playback, window) = try startVideo()
        let engine = playback.engine
        defer { window.close(); engine.shutdown() }
        try await wait { playback.videoVisible && playback.timeline.position > 0.3 }
        let surface = try XCTUnwrap(drawable(window.contentView))

        if let device = playback.audioStudio.route.devices.first {
            playback.audioStudio.setAmplificationAllowed(true)
            engine.setVolume(160)
            try await wait { playback.transport.volume == 160 }
            _ = try await waitForGraph(engine, active: true)
            playback.audioStudio.selectDevice(device.id)
            try await wait {
                playback.audioStudio.route.selected == device.id && playback.transport.volume <= 100
            }
            let capped = try await waitForGraph(engine, active: false)
            XCTAssertEqual(capped.nativeVolume, 100)
            XCTAssertEqual(capped.audioOutput, "coreaudio")
            print("FRAMEFLOW STUDIO device selected: \(device.name) · Core Audio")
            playback.audioStudio.selectDevice("auto")
            try await wait { playback.audioStudio.route.selected == "auto" }
        } else {
            print("FRAMEFLOW STUDIO no individually selectable Core Audio route reported")
        }

        engine.selectAudioDevice("coreaudio/frameflow-nonexistent-test-device")
        try await wait { playback.audioStudio.issue != nil }
        XCTAssertEqual(playback.audioStudio.route.selected, "auto")
        XCTAssertTrue(drawable(window.contentView) === surface)
        XCTAssertTrue(playback.transport.playing)
    }

    private func startVideo() throws -> (PlaybackModel, NSWindow) {
        let root = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        let playback = PlaybackModel()
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 660, height: 420),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VideoSurfaceView(surface: playback.engine.surface))
        window.orderFront(nil)
        playback.engine.setMuted(true)
        playback.play(MediaItem(url: root.appending(path: "PlaybackFixtures/Extended.mp4"), format: .video))
        return (playback, window)
    }

    func testPCMOutputPeakWithActualLibmpvLimiter() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let input = base.appending(path: "sine.wav")
        try writeTone(to: input)
        let clean = try await pcmPeak(input: input, output: base.appending(path: "neutral.wav"), plan: nil)
        let plan = try XCTUnwrap(AudioDSPPlan.make(AudioEnhancements(), volume: 200))
        let boosted = try await pcmPeak(input: input, output: base.appending(path: "boosted.wav"), plan: plan)
        print("FRAMEFLOW STUDIO PCM neutral peak=\(clean.peak) samples at full scale=\(clean.fullScale) boosted peak=\(boosted.peak) samples at full scale=\(boosted.fullScale) samples=\(boosted.count)")
        XCTAssertEqual(clean.peak, 0.7, accuracy: 0.015)
        XCTAssertEqual(boosted.peak, 0.89, accuracy: 0.015)
        XCTAssertEqual(clean.fullScale, 0)
        XCTAssertEqual(boosted.fullScale, 0)
        XCTAssertGreaterThan(boosted.count, 30_000)
    }

    func testSyntheticMusicAndSpeechProcessing() async throws {
        let root = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appending(path: "PlaybackFixtures")
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let presets = StudioPreset.builtIn
        let music = try XCTUnwrap(presets.first { $0.id == "music" })
        let musicResult = try await pcmPeak(input: root.appending(path: "StudioMusic.wav"),
                                            output: base.appending(path: "music.wav"),
                                            plan: AudioDSPPlan.make(music.settings, volume: 100))
        XCTAssertGreaterThan(musicResult.peak, 0.05)
        XCTAssertEqual(musicResult.fullScale, 0)
        print("FRAMEFLOW STUDIO synthetic music peak=\(musicResult.peak) frames=\(musicResult.count)")

        let speech = root.appending(path: "StudioSpeech.aiff")
        guard FileManager.default.fileExists(atPath: speech.path) else {
            print("FRAMEFLOW STUDIO optional speech fixture unavailable")
            return
        }
        var voice = try XCTUnwrap(presets.first { $0.id == "voice" }).settings
        voice.normalization = true
        let speechResult = try await pcmPeak(input: speech, output: base.appending(path: "voice.wav"),
                                             plan: AudioDSPPlan.make(voice, volume: 100))
        XCTAssertGreaterThan(speechResult.peak, 0.02)
        XCTAssertEqual(speechResult.fullScale, 0)
        print("FRAMEFLOW STUDIO synthetic speech peak=\(speechResult.peak) frames=\(speechResult.count)")
    }

    private func writeTone(to url: URL) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000))
        buffer.frameLength = 48_000
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<Int(buffer.frameLength) {
            samples[index] = Float(0.7 * sin(Double(index) * 2 * .pi * 1000 / 48_000))
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    private func pcmPeak(input: URL, output: URL, plan: AudioDSPPlan?) async throws -> (peak: Float, fullScale: Int, count: Int) {
        try await Task.detached(priority: .userInitiated) {
            let handle = try XCTUnwrap(mpv_create())
            do {
                for (name, value) in [("config", "no"), ("ao", "pcm"), ("ao-pcm-file", output.path),
                                      ("video", "no"), ("audio-format", "s16"), ("load-scripts", "no")] {
                    try MPVFailure.check(mpv_set_option_string(handle, name, value))
                }
                if let plan { try MPVFailure.check(mpv_set_option_string(handle, "af", plan.filter)) }
                try MPVFailure.check(mpv_initialize(handle))
                let args = ["loadfile", input.path]
                let strings = args.map { strdup($0) }
                defer { for pointer in strings { free(pointer) } }
                var argv = strings.map { $0.map { UnsafePointer($0) } }
                argv.append(nil)
                try MPVFailure.check(mpv_command(handle, &argv))
                let deadline = ContinuousClock.now + .seconds(6)
                var ended = false
                while ContinuousClock.now < deadline {
                    if mpv_wait_event(handle, 0.1)?.pointee.event_id == MPV_EVENT_END_FILE {
                        ended = true
                        break
                    }
                }
                XCTAssertTrue(ended)
            } catch {
                mpv_terminate_destroy(handle)
                throw error
            }
            mpv_terminate_destroy(handle)
            let file = try AVAudioFile(forReading: output, commonFormat: .pcmFormatFloat32, interleaved: false)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length)))
            try file.read(into: buffer)
            let channel = try XCTUnwrap(buffer.floatChannelData?[0])
            let count = Int(buffer.frameLength)
            var peak: Float = 0
            var fullScale = 0
            for index in 0..<count {
                let sample = abs(channel[index])
                peak = max(peak, sample)
                if sample >= 0.9999 { fullScale += 1 }
            }
            return (peak, fullScale, count)
        }.value
    }

    private func waitForGraph(_ engine: MPVPlaybackEngine, active: Bool) async throws -> PlaybackDiagnostics {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            let report = await engine.diagnostics()
            if (report.audioFilter?.contains("frameflow-studio") == true) == active { return report }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The Studio graph did not reach the requested state.")
        throw MPVFailure("The Studio graph did not reach the requested state.")
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Audio state did not converge.", file: file, line: line)
                throw MPVFailure("Audio state did not converge.")
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    private func drawable(_ view: NSView?) -> VideoDrawableView? {
        if let view = view as? VideoDrawableView { return view }
        for child in view?.subviews ?? [] {
            if let found = drawable(child) { return found }
        }
        return nil
    }

    private func processCPU() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
}
