import AppKit
import SwiftUI

@MainActor
final class PlayerWindow {
    weak var window: NSWindow?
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

    func makeNSView(context: Context) -> WindowEventView {
        WindowEventView(playerWindow: window, chrome: chrome, playback: playback)
    }

    func updateNSView(_ view: WindowEventView, context: Context) {}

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
    private var heldRateKey: UInt16?
    private var menuDepth = 0
    private var acceptedMouseMoves = false

    init(playerWindow: PlayerWindow, chrome: PlayerChrome, playback: PlaybackModel) {
        self.playerWindow = playerWindow
        self.chrome = chrome
        self.playback = playback
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        disconnect()
        guard let window else { return }
        observedWindow = window
        playerWindow.window = window
        acceptedMouseMoves = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .mouseMoved, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.route(event)
        }

        listen(NSWindow.willEnterFullScreenNotification, on: window) { $0.playerWindow.setTransitioning(true) }
        listen(NSWindow.willExitFullScreenNotification, on: window) { $0.playerWindow.setTransitioning(true) }
        listen(NSWindow.didEnterFullScreenNotification, on: window) { $0.didChangeFullscreen(true) }
        listen(NSWindow.didExitFullScreenNotification, on: window) { $0.didChangeFullscreen(false) }
        listen(NSWindow.didResignKeyNotification, on: window) { $0.releaseRateKey() }
        listen(NSMenu.didBeginTrackingNotification, on: nil) {
            $0.menuDepth += 1
            $0.releaseRateKey()
            $0.chrome.set(.menu, active: true)
        }
        listen(NSMenu.didEndTrackingNotification, on: nil) {
            $0.menuDepth = max(0, $0.menuDepth - 1)
            $0.chrome.set(.menu, active: $0.menuDepth > 0)
        }
        didChangeFullscreen(window.styleMask.contains(.fullScreen))
    }

    func disconnect() {
        releaseRateKey()
        if let monitor { NSEvent.removeMonitor(monitor) }
        self.monitor = nil
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        notifications.removeAll()
        observedWindow?.acceptsMouseMovedEvents = acceptedMouseMoves
        if playerWindow.window === observedWindow { playerWindow.window = nil }
        observedWindow = nil
        menuDepth = 0
        chrome.set(.menu, active: false)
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
        if event.type == .keyUp, event.keyCode == heldRateKey {
            releaseRateKey()
            return nil
        }

        guard let window = observedWindow else { return event }

        if event.type == .keyDown, event.keyCode == 53, chrome.popover != nil,
           event.window === window || event.window?.parent === window {
            chrome.popover = nil
            return nil
        }

        guard event.window === window, window.isKeyWindow else { return event }
        if event.type == .mouseMoved || event.type == .leftMouseDown {
            chrome.reveal()
            return event
        }

        guard event.type == .keyDown, playback.item != nil, !chrome.capturesKeys,
              window.attachedSheet == nil, NSApp.modalWindow == nil,
              !(window.firstResponder is NSTextView), !(window.firstResponder is NSControl),
              !NSWorkspace.shared.isVoiceOverEnabled,
              event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty else {
            return event
        }

        switch event.keyCode {
        case 49:
            if !event.isARepeat { playback.togglePlayback() }
        case 123: playback.seek(by: -10)
        case 124: playback.seek(by: 10)
        case 125: playback.adjustVolume(by: -5)
        case 126: playback.adjustVolume(by: 5)
        case 53 where chrome.fullscreen:
            if !event.isARepeat { playerWindow.toggleFullscreen() }
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "m":
                if !event.isARepeat { playback.toggleMute() }
            case "f":
                if !event.isARepeat { playerWindow.toggleFullscreen() }
            case "r":
                if event.isARepeat { return heldRateKey == event.keyCode ? nil : event }
                guard playback.beginRateHold() else { return event }
                heldRateKey = event.keyCode
            default:
                return event
            }
        }
        chrome.reveal()
        return nil
    }

    private func releaseRateKey() {
        guard heldRateKey != nil else { return }
        heldRateKey = nil
        playback.endRateHold()
    }
}
