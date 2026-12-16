import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let history: PlaybackHistory?
    @State private var confirmClearHistory = false
    @State private var clearingCache = false

    var body: some View {
        Form {
            Section("Media") {
                Toggle("Include hidden media when opening folders", isOn: $settings.includeHiddenMedia)
                Button(clearingCache ? "Clearing Thumbnail Cache…" : "Clear Thumbnail Cache") {
                    clearingCache = true
                    Task {
                        await ThumbnailService.shared.clear()
                        clearingCache = false
                    }
                }
                .disabled(clearingCache)
            }
            if let history {
                Section("Privacy") {
                    Button("Clear Playback History…", role: .destructive) { confirmClearHistory = true }
                        .disabled(history.entries.isEmpty)
                }
                .confirmationDialog("Clear Playback History?", isPresented: $confirmClearHistory, titleVisibility: .visible) {
                    Button("Clear History", role: .destructive) { history.clear() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }
}
