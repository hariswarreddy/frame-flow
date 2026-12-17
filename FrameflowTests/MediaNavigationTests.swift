import AppKit
import SwiftUI
import XCTest
@testable import Frameflow

@MainActor
final class MediaNavigationTests: XCTestCase {
    func testTimelineGeometryAndShortcutBindings() {
        XCTAssertEqual(TimelineMapping.timestamp(x: 7, width: 216, duration: 40), 0)
        XCTAssertEqual(TimelineMapping.timestamp(x: 108, width: 216, duration: 40), 20)
        XCTAssertEqual(TimelineMapping.timestamp(x: 500, width: 216, duration: 40), 40)
        XCTAssertNil(TimelineMapping.timestamp(x: 0, width: 14, duration: 40))
        XCTAssertNil(TimelineMapping.timestamp(x: .nan, width: 216, duration: 40))
        XCTAssertEqual(TimelineMapping.bucket(4.72, duration: 40), 4.75)

        XCTAssertEqual(ShortcutCatalog.action(key: .init("k"), modifiers: []), .togglePlayback)
        XCTAssertEqual(ShortcutCatalog.action(key: .left, modifiers: .shift), .seek(-30))
        XCTAssertEqual(ShortcutCatalog.action(key: .right, modifiers: .option), .seek(60))
        XCTAssertEqual(ShortcutCatalog.action(key: .right, modifiers: .command), .navigate(1))
        XCTAssertEqual(ShortcutCatalog.action(key: .init("9"), modifiers: []), .seekFraction(0.9))
        XCTAssertEqual(ShortcutCatalog.action(key: .init("a"), modifiers: .shift), .audioPicker)
        XCTAssertEqual(ShortcutCatalog.action(key: .init("c"), modifiers: .shift), .subtitles(true))
        XCTAssertEqual(ShortcutCatalog.action(key: .init("["), modifiers: .shift), .rate(-0.25))
        XCTAssertNil(ShortcutCatalog.action(key: .init("o"), modifiers: .command))
        XCTAssertNil(ShortcutCatalog.action(key: .init("m"), modifiers: [.command, .option]))
        XCTAssertFalse(PlayerAction.togglePlayback.repeats)
        XCTAssertTrue(PlayerAction.seek(10).repeats)
        XCTAssertEqual(Set(ShortcutCatalog.entries.map(\.id)).count, ShortcutCatalog.entries.count)
    }

