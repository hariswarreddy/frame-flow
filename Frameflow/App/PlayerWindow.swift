import AppKit
import SwiftUI

@MainActor
final class PlayerWindow {
    weak var window: NSWindow?
    weak var playbackResponder: NSView?

    var isPointerEvent: Bool {
        guard let event = NSApp.currentEvent, event.window === window else { return false }
        return [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type)
    }

    func restorePlaybackFocus(chrome: PlayerChrome) {
        guard let window, let playbackResponder else { return }
        Task { @MainActor [weak window, weak playbackResponder] in
            guard let window, let playbackResponder, playbackResponder.window === window,
                  window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
                  chrome.allowsPlaybackFocus, !NSWorkspace.shared.isVoiceOverEnabled,
                  !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField)
            else { return }
            window.makeFirstResponder(playbackResponder)
        }
    }
    private var transitioning = false

    func toggleFullscreen() {
        guard !transitioning else { return }
        window?.toggleFullScreen(nil)
    }

    func setTransitioning(_ value: Bool) { transitioning = value }
}

struct PlayerWindowBridge: NSViewRepresentable {
    let window: PlayerWindow
    let chrome: PlayerChrome
    let playback: PlaybackModel
    let library: LibraryModel
    let settings: AppSettings
    let hideCursor: Bool

    func makeNSView(context: Context) -> WindowEventView {
        WindowEventView(playerWindow: window, chrome: chrome, playback: playback, library: library, settings: settings)
    }

    func updateNSView(_ view: WindowEventView, context: Context) { view.updateCursor(hidden: hideCursor) }

    static func dismantleNSView(_ view: WindowEventView, coordinator: ()) {
        view.disconnect()
    }
}

final class WindowEventView: NSView {
    private let playerWindow: PlayerWindow
    private let chrome: PlayerChrome
    private let playback: PlaybackModel
    private weak var observedWindow: NSWindow?
    private var monitor: Any?
    private var notifications: [NSObjectProtocol] = []
    private let shortcuts: ShortcutManager
    private var menuDepth = 0
    private var acceptedMouseMoves = false
    private var cursorHidden = false
    private var tracking: NSTrackingArea?
    private var lastPointer: CGPoint?

    init(playerWindow: PlayerWindow, chrome: PlayerChrome, playback: PlaybackModel, library: LibraryModel, settings: AppSettings) {
        self.playerWindow = playerWindow
        self.chrome = chrome
        self.playback = playback
        shortcuts = ShortcutManager(playback: playback, library: library, chrome: chrome, window: playerWindow, settings: settings)
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        disconnect()
        guard let window else { return }
        observedWindow = window
        playerWindow.window = window
        playerWindow.playbackResponder = self
        playback.setPlaybackWindowOpen(true)
        acceptedMouseMoves = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        lastPointer = window.mouseLocationOutsideOfEventStream

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] event in
            guard let self else { return event }
            return self.route(event)
        }

        listen(NSWindow.willEnterFullScreenNotification, on: window) {
            $0.shortcuts.releaseHold()
            $0.updateCursor(hidden: false)
            $0.playerWindow.setTransitioning(true)
        }
        listen(NSWindow.willExitFullScreenNotification, on: window) {
            $0.shortcuts.releaseHold()
            $0.updateCursor(hidden: false)
            $0.playerWindow.setTransitioning(true)
        }
        listen(NSWindow.didEnterFullScreenNotification, on: window) { $0.didChangeFullscreen(true) }
        listen(NSWindow.didExitFullScreenNotification, on: window) { $0.didChangeFullscreen(false) }
        listen(NSWindow.willCloseNotification, on: window) {
            $0.playback.setPlaybackWindowOpen(false)
        }
        listen(NSWindow.didBecomeKeyNotification, on: window) {
            $0.playback.setPlaybackWindowOpen(true)
            $0.lastPointer = $0.observedWindow?.mouseLocationOutsideOfEventStream
        }
        listen(NSWindow.didResignKeyNotification, on: window) {
            $0.shortcuts.releaseHold()
            $0.updateCursor(hidden: false)
            $0.lastPointer = nil
        }
        listen(NSMenu.didBeginTrackingNotification, on: nil) {
            $0.menuDepth += 1
            $0.shortcuts.releaseHold()
            $0.chrome.set(.menu, active: true)
        }
        listen(NSMenu.didEndTrackingNotification, on: nil) {
            $0.menuDepth = max(0, $0.menuDepth - 1)
            $0.chrome.set(.menu, active: $0.menuDepth > 0)
        }
        didChangeFullscreen(window.styleMask.contains(.fullScreen))
    }

    func disconnect() {
        shortcuts.releaseHold()
        updateCursor(hidden: false)
        lastPointer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        self.monitor = nil
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        notifications.removeAll()
        observedWindow?.acceptsMouseMovedEvents = acceptedMouseMoves
        if let observedWindow, playerWindow.window === observedWindow {
            playback.setPlaybackWindowOpen(false)
            playerWindow.window = nil
            playerWindow.playbackResponder = nil
        }
        observedWindow = nil
        menuDepth = 0
        chrome.set(.menu, active: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseExited(with event: NSEvent) {
        updateCursor(hidden: false)
        lastPointer = nil
    }

    func updateCursor(hidden: Bool) {
        let containsPointer = observedWindow.map {
            bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) && $0.isKeyWindow
        } ?? false
        let shouldHide = hidden && containsPointer
        guard shouldHide != cursorHidden else { return }
        cursorHidden = shouldHide
        if shouldHide { NSCursor.hide() }
        else { NSCursor.unhide() }
    }

    private func listen(
        _ name: Notification.Name, on object: NSWindow?, action: @escaping @MainActor (WindowEventView) -> Void
    ) {
        let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        notifications.append(token)
    }

    private func didChangeFullscreen(_ value: Bool) {
        playerWindow.setTransitioning(false)
        chrome.setFullscreen(value)
    }

    private func route(_ event: NSEvent) -> NSEvent? {
        if event.type == .keyUp, shortcuts.keyUp(event.keyCode) { return nil }

        guard let window = observedWindow else { return event }

        if event.type == .keyDown, event.keyCode == 53, chrome.popover != nil,
           event.window === window || event.window?.parent === window {
            chrome.popover = nil
            return nil
        }

        guard event.window === window, window.isKeyWindow else { return event }
        if event.type != .keyDown {
            guard event.type != .keyUp else { return event }
            let point = event.locationInWindow
            if event.type != .mouseMoved || point != lastPointer {
                lastPointer = point
                updateCursor(hidden: false)
                chrome.reveal()
            }
            return event
        }

        guard event.type == .keyDown, playback.item != nil, !chrome.capturesKeys,
              window.attachedSheet == nil, NSApp.modalWindow == nil,
              !(window.firstResponder is NSTextView), !(window.firstResponder is NSControl),
              !NSWorkspace.shared.isVoiceOverEnabled else {
            return event
        }

        return shortcuts.keyDown(event) ? nil : event
    }
}
