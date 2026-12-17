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
