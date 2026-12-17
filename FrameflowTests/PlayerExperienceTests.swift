import AppKit
import SwiftUI
import XCTest
@testable import Frameflow

@MainActor
final class PlayerExperienceTests: XCTestCase {
    func testControlTimeoutAndInteractionPins() async throws {
        let chrome = PlayerChrome(delay: .milliseconds(80))
        chrome.setPlaying(true)
        try await wait { !chrome.visible }

        for pin in [PlayerChrome.Interaction.timeline, .volume, .focus, .accessibility, .menu] {
            chrome.set(pin, active: true)
            try await Task.sleep(for: .milliseconds(110))
            XCTAssertTrue(chrome.visible)
            chrome.set(pin, active: false)
            try await wait { !chrome.visible }
        }

        chrome.popover = .rate
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertTrue(chrome.visible)
        XCTAssertTrue(chrome.capturesKeys)
        chrome.popover = nil
        try await wait { !chrome.visible }

        chrome.reveal()
        XCTAssertTrue(chrome.visible)
        try await wait { !chrome.visible }
        XCTAssertTrue(chrome.shouldHideCursor)
        chrome.configure(delay: .milliseconds(80), hidesCursor: false)
        XCTAssertFalse(chrome.shouldHideCursor)
        XCTAssertFalse(chrome.visible)
        chrome.configure(delay: nil, hidesCursor: true)
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertTrue(chrome.visible)
        chrome.configure(delay: .milliseconds(80), hidesCursor: true)
        try await wait { !chrome.visible }
        chrome.setPlaying(false)
        XCTAssertTrue(chrome.visible)
        XCTAssertFalse(chrome.shouldHideCursor)
    }

    func testPlaybackAndShortcutPreferencesPersistAndRejectConflicts() throws {
        let suite = "Frameflow.Settings.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.controlTimeout, .five)
        XCTAssertTrue(settings.resumePlayback)
        settings.controlTimeout = .never
        settings.hideCursor = false
        settings.resumePlayback = false
        settings.defaultSpeed = 1.5
        settings.volumeIncrement = 2
        settings.seekInterval = 15
        let library = LibraryModel(settings: settings)
        library.autoplay = true
        XCTAssertTrue(settings.autoplay)

        let mute = try XCTUnwrap(ShortcutCatalog.entries.first { $0.action == .mute })
        let nativeQueue = try XCTUnwrap(ShortcutCatalog.entries.first { $0.action == .queue })
        let alternate = ShortcutChord(key: .init("e"), modifiers: [])
        XCTAssertNotNil(settings.shortcuts.assign(ShortcutChord(key: .init("k"), modifiers: []), to: mute))
        XCTAssertNotNil(settings.shortcuts.assign(ShortcutChord(key: .init("q"), modifiers: .command), to: mute))
        XCTAssertNil(settings.shortcuts.assign(alternate, to: mute))
        let queue = ShortcutChord(key: .init("b"), modifiers: [.command, .shift, .option])
        XCTAssertNil(settings.shortcuts.assign(queue, to: nativeQueue))

        let restored = AppSettings(defaults: defaults)
        XCTAssertEqual(restored.controlTimeout, .never)
        XCTAssertFalse(restored.hideCursor)
        XCTAssertFalse(restored.resumePlayback)
        XCTAssertEqual(restored.defaultSpeed, 1.5)
        XCTAssertEqual(restored.seekAmount(-10), -15)
        XCTAssertEqual(restored.seekAmount(30), 30)
        XCTAssertEqual(restored.volumeIncrement, 2)
        XCTAssertTrue(restored.autoplay)
        XCTAssertEqual(restored.shortcuts.action(for: alternate), .mute)
        XCTAssertEqual(restored.shortcuts.binding(for: .queue)?.chord, queue)
        XCTAssertNil(restored.shortcuts.assign(mute.chord, to: mute))
        XCTAssertNil(restored.shortcuts.action(for: alternate))
        restored.shortcuts.restoreAll()
        XCTAssertEqual(AppSettings(defaults: defaults).shortcuts.binding(for: .queue)?.chord, nativeQueue.chord)
    }

