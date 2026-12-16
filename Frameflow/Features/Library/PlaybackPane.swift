import SwiftUI

struct PlaybackPane: View {
    let playback: PlaybackModel

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                VideoSurfaceView(surface: playback.surface, showsVideo: showsVideo)
                    .accessibilityHidden(true)
                PlaybackBackdrop(playback: playback)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let item = playback.item {
                PlaybackControls(playback: playback, item: item)
            }
        }
    }

    private var showsVideo: Bool {
        let snapshot = playback.snapshot
        return snapshot.hasVideo && (snapshot.status == .playing || snapshot.status == .paused)
    }
}

private struct PlaybackBackdrop: View {
    let playback: PlaybackModel

    var body: some View {
        if let item = playback.item {
            switch playback.snapshot.status {
            case .loading, .idle:
                status { ProgressView("Opening media…") }
            case .failed(let message):
                status {
                    Label("Playback unavailable", systemImage: "exclamationmark.circle").font(.headline)
                    Text(message).foregroundStyle(.secondary)
                }
            case .stopped:
                status { Label("Stopped", systemImage: "stop.fill") }
            case .ended:
                status { Label("Playback finished", systemImage: "checkmark.circle") }
            case .playing, .paused:
                if !playback.snapshot.hasVideo {
                    status { Label(item.name, systemImage: "waveform") }
                }
            }
        } else {
            status { Label("Choose a file to play", systemImage: "play.rectangle") }
        }
    }

    private func status<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: FrameflowTheme.small, content: content)
            .multilineTextAlignment(.center)
            .padding(FrameflowTheme.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
    }
}

private struct PlaybackControls: View {
    let playback: PlaybackModel
    let item: MediaItem
    @State private var scrubPosition: Double?

    private var snapshot: PlaybackSnapshot { playback.snapshot }
    private var active: Bool { snapshot.status == .playing || snapshot.status == .paused }

    var body: some View {
        VStack(alignment: .leading, spacing: FrameflowTheme.small) {
            Text(item.name)
                .font(.headline)
                .lineLimit(1)
                .help(item.url.path)
            timeline
            ViewThatFits(in: .horizontal) {
                HStack {
                    transport
                    Spacer(minLength: 8)
                    settings
                }
                VStack(alignment: .leading) {
                    transport
                    settings
                }
            }
        }
        .padding(FrameflowTheme.medium)
        .background(FrameflowTheme.surface)
        .onChange(of: item.id) { _, _ in scrubPosition = nil }
    }

    private var timeline: some View {
        HStack(spacing: FrameflowTheme.small) {
            Text(timestamp(scrubPosition ?? snapshot.position))
            Slider(
                value: Binding(
                    get: { min(scrubPosition ?? snapshot.position, max(snapshot.duration ?? 0, 0.01)) },
                    set: { value in
                        if scrubPosition == nil { playback.engine.seek(to: value) }
                        else { scrubPosition = value }
                    }
                ),
                in: 0...max(snapshot.duration ?? 0, 0.01),
                onEditingChanged: { editing in
                    if editing {
                        scrubPosition = snapshot.position
                    } else if let scrubPosition {
                        playback.engine.seek(to: scrubPosition)
                        self.scrubPosition = nil
                    }
                }
            ) {
                Text("Playback position")
            }
            .labelsHidden()
            .disabled(!active || (snapshot.duration ?? 0) <= 0)
            .accessibilityValue(timestamp(scrubPosition ?? snapshot.position))

            Text(snapshot.duration.map(timestamp) ?? "–:––")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private var transport: some View {
        HStack(spacing: FrameflowTheme.small) {
            let symbol = switch snapshot.status {
            case .playing: "pause.fill"
            case .ended, .stopped, .failed: "arrow.counterclockwise"
            default: "play.fill"
            }
            let label = switch snapshot.status {
            case .playing: "Pause"
            case .ended, .stopped: "Replay"
            case .failed: "Retry playback"
            default: "Play"
            }
            iconButton(label, symbol: symbol, action: playback.togglePlayback)
                .keyboardShortcut(.space, modifiers: [])
                .disabled(snapshot.status == .loading || snapshot.status == .idle)

            iconButton("Stop", symbol: "stop.fill", action: playback.engine.stop)
                .disabled(!active && snapshot.status != .loading)

            iconButton(snapshot.muted ? "Unmute" : "Mute", symbol: snapshot.muted ? "speaker.slash" : "speaker.wave.2") {
                playback.engine.setMuted(!snapshot.muted)
            }
            Slider(value: Binding(get: { snapshot.volume }, set: playback.engine.setVolume), in: 0...100) {
                Text("Volume")
            }
            .labelsHidden()
            .frame(width: 64)
            .help("Volume")
        }
    }

    private var settings: some View {
        HStack(spacing: FrameflowTheme.small) {
            Menu {
                Picker("Playback speed", selection: Binding(get: { snapshot.speed }, set: playback.engine.setSpeed)) {
                    ForEach(1...16, id: \.self) { quarter in
                        let speed = Double(quarter) / 4
                        Text(rateLabel(speed)).tag(speed)
                    }
                }
            } label: {
                Text(rateLabel(snapshot.speed)).monospacedDigit()
            }
            .fixedSize()
            .help("Playback speed")
            .accessibilityLabel("Playback speed")
            .accessibilityValue(rateLabel(snapshot.speed))

            trackMenu(.audio, title: "Audio", symbol: "waveform")
            trackMenu(.subtitle, title: "Subtitles", symbol: "captions.bubble")
        }
        .controlSize(.small)
    }

    private func trackMenu(_ kind: PlaybackTrack.Kind, title: String, symbol: String) -> some View {
        let tracks = snapshot.tracks.filter { $0.kind == kind }
        let selection = Binding<Int64?>(
            get: { kind == .audio ? snapshot.audioTrack : snapshot.subtitleTrack },
            set: { playback.engine.selectTrack($0, kind: kind) }
        )

        return Menu {
            Picker(title, selection: selection) {
                Text("Off").tag(nil as Int64?)
                ForEach(tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
        }
        .fixedSize()
        .help(title)
        .disabled(!active || tracks.isEmpty)
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .help(title)
    }

    private func timestamp(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds.rounded(.down))).formatted(
            .time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)
        )
    }

    private func rateLabel(_ speed: Double) -> String {
        "\(speed.formatted(.number.precision(.fractionLength(0...2))))×"
    }
}
