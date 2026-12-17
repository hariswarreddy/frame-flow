import SwiftUI

struct AudioStudioView: View {
    let playback: PlaybackModel
    let studio: AudioStudio

    @State private var amplify = false
    @State private var confirmReset = false
    @State private var nameSheet: NameSheet?
    @State private var presetName = ""

    private enum NameSheet: Identifiable {
        case create, rename(String)
        var id: String {
            switch self { case .create: "create"; case .rename(let id): id }
        }
        var title: String {
            switch self { case .create: "Save Audio Preset"; case .rename: "Rename Audio Preset" }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let issue = studio.issue {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("studio-issue")
                }
                section("Output") { output }
                section("Equalizer") { equalizer }
                section("Enhancements") { enhancements }
                section("Synchronization") { synchronization }
            }
            .padding(24)
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 450, minHeight: 420)
        .background(FrameflowTheme.background)
        .tint(FrameflowTheme.accent)
        .sheet(item: $nameSheet) { sheet in
            VStack(alignment: .leading, spacing: 16) {
                Text(sheet.title).font(.headline)
                TextField("Preset name", text: $presetName)
                    .accessibilityIdentifier("studio-preset-name")
                HStack {
                    Spacer()
                    Button("Cancel") { nameSheet = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") {
                        switch sheet {
                        case .create: studio.savePreset(name: presetName)
                        case .rename(let id): studio.renamePreset(id, name: presetName)
                        }
                        nameSheet = nil
                    }
                    .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(22)
            .frame(width: 340)
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "waveform")
                .font(.title2).foregroundStyle(FrameflowTheme.accent)
                .accessibilityHidden(true)
            Text("Audio Studio").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Toggle("Processing", isOn: setting(\.enabled))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Bypass enhancements and cap playback at 100% for a neutral comparison.")
                .accessibilityIdentifier("studio-master")
            Button("Reset Audio Settings", systemImage: "arrow.counterclockwise") { confirmReset = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Reset audio settings for this profile")
                .confirmationDialog("Reset This Profile?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reset This Profile", role: .destructive) { studio.reset() }
                }
        }
    }