    func testResizablePlayerKeepsItsDrawableAndPlaybackThroughFullscreen() async throws {
        let playback = PlaybackModel()
        let library = LibraryModel()
        let chrome = PlayerChrome(delay: .milliseconds(110))
        let playerWindow = PlayerWindow()
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL?
            .appendingPathComponent("PlaybackFixtures", isDirectory: true))
        let window = NSWindow(
            contentRect: NSRect(x: 90, y: 110, width: 900, height: 570),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.title = "Frameflow Experience Test"
        window.contentView = NSHostingView(
            rootView: LibraryView(model: library, playback: playback, settings: AppSettings(),
                                  chrome: chrome, playerWindow: playerWindow).preferredColorScheme(.dark)
        )
        window.makeKeyAndOrderFront(nil)
        defer {
            window.close()
            playback.engine.shutdown()
        }

        playback.engine.setMuted(true)
        let clip = fixtures.appendingPathComponent("Extended.mp4")
        library.load([fixtures, clip], includeHidden: false, openFile: playback.play)
        try await wait { playback.videoVisible && playback.timeline.position > 0.25 }
        let drawable = try XCTUnwrap(findDrawable(in: window.contentView))
        let before = await playback.engine.diagnostics()
        let originalPosition = playback.timeline.position

        for size in [NSSize(width: 680, height: 460), NSSize(width: 1040, height: 640)] {
            window.setContentSize(size)
            chrome.queueVisible.toggle()
            chrome.reveal()
            try await wait { !chrome.visible }
            XCTAssertTrue(findDrawable(in: window.contentView) === drawable)
        }

        chrome.queueVisible = true
        playerWindow.toggleFullscreen()
        try await wait("fullscreen entry", timeout: .seconds(12)) { chrome.fullscreen }
        XCTAssertTrue(window.styleMask.contains(.fullScreen))
        XCTAssertTrue(findDrawable(in: window.contentView) === drawable)
        playerWindow.toggleFullscreen()
        try await wait("fullscreen exit", timeout: .seconds(12)) { !chrome.fullscreen }
        XCTAssertFalse(window.styleMask.contains(.fullScreen))
        XCTAssertTrue(findDrawable(in: window.contentView) === drawable)
        XCTAssertEqual(playback.item?.name, "Extended.mp4")
        XCTAssertGreaterThan(playback.timeline.position, originalPosition)
        XCTAssertTrue(playback.transport.playing)

        playback.setRate(1.35)
        try await wait { playback.transport.speed == 1.35 }
        XCTAssertTrue(playback.beginRateHold())
        try await wait { abs(playback.transport.speed - 2.7) < 0.001 }
        playback.endRateHold()
        try await wait { playback.transport.speed == 1.35 }
        playback.engine.setPaused(true)
        try await wait { playback.transport.status == .paused }
        playback.engine.seek(to: 3)
        try await wait { abs(playback.timeline.position - 3) < 0.2 }
        XCTAssertTrue(chrome.visible)
        XCTAssertTrue(findDrawable(in: window.contentView) === drawable)

        let after = await playback.engine.diagnostics()
        XCTAssertGreaterThan(after.presentedFrames, before.presentedFrames)
        print("FRAMEFLOW UI position=\(originalPosition)..\(playback.timeline.position) before=\(before) after=\(after)")
    }

