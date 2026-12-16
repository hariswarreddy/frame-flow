import SwiftUI

@main
@MainActor
struct FrameflowApp: App {
    @State private var library = LibraryModel()
    @State private var playback = PlaybackModel()
    @State private var settings = AppSettings()
    @State private var chrome = PlayerChrome()
    @State private var playerWindow = PlayerWindow()

    var body: some Scene {
        Window("Frameflow", id: "library") {
            LibraryView(model: library, playback: playback, settings: settings, chrome: chrome, playerWindow: playerWindow)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open File…") { open(.files) }
                    .keyboardShortcut("o")
                Button("Open Folder…") { open(.folder) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView(settings: settings)
                .preferredColorScheme(.dark)
        }
    }

    private func open(_ kind: MediaPicker.Kind) {
        MediaPicker.open(kind) { urls in
            library.load(urls, includeHidden: settings.includeHiddenMedia, openFile: playback.play)
        }
    }
}
