import SwiftUI

@main
@MainActor
struct FrameflowApp: App {
    @State private var library = LibraryModel()
    @State private var playback = PlaybackModel(history: PlaybackHistory(), audioDefaults: Self.audioDefaults)
    @State private var settings = AppSettings()
    @State private var chrome = PlayerChrome()
    @State private var playerWindow = PlayerWindow()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Frameflow", id: "library") {
            LibraryView(model: library, playback: playback, settings: settings, chrome: chrome, playerWindow: playerWindow)
                .preferredColorScheme(.dark)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    playback.checkpoint(force: true)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    playback.checkpoint(force: true)
                    playback.history?.flush()
                    playback.audioStudio.persist()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 680)
        .commands {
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
            ShortcutReferenceView().preferredColorScheme(.dark)
        }
        .defaultSize(width: 460, height: 560)

        Window("Audio Studio", id: "audio-studio") {
            AudioStudioView(playback: playback, studio: playback.audioStudio).preferredColorScheme(.dark)
        }
        .defaultSize(width: 655, height: 855)

        Settings {
            SettingsView(settings: settings, history: playback.history)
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
        let binding = ShortcutCatalog.entries.first { $0.action == action && $0.nativeMenu }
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
        MediaPicker.open(kind) { urls in
            library.load(urls, includeHidden: settings.includeHiddenMedia, openFile: playback.play)
        }
    }
}