    func testDisplayPowerAssertionFollowsVideoLifecycle() async throws {
        let suite = "Frameflow.Power.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.keepDisplayAwake)
        let playback = PlaybackModel(settings: settings)
        let chrome = PlayerChrome(delay: nil)
        let playerWindow = PlayerWindow()
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 800, height: 560),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LibraryView(model: LibraryModel(settings: settings),
            playback: playback, settings: settings, chrome: chrome, playerWindow: playerWindow))
        window.makeKeyAndOrderFront(nil)
        defer {
            playback.releasePowerForTermination()
            window.close()
            playback.engine.shutdown()
        }
        playback.engine.setMuted(true)

        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL?.appendingPathComponent("PlaybackFixtures"))
        let video = MediaItem(url: fixtures.appendingPathComponent("Extended.mp4"), format: .video)
        let audio = MediaItem(url: fixtures.appendingPathComponent("Audio.wav"), format: .audio)
        let invalid = MediaItem(url: fixtures.appendingPathComponent("Invalid.mp4"), format: .video)

        XCTAssertEqual(try displayAssertions().count, 0)
        playback.play(video)
        try await wait("video playback") { playback.videoVisible && playback.transport.playing && playback.timeline.position > 0.1 }
        let playing = try displayAssertions()
        XCTAssertEqual(playing.count, 1)
        print("FRAMEFLOW POWER playing: \(playing.joined())")

        playerWindow.toggleFullscreen()
        try await wait("fullscreen entry", timeout: .seconds(12)) { chrome.fullscreen }
        XCTAssertTrue(playback.transport.playing)
        XCTAssertEqual(try displayAssertions().count, 1)

        playback.togglePlayback()
        try await wait("video pause") { playback.transport.status == .paused }
        let paused = try displayAssertions()
        XCTAssertTrue(paused.isEmpty)
        print("FRAMEFLOW POWER paused: \(paused.count) display assertions")

        playerWindow.toggleFullscreen()
        try await wait("fullscreen exit", timeout: .seconds(12)) { !chrome.fullscreen }
        playback.togglePlayback()
        try await wait("video resume") { playback.transport.playing }
        XCTAssertEqual(try displayAssertions().count, 1)

        settings.keepDisplayAwake = false
        try await waitForDisplayAssertionCount(0)
        XCTAssertFalse(AppSettings(defaults: defaults).keepDisplayAwake)
        settings.keepDisplayAwake = true
        try await waitForDisplayAssertionCount(1)

        playback.play(audio)
        XCTAssertEqual(try displayAssertions().count, 0)
        try await wait("audio-only playback") { playback.item?.id == audio.id && playback.transport.playing }
        XCTAssertEqual(try displayAssertions().count, 0)

        playback.play(video)
        try await wait("video restart") { playback.videoVisible && playback.transport.playing }
        XCTAssertEqual(try displayAssertions().count, 1)
        playback.stop()
        try await wait("stop") { playback.transport.status == .stopped }
        XCTAssertEqual(try displayAssertions().count, 0)

        playback.play(video)
        try await wait("loaded video duration") { playback.transport.playing && playback.timeline.duration != nil }
        playback.engine.seek(to: try XCTUnwrap(playback.timeline.duration) - 0.25)
        try await wait("video completion") { playback.transport.status == .ended }
        XCTAssertEqual(try displayAssertions().count, 0)

        playback.play(video)
        try await wait("playing before invalid media") { playback.videoVisible && playback.transport.playing }
        XCTAssertEqual(try displayAssertions().count, 1)
        playback.play(invalid)
        try await wait("invalid media failure") {
            if case .failed = playback.transport.status { return true }
            return false
        }
        XCTAssertEqual(try displayAssertions().count, 0)

        playback.play(video)
        try await wait("playing before closing") { playback.videoVisible && playback.transport.playing }
        XCTAssertEqual(try displayAssertions().count, 1)
        window.close()
        XCTAssertEqual(try displayAssertions().count, 0)

        window.makeKeyAndOrderFront(nil)
        try await waitForDisplayAssertionCount(1)
        playback.releasePowerForTermination()
        XCTAssertEqual(try displayAssertions().count, 0)
        playback.refreshPowerAssertion()
        XCTAssertEqual(try displayAssertions().count, 0)
    }

    private func waitForDisplayAssertionCount(_ count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while try displayAssertions().count != count {
            guard ContinuousClock.now < deadline else {
                throw MPVFailure("Timed out waiting for \(count) Frameflow display assertions.")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func displayAssertions() throws -> [String] {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "assertions"]
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw MPVFailure("pmset could not read power assertions.") }
        let owner = "pid \(ProcessInfo.processInfo.processIdentifier)("
        return String(decoding: data, as: UTF8.self).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix(owner) && $0.contains("PreventUserIdleDisplaySleep") &&
                      $0.contains(PlaybackPowerManager.assertionName) }
    }

    private func findDrawable(in view: NSView?) -> VideoDrawableView? {
        if let drawable = view as? VideoDrawableView { return drawable }
        return view?.subviews.lazy.compactMap { self.findDrawable(in: $0) }.first
    }

    private func wait(
        _ description: String = "player state", timeout: Duration = .seconds(3), for predicate: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw MPVFailure("Timed out waiting for \(description).") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
