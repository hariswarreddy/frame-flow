import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let history: PlaybackHistory?
    let updates: UpdateChecker
    private enum Tab { case general, playback, shortcuts, updates }
    @State private var tab = Tab.general
    @State private var confirmClearHistory = false
    @State private var clearingCache = false

    var body: some View {
        TabView(selection: $tab) {
            general.tabItem { Label("General", systemImage: "gearshape") }.tag(Tab.general)
            playback.tabItem { Label("Playback", systemImage: "play.circle") }.tag(Tab.playback)
            ShortcutReferenceView(settings: settings, editable: true)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
                .tag(Tab.shortcuts)
            UpdatesSettingsView(updates: updates)
                .tabItem { Label("Updates", systemImage: "arrow.trianglehead.clockwise") }
                .tag(Tab.updates)
        }
        .frame(width: 560, height: 480)
        .onAppear { selectUpdatesIfRequested() }
        .onChange(of: updates.showUpdatesSettings) { selectUpdatesIfRequested() }
    }

    private func selectUpdatesIfRequested() {
        if updates.showUpdatesSettings {
            tab = .updates
            updates.showUpdatesSettings = false
        }
    }

    private var general: some View {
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
    }

    private var playback: some View {
        Form {
            Section("Playback") {
                Stepper(value: $settings.defaultSpeed, in: 0.25...4, step: 0.05) {
                    LabeledContent("Default Speed", value: settings.defaultSpeed.formatted(
                        .number.precision(.fractionLength(0...2))) + "×")
                }
                Picker("Seek Interval", selection: $settings.seekInterval) {
                    ForEach(AppSettings.seekIntervals, id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Picker("Volume Step", selection: $settings.volumeIncrement) {
                    ForEach(AppSettings.volumeIncrements, id: \.self) { Text("\($0)%").tag($0) }
                }
                Toggle("Resume unfinished videos", isOn: $settings.resumePlayback)
                Toggle("Autoplay the next item", isOn: $settings.autoplay)
                Toggle("Keep display awake during video playback", isOn: $settings.keepDisplayAwake)
            }
            Section("Controls") {
                Picker("Hide Controls After", selection: $settings.controlTimeout) {
                    ForEach(ControlTimeout.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Hide the pointer when controls are hidden", isOn: $settings.hideCursor)
                Button("Reset Control Position") { settings.controlPosition = AppSettings.defaultControlPosition }
                    .disabled(settings.controlPosition == AppSettings.defaultControlPosition)
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdatesSettingsView: View {
    @Bindable var updates: UpdateChecker

    var body: some View {
        Form {
            Section("Update Preferences") {
                Toggle("Automatically check for updates", isOn: $updates.automatic)
                Picker("Release Channel", selection: $updates.channel) {
                    ForEach(UpdateChannel.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Text("Frameflow checks GitHub at startup at most once every 24 hours.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Check for Updates") {
                LabeledContent("Installed Version", value: updates.currentVersion)
                Button("Check Now") { Task { await updates.check(manually: true) } }
                    .disabled(updates.status == .checking)
                switch updates.status {
                case .idle: EmptyView()
                case .checking: ProgressView("Checking GitHub…").controlSize(.small)
                case .current: Text("No compatible update is available.").foregroundStyle(.secondary)
                case .unavailable: Text("Couldn’t check for updates. Try again later.").foregroundStyle(.secondary)
                case .available(let offer): UpdateOfferView(updates: updates, offer: offer)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct UpdateOfferView: View {
    let updates: UpdateChecker
    let offer: UpdateOffer
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(offer.isPreview ? "Frameflow Preview Available" : "Frameflow Update Available",
                  systemImage: "arrow.down.circle.fill")
                .font(.headline)
                .foregroundStyle(FrameflowTheme.accent)
            Text("Installed \(updates.currentVersion)  ·  Available \(offer.version.description)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ScrollView {
                Text(verbatim: offer.notes.isEmpty ? "Release notes are available on GitHub." : offer.notes)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 100)
            HStack {
                Button("Download Update") {
                    openURL(offer.page)
                    updates.dismissNotice()
                }
                .buttonStyle(.borderedProminent)
                .tint(FrameflowTheme.accent)
                Button("Remind Me Later") { updates.remindLater(offer) }
                Button("Skip This Version") { updates.skip(offer) }
            }
            .controlSize(.small)
        }
    }
}

struct ShortcutReferenceView: View {
    let settings: AppSettings
    let editable: Bool
    @State private var search = ""
    @State private var recording: ShortcutBinding?
    @State private var error: String?
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Search shortcuts", text: $search)
                    .textFieldStyle(.roundedBorder)
                if editable {
                    Button("Restore All Defaults…") { confirmReset = true }
                        .disabled(settings.shortcuts.overrides.isEmpty)
                }
            }
            .padding([.top, .horizontal], 18)
            if recording == nil, let error {
                Text(error).foregroundStyle(.red).font(.caption).padding(.horizontal, 18)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(ShortcutCatalog.groups, id: \.0) { category, entries in
                        let matches = entries.filter { entry in
                            search.isEmpty || category.localizedStandardContains(search) ||
                            title(entry).localizedStandardContains(search) ||
                            settings.shortcuts.chord(for: entry).hint.localizedStandardContains(search)
                        }
                        if !matches.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(category).font(.headline).accessibilityAddTraits(.isHeader)
                                ForEach(matches) { entry in row(entry) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
        .frame(minWidth: 410, minHeight: 400)
        .alert("Restore all shortcut defaults?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Restore Defaults", role: .destructive) {
                settings.shortcuts.restoreAll()
                error = nil
            }
        }
        .sheet(item: $recording) { entry in
            VStack(alignment: .leading, spacing: 12) {
                Text(title(entry)).font(.headline)
                Text("Press a new shortcut, or Escape to cancel.").foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red) }
                Button("Cancel") { recording = nil; error = nil }
                ShortcutRecorder { event in
                    if event.keyCode == 53 {
                        recording = nil
                        error = nil
                    } else if let key = ShortcutBinding.Key(event: event) {
                        error = settings.shortcuts.assign(ShortcutChord(key: key, modifiers: event.modifierFlags), to: entry)
                        if error == nil { recording = nil }
                    }
                }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .padding(24)
            .frame(width: 355, alignment: .leading)
        }
    }

    private func row(_ entry: ShortcutBinding) -> some View {
        let hint = settings.shortcuts.chord(for: entry).hint
        return HStack {
            Text(title(entry))
            Spacer()
            if editable && !entry.locked {
                Button(hint) { error = nil; recording = entry }
                    .accessibilityLabel("Change shortcut for \(title(entry))")
                    .accessibilityValue(hint)
                    .font(.system(.body, design: .monospaced))
                Button("Restore Default", systemImage: "arrow.counterclockwise") {
                    error = settings.shortcuts.assign(entry.chord, to: entry)
                }
                .labelStyle(.iconOnly)
                .help("Restore \(entry.hint)")
                .disabled(settings.shortcuts.overrides[entry.id] == nil)
            } else {
                Text(hint).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ entry: ShortcutBinding) -> String {
        if case .seek(let seconds) = entry.action, abs(seconds) == 10 {
            return "\(seconds < 0 ? "Back" : "Forward") \(settings.seekInterval) Seconds"
        }
        return entry.title
    }
}

private struct ShortcutRecorder: NSViewRepresentable {
    let receive: (NSEvent) -> Void

    func makeNSView(context: Context) -> Recorder { Recorder() }
    func updateNSView(_ view: Recorder, context: Context) { view.receive = receive }
    static func dismantleNSView(_ view: Recorder, coordinator: ()) { view.disconnect() }

    final class Recorder: NSView {
        var receive: ((NSEvent) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            disconnect()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true, event.window === self.window else { return event }
                if !event.isARepeat { self.receive?(event) }
                return nil
            }
        }

        func disconnect() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