    private var output: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { routePicker; profilePicker }
                VStack(alignment: .leading, spacing: 8) { routePicker; profilePicker }
            }
            HStack {
                Image(systemName: studio.profile == .headphones ? "headphones" : "speaker.wave.2")
                    .foregroundStyle(FrameflowTheme.accent)
                if studio.route.driver == "coreaudio" {
                    Text(studio.route.outputName)
                } else if studio.route.driver == "null" {
                    Text("Audio output unavailable")
                } else {
                    Text("Selected output · \(studio.route.outputName)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            StudioLevel(playback: playback, studio: studio)
            Toggle("Allow amplification above 100%", isOn: Binding(
                get: { studio.amplificationAllowed },
                set: { allowed in
                    if allowed { amplify = true }
                    else { studio.setAmplificationAllowed(false) }
                }
            ))
            .font(.callout)
            .help("Raises the limit to 200% while Processing is on. Boost always engages the digital limiter.")
            .accessibilityIdentifier("studio-amplification")
            .confirmationDialog("Enable Extra Amplification?", isPresented: $amplify, titleVisibility: .visible) {
                Button("Enable Amplification") { studio.setAmplificationAllowed(true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Volume can reach 200% for this profile. The digital limiter cannot guarantee hearing safety or protect physical speakers.")
            }
        }
    }

    private var routePicker: some View {
        Picker("Device", selection: Binding(get: { studio.route.selected }, set: studio.selectDevice)) {
            Text("Follow System Output").tag("auto")
            ForEach(studio.route.devices) { device in Text(device.name).tag(device.id) }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityIdentifier("studio-output")
        .help("Choose an output reported by libmpv or follow the macOS default output.")
    }

    private var profilePicker: some View {
        Picker("Profile", selection: Binding(get: { studio.profile }, set: studio.assignProfile)) {
            ForEach(StudioProfile.allCases) { Text($0.rawValue).tag($0) }
        }
        .fixedSize(horizontal: true, vertical: false)
        .help("Assign this output to the speakers or headphones profile.")
        .accessibilityIdentifier("studio-profile")
    }

    private var equalizer: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                presetMenu
                Spacer()
                Button("Flatten Bands") { studio.edit { $0.gains = AudioEnhancements().gains } }
                    .font(.caption)
                    .help("Set all ten equalizer bands to 0 dB.")
                Toggle("EQ", isOn: setting(\.equalizer))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityIdentifier("studio-eq")
            }
            EQResponseView(settings: studio.settings)
            HStack(spacing: 1) {
                ForEach(AudioEnhancements.frequencies.indices, id: \.self) { band in bandControl(band) }
            }
            .disabled(!studio.settings.equalizer)
        }
    }

    private var presetMenu: some View {
        Menu {
            Section("Presets") {
                ForEach(studio.presets) { preset in
                    Button {
                        studio.applyPreset(preset.id)
                    } label: {
                        if preset.id == studio.selectedPreset {
                            Label(preset.name, systemImage: "checkmark")
                        } else {
                            Text(preset.name)
                        }
                    }
                    .accessibilityIdentifier("studio-preset-\(preset.id)")
                }
            }
            Divider()
            Button("Save as New Preset…") {
                presetName = ""
                nameSheet = .create
            }
            if let preset = studio.library.presets.first(where: { $0.id == studio.selectedPreset }) {
                Button("Rename Preset…") {
                    presetName = preset.name
                    nameSheet = .rename(preset.id)
                }
                Button("Delete Preset", role: .destructive) { studio.deletePreset(preset.id) }
            }
            if !studio.library.presets.isEmpty {
                Menu("Overwrite with Current Settings") {
                    ForEach(studio.library.presets) { preset in
                        Button(preset.name) { studio.updatePreset(preset.id) }
                    }
                }
            }
        } label: {
            Label(studio.presets.first { $0.id == studio.selectedPreset }?.name ?? "Custom", systemImage: "dial.medium")
                .frame(minWidth: 85, alignment: .leading)
        }
        .accessibilityIdentifier("studio-presets")
        .help("Choose a factory or saved audio preset.")
    }

    private func bandControl(_ index: Int) -> some View {
        let hertz = AudioEnhancements.frequencies[index]
        let gain = studio.settings.gains[index]
        let frequency = hertz < 1000 ? "\(hertz)" : "\(hertz / 1000)k"
        return VStack(spacing: 3) {
            Text(gain.formatted(.number.sign(strategy: .always()).precision(.fractionLength(0...1))))
                .monospacedDigit()
                .foregroundStyle(gain == 0 ? .secondary : FrameflowTheme.accent)
                .font(.caption2)
            Slider(value: Binding(
                get: { studio.settings.gains[index] },
                set: { newValue in studio.edit { $0.gains[index] = newValue } }
            ), in: AudioEnhancements.gainRange, step: 0.5) {
                Text("\(hertz) Hz")
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 72)
            .rotationEffect(.degrees(-90))
            .frame(width: 28, height: 75)
            .accessibilityValue("\(gain.formatted()) dB")
            .help("\(hertz) Hz · \(gain.formatted()) dB")
            .accessibilityIdentifier("studio-band-\(hertz)")
            Text(frequency).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var enhancements: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)],
                      alignment: .leading, spacing: 12) {
                Toggle("Dialogue", isOn: setting(\.dialogue))
                    .help("Reduces low-mid energy and raises presence frequencies with mild compression.")
                    .accessibilityIdentifier("studio-dialogue")
                Toggle("Compression", isOn: setting(\.compression))
                    .help("Reduces the range between quiet and loud passages without automatic makeup gain.")
                Toggle("Loudness Normalization", isOn: setting(\.normalization))
                    .help("Uses short-window RMS leveling with limited gain. It does not target a measured integrated LUFS value.")
                Toggle("Night Listening", isOn: setting(\.night))
                    .help("Uses a stronger compressor curve for loud passages.")
                    .accessibilityIdentifier("studio-night")
                Toggle("Always Limit Peaks", isOn: setting(\.limiter))
                    .help("Enables the lookahead peak limiter. Boost, positive EQ and normalization also activate it.")
            }
            Divider()
            toneSlider("Bass", key: \.bass)
            toneSlider("Treble", key: \.treble)
        }
        .font(.callout)
    }

    private var synchronization: some View {
        HStack {
            Text("Audio Delay")
                .font(.callout)
                .frame(width: 83, alignment: .leading)
            Slider(value: setting(\.delay), in: -0.5...0.5, step: 0.01) { Text("Audio delay") }
                .labelsHidden()
                .accessibilityIdentifier("studio-delay")
            Text("\(Int((studio.settings.delay * 1000).rounded()).formatted(.number.sign(strategy: .always()))) ms")
                .font(.caption.monospacedDigit())
                .frame(width: 66, alignment: .trailing)
            Button("Reset Audio Delay", systemImage: "arrow.counterclockwise") { studio.edit { $0.delay = 0 } }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .help("Positive values delay audio relative to video.")
    }

    private func toneSlider(_ title: String, key: WritableKeyPath<AudioEnhancements, Double>) -> some View {
        HStack {
            Text(title).frame(width: 83, alignment: .leading)
            Slider(value: setting(key), in: AudioEnhancements.gainRange, step: 0.5) { Text(title) }
                .labelsHidden()
            Text("\(studio.settings[keyPath: key].formatted(.number.sign(strategy: .always()).precision(.fractionLength(0...1)))) dB")
                .font(.caption.monospacedDigit())
                .frame(width: 66, alignment: .trailing)
        }
        .help("Adjust the \(title.lowercased()) shelf by up to 6 dB.")
    }

    private func setting<Value>(_ key: WritableKeyPath<AudioEnhancements, Value>) -> Binding<Value> {
        Binding(get: { studio.settings[keyPath: key] },
                set: { value in studio.edit { $0[keyPath: key] = value } })
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FrameflowTheme.surface, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FrameflowTheme.border).allowsHitTesting(false) }
    }
}

private struct StudioLevel: View {
    let playback: PlaybackModel
    let studio: AudioStudio

    var body: some View {
        HStack {
            Button(playback.transport.muted ? "Unmute" : "Mute",
                   systemImage: playback.transport.muted ? "speaker.slash" : "speaker.wave.2",
                   action: playback.toggleMute)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("studio-mute")
            Slider(value: Binding(get: { min(playback.transport.volume, studio.volumeMaximum) },
                                  set: playback.engine.setVolume), in: 0...studio.volumeMaximum, step: 1) {
                Text("Playback volume")
            }
            .labelsHidden()
            .tint(playback.transport.volume > 100 ? .orange : FrameflowTheme.accent)
            .accessibilityIdentifier("studio-volume")
            Text("\(Int(playback.transport.volume.rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(playback.transport.volume > 100 ? .orange : .primary)
                .frame(minWidth: 39, alignment: .trailing)
            if playback.transport.volume > 100 {
                Text("Amplified").font(.caption).foregroundStyle(.orange)
            }
        }
    }
}
