import AppKit
import SwiftUI
import XCTest
@testable import Frameflow

@MainActor
final class PlayerExperienceTests: XCTestCase {
    func testControlTimeoutAndInteractionPins() async throws {
        let chrome = PlayerChrome(delay: .milliseconds(80))
        chrome.setPlayingVideo(true)
        try await wait { !chrome.visible }

        for pin in [PlayerChrome.Interaction.hover, .timeline, .volume, .focus, .accessibility, .menu] {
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
        chrome.setPlayingVideo(false)
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertTrue(chrome.visible)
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
        try await wait(timeout: .seconds(5)) { chrome.fullscreen }
        XCTAssertTrue(window.styleMask.contains(.fullScreen))
        XCTAssertTrue(findDrawable(in: window.contentView) === drawable)
        playerWindow.toggleFullscreen()
        try await wait(timeout: .seconds(5)) { !chrome.fullscreen }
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
        timeout: Duration = .seconds(3), for predicate: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw MPVFailure("Timed out waiting for player state.") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
