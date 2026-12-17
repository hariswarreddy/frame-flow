import SwiftUI

@main
@MainActor
struct FrameflowApp: App {
    @State private var library: LibraryModel
    @State private var playback: PlaybackModel
    @State private var settings: AppSettings
    @State private var chrome: PlayerChrome
    @State private var playerWindow = PlayerWindow()
    @State private var updates = UpdateChecker()
    @NSApplicationDelegateAdaptor(MediaOpenDelegate.self) private var mediaOpen
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    init() {
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _chrome = State(initialValue: PlayerChrome(delay: settings.controlTimeout.delay, hidesCursor: settings.hideCursor))
        _library = State(initialValue: LibraryModel(settings: settings))
        _playback = State(initialValue: PlaybackModel(history: PlaybackHistory(), audioDefaults: Self.audioDefaults,
                                                       settings: settings))
    }

    var body: some Scene {
        Window("Frameflow", id: "library") {
            LibraryView(model: library, playback: playback, settings: settings, chrome: chrome, playerWindow: playerWindow)
                .preferredColorScheme(.dark)
                .overlay(alignment: .topTrailing) {
                    if let offer = updates.notice, !playback.transport.active, playback.transport.status != .loading {
                        UpdateOfferView(updates: updates, offer: offer)
                            .padding(14)
                            .background(.regularMaterial, in: .rect(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FrameflowTheme.border) }
                            .frame(width: 382)
                            .padding(.top, chrome.fullscreen ? 14 : 52)
                            .padding(.trailing, 16)
                    }
                }
                .task { await updates.check() }
                .onAppear {
                    mediaOpen.connect { urls in
                        openWindow(id: "library")
                        load(urls)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    playback.checkpoint(force: true)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    playback.releasePowerForTermination()
                    playback.checkpoint(force: true)
                    playback.history?.flush()
                    playback.audioStudio.persist()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 680)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    updates.showUpdatesSettings = true
                    openSettings()
                    Task { await updates.check(manually: true) }
                }
            }
            CommandGroup(replacing: .newItem) {
                menu(.openFile) { open(.files) }
                menu(.openFolder) { open(.folder) }
            }
            CommandMenu("Playback") {
                Button("Play or Pause", action: playback.togglePlayback).disabled(playback.item == nil)
                Button("Previous Media") { navigate(-1) }
                    .disabled(library.neighbor(of: playback.item, offset: -1) == nil)
                Button("Next Media") { navigate(1) }
                    .disabled(library.neighbor(of: playback.item, offset: 1) == nil)
                Divider()
                menu(.externalSubtitle, action: subtitle).disabled(!playback.transport.active)
                menu(.audioStudio) { openWindow(id: "audio-studio") }
                Button("Toggle Fullscreen", action: playerWindow.toggleFullscreen)
            }
            CommandGroup(after: .toolbar) {
                menu(.queue) { chrome.queueVisible.toggle() }
                    .disabled(playback.item == nil)
                menu(.search, action: chrome.focusSearch).disabled(library.queue.isEmpty)
            }
            CommandGroup(after: .help) {
                menu(.reference) { openWindow(id: "shortcuts") }
            }
        }

        Window("Keyboard Shortcuts", id: "shortcuts") {
            ShortcutReferenceView(settings: settings, editable: false).preferredColorScheme(.dark)
        }
        .defaultSize(width: 460, height: 560)

        Window("Audio Studio", id: "audio-studio") {
            AudioStudioView(playback: playback, studio: playback.audioStudio).preferredColorScheme(.dark)
        }
        .defaultSize(width: 655, height: 855)

        Settings {
            SettingsView(settings: settings, history: playback.history, updates: updates)
                .preferredColorScheme(.dark)
        }
    }

    private static var audioDefaults: UserDefaults? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["FRAMEFLOW_UI_TEST_HISTORY"] != nil { return nil }
        #endif
        return .standard
    }

    private func menu(_ action: PlayerAction, action perform: @escaping () -> Void) -> some View {
        let binding = settings.shortcuts.binding(for: action)
        return Button(binding?.title ?? "", action: perform)
            .keyboardShortcut(binding.map { KeyboardShortcut($0.key.equivalent, modifiers: $0.swiftModifiers) })
    }

    private func navigate(_ offset: Int) {
        if let item = library.neighbor(of: playback.item, offset: offset) { playback.play(item) }
    }

    private func subtitle() {
        guard playback.transport.active else { return }
        MediaPicker.open(.subtitles) { urls in
            guard let url = urls.first else { return }
            playback.engine.loadSubtitle(url) { [chrome] success in
                Task { @MainActor in
                    chrome.showFeedback(success ? "Subtitles: \(url.lastPathComponent)" : "Could not load subtitles")
                }
            }
        }
    }

    private func open(_ kind: MediaPicker.Kind) {
        MediaPicker.open(kind, completion: load)
    }

    private func load(_ urls: [URL]) {
        library.load(urls, includeHidden: settings.includeHiddenMedia, openFile: playback.play)
    }
}

@MainActor
private final class MediaOpenDelegate: NSObject, NSApplicationDelegate {
    private var pending: [URL] = []
    private var handler: (([URL]) -> Void)?

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        if let handler {
            handler(files)
        } else {
            pending.append(contentsOf: files)
        }
    }

    func connect(_ handler: @escaping ([URL]) -> Void) {
        self.handler = handler
        let files = pending
        pending.removeAll()
        if !files.isEmpty { handler(files) }
    }
}