    func testFFmpegFramesCacheAndModificationInvalidation() async throws {
        let sandbox = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let cache = sandbox.appendingPathComponent("Cache")
        let path = sandbox.appendingPathComponent("Video.mp4")
        try FileManager.default.copyItem(at: fixture("Video.mp4"), to: path)
        let item = MediaItem(url: path, format: .video)
        let extractor = ThumbnailService(root: cache)
        let firstResult = try await extractor.request(item, at: 0.2, priority: .hover)
        let secondResult = try await extractor.request(item, at: 3.5, priority: .hover)
        let first = try XCTUnwrap(firstResult?.image)
        let second = try XCTUnwrap(secondResult?.image)
        XCTAssertEqual(first.width, 448)
        XCTAssertEqual(first.height, 252)
        XCTAssertNotEqual(first.dataProvider?.data as Data?, second.dataProvider?.data as Data?)
        _ = try await extractor.request(item, at: 0.2, priority: .hover)
        let memory = await extractor.statistics()
        XCTAssertEqual(memory.extractions, 2)
        XCTAssertEqual(memory.memoryHits, 1)

        let fresh = ThumbnailService(root: cache, memoryLimit: 0)
        let cached = try await fresh.request(item, at: 0.2, priority: .hover)
        XCTAssertNotNil(cached?.image)
        let reused = await fresh.statistics()
        XCTAssertEqual(reused.diskHits, 1)
        XCTAssertEqual(reused.extractions, 0)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_001)], ofItemAtPath: path.path)
        let invalidated = try await fresh.request(item, at: 0.2, priority: .hover)
        XCTAssertNotNil(invalidated?.image)
        let refreshed = await fresh.statistics()
        XCTAssertEqual(refreshed.extractions, 1)

        let mkv = MediaItem(url: try fixture("Tracks.mkv"), format: .video)
        let mkvResult = try await fresh.request(mkv, at: 1.75, priority: .hover)
        XCTAssertNotNil(mkvResult?.image)
        XCTAssertGreaterThan(mkvResult?.duration ?? 0, 3.5)
        let final = await fresh.statistics()
        print("FRAMEFLOW P4 decoder fresh MP4/MKV extraction seconds=\(final.extractionSeconds), runs=\(final.extractions)")
        let bounded = ThumbnailService(root: cache, memoryLimit: 0, diskLimit: 5_000)
        _ = try await bounded.request(mkv, at: 2.2, priority: .hover)
        let sizes = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.fileSizeKey])
            .compactMap { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
        XCTAssertLessThanOrEqual(sizes.reduce(0, +), 5_000)
        await fresh.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
    }

    func testObsoleteHoverCancelsAndOnlyNewestMediaPublishes() async throws {
        let service = ThumbnailService(root: nil)
        let preview = TimelinePreview(service: service)
        let mp4 = MediaItem(url: try fixture("Video.mp4"), format: .video)
        let mkv = MediaItem(url: try fixture("Tracks.mkv"), format: .video)
        for x in 1...40 {
            preview.hover(CGPoint(x: x, y: 100), item: mp4, timestamp: Double(x) / 7, duration: 8)
        }
        preview.hover(CGPoint(x: 140, y: 100), item: mkv, timestamp: 1.6, duration: 4)
        try await wait { preview.frame?.time == 1.5 }
        let result = await service.statistics()
        XCTAssertEqual(result.extractions, 1)
        preview.hover(CGPoint(x: 160, y: 100), item: mkv, timestamp: 2.1, duration: 4)
        XCTAssertNil(preview.frame)
        try await wait { preview.frame?.time == 2 }
        preview.hover(CGPoint(x: 160, y: 100), item: mp4, timestamp: 7, duration: 8)
        preview.hide()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNil(preview.frame)
        XCTAssertNil(preview.point)
    }

    func testHistoryShowsHoursAsHoursAndSeparatesElapsedFromRemaining() {
        let item = MediaItem(url: URL(fileURLWithPath: "/tmp/example.mp4"), format: .video)
        var entry = HistoryEntry(url: item.url, format: item.format.rawValue, position: 3661, duration: 7322,
                                 opened: Date(timeIntervalSince1970: 1_700_000_000), completed: false)
        XCTAssertEqual(Duration.seconds(entry.position).formatted(.time(pattern: .minuteSecond)), "61:01")
        XCTAssertEqual(MediaTime.label(entry.position), "1:01:01")
        XCTAssertEqual(MediaTime.label(entry.duration ?? 0), "2:02:02")
        XCTAssertEqual(entry.playbackDetail, "At 1:01:01 · 1:01:01 left")
        XCTAssertEqual(entry.resumePosition, 3661)
        entry.duration = nil
        XCTAssertEqual(entry.playbackDetail, "At 1:01:01")
    }

    func testDirectOpenRecommendsLargeFolderAndFiltersByFilename() async throws {
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in (1...1400).reversed() {
            try Data().write(to: folder.appendingPathComponent("Clip \(index).mkv"))
        }
        for name in ["Song 2.mp3", "Notes.txt", ".Hidden.mkv"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let library = LibraryModel()
        let direct = folder.appendingPathComponent("Clip 2.mkv")
        var opened: MediaItem?
        let start = ContinuousClock.now
        library.load([direct], includeHidden: false) { opened = $0 }
        try await wait { library.queue.count == 1401 }
        print("FRAMEFLOW P4 1401-item queue elapsed=\(start.duration(to: .now))")
        XCTAssertEqual(opened?.name, "Clip 2.mkv")
        XCTAssertEqual(library.queue.prefix(3).map(\.name), ["Clip 1.mkv", "Clip 2.mkv", "Clip 3.mkv"])
        library.search = "CLIP 10"
        library.filter = .video
        XCTAssertEqual(library.visibleQueue.first?.name, "Clip 10.mkv")
        library.filter = .music
        XCTAssertTrue(library.visibleQueue.isEmpty)
        library.search = ""
        XCTAssertEqual(library.visibleQueue.map(\.name), ["Song 2.mp3"])
        library.filter = .all
        library.repeatMode = .one
        XCTAssertEqual(library.nextAfterCompletion(opened), opened)
        library.repeatMode = .all
        XCTAssertEqual(library.neighbor(of: library.queue.last, offset: 1)?.name, "Clip 1.mkv")
    }

    func testPersistentHistoryResumesThroughLibmpvAndHandlesMissingMedia() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stored = directory.appendingPathComponent("history.json")
        let path = directory.appendingPathComponent("Resume.mp4")
        try FileManager.default.copyItem(at: fixture("Extended.mp4"), to: path)
        let item = MediaItem(url: path, format: .video)
        let history = PlaybackHistory(store: HistoryStore(file: stored))
        await history.waitUntilReady()
        var record = HistoryEntry.record(item, at: Date())
        record.position = 12
        record.duration = 40
        history.save(record)
        history.flush()

        let reopened = PlaybackHistory(store: HistoryStore(file: stored))
        await reopened.waitUntilReady()
        XCTAssertEqual(reopened.entry(for: path)?.resumePosition, 12)
        XCTAssertEqual(reopened.entries.first?.resolve()?.id, item.id)
        let suite = "Frameflow.HistoryTest.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.defaultSpeed = 1.5
        let playback = PlaybackModel(history: reopened, settings: settings)
        let window = mount(playback)
        defer { window.close(); playback.engine.shutdown() }
        playback.engine.setMuted(true)
        playback.play(item)
        try await wait {
            playback.transport.active && playback.timeline.position > 12.1 && playback.timeline.position < 15
        }
        XCTAssertGreaterThan(playback.timeline.position, 12.1)
        XCTAssertEqual(playback.transport.speed, 1.5)
        settings.resumePlayback = false
        playback.play(item, resume: 12)
        try await wait("disabled resume starts at the beginning") {
            playback.transport.active && playback.timeline.position > 0.08 && playback.timeline.position < 3
        }
        var done = record
        done.completed = true
        XCTAssertNil(done.resumePosition)
        try FileManager.default.removeItem(at: path)
        XCTAssertNil(record.resolve())
        reopened.remove(record.id)
        reopened.flush()
        let reread = await HistoryStore(file: stored).read()
        XCTAssertTrue(reread.isEmpty)
    }

    func testPreviewWorkWhilePlayingAtTwoRatesWithoutRepositioning() async throws {
        let playback = PlaybackModel()
        let window = mount(playback)
        defer { window.close(); playback.engine.shutdown() }
        let item = MediaItem(url: try fixture("Extended.mp4"), format: .video)
        let mkv = MediaItem(url: try fixture("Tracks.mkv"), format: .video)
        let worker = ThumbnailService(root: nil)
        playback.engine.setMuted(true)
        playback.play(item)
        try await wait { playback.transport.playing && playback.timeline.position > 0.3 }
        for rate in [1.5, 2.0] {
            playback.setRate(rate)
            try await wait { playback.transport.speed == rate }
            let before = playback.timeline.position
            let cpu = ProcessInfo.processInfo.systemUptime
            let cpuBefore = processCPU()
            let memoryBefore = residentBytes()
            let first = try await worker.request(item, at: 15 + rate, priority: .hover)
            let second = try await worker.request(mkv, at: rate, priority: .hover)
            XCTAssertNotNil(first?.image)
            XCTAssertNotNil(second?.image)
            let diagnostics = await playback.engine.diagnostics()
            let after = playback.timeline.position
            XCTAssertGreaterThanOrEqual(after, before)
            XCTAssertLessThan(after - before, 4)
            XCTAssertTrue(playback.transport.playing)
            XCTAssertEqual(playback.item?.id, item.id)
            print("FRAMEFLOW P4 concurrent rate=\(rate), wall=\(ProcessInfo.processInfo.systemUptime - cpu) s, processCPU=\(processCPU() - cpuBefore) s, RSS=\(memoryBefore)->\(residentBytes()) bytes, position=\(before)->\(after), drops=\(String(describing: diagnostics.videoDrops))/\(String(describing: diagnostics.decoderDrops))")
        }
        playback.play(mkv)
        try await wait { playback.transport.active && playback.timeline.duration.map { $0 < 5 } == true }
        playback.play(item)
        try await wait { playback.transport.active && playback.timeline.duration.map { $0 > 30 } == true }
    }

    func testPausedFrameStepping() async throws {
        let playback = PlaybackModel()
        let window = mount(playback)
        defer { window.close(); playback.engine.shutdown() }
        let item = MediaItem(url: try fixture("Extended.mp4"), format: .video)
        playback.engine.setMuted(true)
        playback.play(item)
        try await wait("initial playback") { playback.videoVisible && playback.timeline.position > 0.5 }
        playback.engine.setPaused(true)
        try await wait("pause") { playback.transport.status == .paused }
        playback.engine.seek(to: 3)
        try await wait("initial seek") { abs(playback.timeline.position - 3) < 0.05 }
        let prior = playback.timeline.position
        playback.engine.stepFrame(backward: false)
        do {
            try await wait("forward frame after \(prior)") { playback.timeline.position > prior + 0.01 }
        } catch {
            let actual = await playback.engine.diagnostics()
            XCTFail("Forward step report: \(actual), displayed time: \(playback.timeline.position)")
            throw error
        }
        let forward = playback.timeline.position
        playback.engine.stepFrame(backward: true)
        try await wait("backward frame from \(forward)") { playback.timeline.position < forward - 0.01 }
        XCTAssertEqual(playback.transport.status, .paused)
    }

    func testAudioCycleAndExternalSubtitleCommands() async throws {
        let playback = PlaybackModel()
        let window = mount(playback)
        defer { window.close(); playback.engine.shutdown() }
        playback.engine.setMuted(true)
        playback.play(MediaItem(url: try fixture("Tracks.mkv"), format: .video))
        try await wait { playback.videoVisible && playback.transport.audioTrack != nil }
        playback.engine.setPaused(true)
        try await wait { playback.transport.status == .paused }
        let original = playback.transport.audioTrack
        XCTAssertEqual(playback.cycleAudio(), "Alternate")
        try await wait("audio track change") { playback.transport.audioTrack != original }

        let subtitle = try fixture("Dialogue.srt")
        let added = await withCheckedContinuation { continuation in
            playback.engine.loadSubtitle(subtitle) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(added)
        try await wait("subtitle selected") { playback.transport.subtitleTrack != nil }
        playback.engine.adjustSubtitleDelay(by: 0.1)
        playback.engine.adjustSubtitleScale(by: 0.1)
        try await wait("subtitle timing and scale") {
            abs(playback.transport.subtitleDelay - 0.1) < 0.01
                && abs(playback.transport.subtitleScale - 1.1) < 0.01
        }
        XCTAssertEqual(playback.changeSubtitles(cycle: false), "Subtitles Off")
        try await wait("subtitles off") { playback.transport.subtitleTrack == nil }
        XCTAssertNotNil(playback.changeSubtitles(cycle: false))
        try await wait("subtitle selected") { playback.transport.subtitleTrack != nil }
    }

    func testRepeatedSeekAndTemporaryRateThroughShortcutManager() async throws {
        let playback = PlaybackModel()
        let window = mount(playback)
        defer { window.close(); playback.engine.shutdown() }

        let suite = "Frameflow.ShortcutTest.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.seekInterval = 5
        settings.volumeIncrement = 10
        let chrome = PlayerChrome(delay: .milliseconds(50))
        let shortcuts = ShortcutManager(playback: playback, library: LibraryModel(),
                                        chrome: chrome, window: PlayerWindow(), settings: settings)
        func key(_ characters: String, code: UInt16, repeating: Bool = false) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil,
                                          characters: characters, charactersIgnoringModifiers: characters,
                                          isARepeat: repeating, keyCode: code))
        }

        playback.engine.setMuted(true)
        playback.play(MediaItem(url: try fixture("Extended.mp4"), format: .video))
        try await wait { playback.transport.playing && playback.timeline.position > 0.2 }
        playback.setRate(1.35)
        try await wait { playback.transport.speed == 1.35 }
        chrome.setPlaying(true)
        try await wait { !chrome.visible }
        XCTAssertTrue(shortcuts.keyDown(try key("r", code: 15)))
        try await wait { abs(playback.transport.speed - 2.7) < 0.01 }
        XCTAssertFalse(chrome.visible)
        XCTAssertTrue(shortcuts.keyUp(15))
        try await wait { playback.transport.speed == 1.35 }
        XCTAssertFalse(chrome.visible)
        XCTAssertTrue(shortcuts.keyDown(try key("↓", code: 125)))
        try await wait { playback.transport.volume == 90 }
        XCTAssertEqual(chrome.feedback, "Volume 90%")
        XCTAssertFalse(chrome.visible)

        XCTAssertTrue(shortcuts.keyDown(try key("k", code: 40)))
        try await wait { playback.transport.status == .paused }
        XCTAssertTrue(shortcuts.keyDown(try key("k", code: 40, repeating: true)))
        XCTAssertEqual(playback.transport.status, .paused)
        let origin = playback.timeline.position
        let arrow = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        XCTAssertTrue(shortcuts.keyDown(try key(arrow, code: 124)))
        XCTAssertTrue(shortcuts.keyDown(try key(arrow, code: 124, repeating: true)))
        XCTAssertTrue(shortcuts.keyDown(try key(arrow, code: 124, repeating: true)))
        try await wait("three accumulated 5-second seeks") { playback.timeline.position >= origin + 14.5 }
        XCTAssertEqual(playback.transport.status, .paused)
    }

    private func processCPU() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    private func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.resident_size : 0
    }

    private func mount(_ playback: PlaybackModel) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 70, y: 70, width: 700, height: 460),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VideoSurfaceView(surface: playback.engine.surface))
        window.orderFront(nil)
        return window
    }

    private func fixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appending(path: "PlaybackFixtures/\(name)"))
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func wait(_ description: String = "navigation state", _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard .now < deadline else { throw MPVFailure("Timed out waiting for \(description).") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
