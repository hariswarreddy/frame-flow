import SwiftUI

struct FloatingPlaybackHUD: View {
    let playback: PlaybackModel
    let library: LibraryModel
    let chrome: PlayerChrome
    let window: PlayerWindow
    let settings: AppSettings
    let preview: TimelinePreview

    @State private var panelHeight: CGFloat = 100
    @GestureState private var translation: CGSize?

    var body: some View {
        GeometryReader { geometry in
            let margin = 14.0
            let available = max(1, geometry.size.width - 2 * margin)
            let preferred = max(380, geometry.size.width * 0.9)
            let width = min(690, min(available, preferred))
            let top = chrome.fullscreen ? margin : 44
            let travel = CGSize(width: available - width,
                                height: max(0, geometry.size.height - panelHeight - top - margin))
            let position = settings.controlPosition

            PlaybackHUD(playback: playback, library: library, chrome: chrome, window: window,
                        compact: width < 590, preview: preview, drag: drag(travel: travel, position: position))
                .frame(width: width)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
                .position(
                    x: margin + width / 2 + offset(position.x, by: translation?.width ?? 0, limit: travel.width),
                    y: top + panelHeight / 2 + offset(position.y, by: translation?.height ?? 0, limit: travel.height)
                )
        }
        .onChange(of: translation != nil) { _, dragging in
            chrome.set(.panelDrag, active: dragging)
            if dragging { preview.hide() }
        }
        .onDisappear { chrome.set(.panelDrag, active: false) }
    }

    private func offset(_ fraction: CGFloat, by delta: CGFloat, limit: CGFloat) -> CGFloat {
        min(limit, max(0, fraction * limit + delta))
    }

    private func drag(travel: CGSize, position: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("timeline-stage"))
            .updating($translation) { event, translation, _ in translation = event.translation }
            .onEnded { event in
                let x = offset(position.x, by: event.translation.width, limit: travel.width)
                let y = offset(position.y, by: event.translation.height, limit: travel.height)
                settings.controlPosition = CGPoint(x: travel.width > 0 ? x / travel.width : position.x,
                                                   y: travel.height > 0 ? y / travel.height : position.y)
            }
    }
}

private struct PlaybackHUD<PanelDrag: Gesture>: View {
    private enum Focus: Hashable {
        case previous, rewind, play, forward, next, stop, mute, volume, rate, audio, studio, subtitles, settings, queue, fullscreen
    }

    let playback: PlaybackModel
    let library: LibraryModel
    let chrome: PlayerChrome
    let window: PlayerWindow
    let compact: Bool
    let preview: TimelinePreview
    let drag: PanelDrag

    @Environment(\.openWindow) private var openWindow
    @FocusState private var focus: Focus?
    @State private var volumePreview: Double?
    @State private var pointerVolumeEdit = false
    @State private var pointerPopover = false

    private var transport: PlayerTransport { playback.transport }

    var body: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(.white.opacity(0.27))
                .frame(width: 28, height: 3)
                .frame(maxWidth: .infinity)
                .frame(height: 12)
                .contentShape(Rectangle())
                .gesture(drag)
                .accessibilityHidden(true)

            PlaybackTimelineBar(playback: playback, chrome: chrome, window: window, preview: preview)

            if compact {
                transportButtons.frame(maxWidth: .infinity)
                sideControls
            } else {
                ZStack {
                    sideControls
                    transportButtons
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 8)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(FrameflowTheme.surface.opacity(0.97))
                .gesture(drag)
                .accessibilityHidden(true)
        }
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FrameflowTheme.border).allowsHitTesting(false) }
        .onChange(of: focus) { _, value in chrome.set(.focus, active: value != nil) }
        .onChange(of: chrome.popover) { _, value in
            if value == nil, pointerPopover {
                pointerPopover = false
                returnFocusToPlayer()
            }
        }
        .onDisappear {
            chrome.set(.focus, active: false)
            chrome.set(.volume, active: false)
            chrome.popover = nil
        }
    }

    private var transportButtons: some View {
        HStack(spacing: 6) {
            icon("Back 10 Seconds", "gobackward.10", focus: .rewind, id: "seek-back") { playback.seek(by: -10) }
                .disabled(!transport.active)

            let play = switch transport.status {
            case .playing: ("Pause", "pause.fill")
            case .ended, .stopped: ("Replay", "arrow.counterclockwise")
            case .failed: ("Retry Playback", "arrow.counterclockwise")
            default: ("Play", "play.fill")
            }

            icon(play.0, play.1, focus: .play, id: "play-pause", primary: true, action: playback.togglePlayback)
                .disabled(transport.status == .loading || transport.status == .idle)

            icon("Forward 10 Seconds", "goforward.10", focus: .forward, id: "seek-forward") { playback.seek(by: 10) }
                .disabled(!transport.active)
        }
        .fixedSize()
    }

    private var sideControls: some View {
        HStack(spacing: 0) {
            leftControls
            Spacer(minLength: 0)
            rightControls
        }
    }

    private var leftControls: some View {
        HStack(spacing: 4) {
            icon(transport.muted ? "Unmute" : "Mute", transport.muted ? "speaker.slash" : "speaker.wave.2",
                 focus: .mute, id: "mute", action: playback.toggleMute)
            volume
            icon("Audio Studio", "slider.horizontal.3", focus: .studio, id: "audio-studio") {
                openWindow(id: "audio-studio")
            }
            if !compact {
                let previous = library.neighbor(of: playback.item, offset: -1)
                let next = library.neighbor(of: playback.item, offset: 1)
                icon("Previous Media", "backward.end.fill", focus: .previous, id: "previous") {
                    if let previous { playback.play(previous) }
                }
                .disabled(previous == nil)
                icon("Next Media", "forward.end.fill", focus: .next, id: "next") {
                    if let next { playback.play(next) }
                }
                .disabled(next == nil)
            }
            icon("Stop", "stop.fill", focus: .stop, id: "stop", action: playback.stop)
                .disabled(!transport.active && transport.status != .loading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var rightControls: some View {
        HStack(spacing: 4) {
            Button { showPopover(.rate) } label: {
                Text(rateLabel(transport.speed))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FrameflowTheme.accent)
                    .frame(minWidth: 40, minHeight: 29)
                    .background(FrameflowTheme.accent.opacity(0.10), in: .rect(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .focused($focus, equals: .rate)
            .help("Playback Speed")
            .accessibilityLabel("Playback Speed")
            .accessibilityValue(rateLabel(transport.speed))
            .accessibilityIdentifier("rate")
            .popover(isPresented: showing(.rate), arrowEdge: .bottom) {
                RatePopover(playback: playback)
                    .onExitCommand { chrome.popover = nil }
            }

            track(.audio, title: "Audio Tracks", symbol: "waveform", popover: .audio, focus: .audio)
            track(.subtitle, title: "Subtitles", symbol: "captions.bubble", popover: .subtitles, focus: .subtitles)
            SettingsLink {
                controlImage("gearshape")
            }
            .buttonStyle(.plain)
            .focused($focus, equals: .settings)
            .help("Settings")
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("playback-settings")

            let queueTitle = chrome.queueVisible ? "Hide Media Queue" : "Show Media Queue"
            icon(queueTitle, "sidebar.right", focus: .queue, id: "playback-queue") {
                chrome.queueVisible.toggle()
            }
            icon(chrome.fullscreen ? "Exit Fullscreen" : "Enter Fullscreen",
                 chrome.fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                 focus: .fullscreen, id: "fullscreen", action: window.toggleFullscreen)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var volume: some View {
        Slider(value: Binding(
            get: { min(volumePreview ?? transport.volume, playback.audioStudio.volumeMaximum) },
            set: { value in
                if volumePreview != nil { volumePreview = value }
                playback.engine.setVolume(value)
            }
        ), in: 0...playback.audioStudio.volumeMaximum, onEditingChanged: { editing in
            volumePreview = editing ? transport.volume : nil
            chrome.set(.volume, active: editing)
            if editing {
                pointerVolumeEdit = window.isPointerEvent
            } else if pointerVolumeEdit || window.isPointerEvent {
                pointerVolumeEdit = false
                returnFocusToPlayer()
            }
        }) { Text("Volume") }
            .labelsHidden()
            .controlSize(.small)
            .tint(transport.volume > 100 ? .orange : FrameflowTheme.accent)
            .focused($focus, equals: .volume)
            .frame(width: compact ? 43 : 58)
            .help("Volume")
            .accessibilityValue("\(Int(transport.volume.rounded()))%")
            .accessibilityIdentifier("volume")
    }

    private func track(
        _ kind: PlaybackTrack.Kind, title: String, symbol: String, popover: PlayerChrome.Popover, focus: Focus
    ) -> some View {
        let tracks = transport.tracks.filter { $0.kind == kind }
        let selected = kind == .audio ? transport.audioTrack : transport.subtitleTrack
        return icon(title, symbol, focus: focus, id: popover.rawValue) { showPopover(popover) }
            .disabled(!transport.active || tracks.isEmpty)
            .popover(isPresented: showing(popover), arrowEdge: .bottom) {
                TrackPopover(title: title, tracks: tracks, selected: selected) { id in
                    playback.engine.selectTrack(id, kind: kind)
                    chrome.popover = nil
                }
                .onExitCommand { chrome.popover = nil }
            }
    }

    private func showing(_ value: PlayerChrome.Popover) -> Binding<Bool> {
        Binding(
            get: { chrome.popover == value },
            set: { open in
                if open { chrome.popover = value }
                else if chrome.popover == value { chrome.popover = nil }
            }
        )
    }

    private func icon(
        _ title: String, _ symbol: String, focus target: Focus, id: String,
        primary: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button {
            let pointer = window.isPointerEvent
            chrome.reveal()
            action()
            if pointer && target != .studio && chrome.popover == nil { returnFocusToPlayer() }
        } label: {
            controlImage(symbol, primary: primary)
        }
        .buttonStyle(.plain)
        .focused($focus, equals: target)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private func showPopover(_ popover: PlayerChrome.Popover) {
        pointerPopover = window.isPointerEvent
        chrome.popover = popover
    }

    private func returnFocusToPlayer() {
        guard chrome.allowsPlaybackFocus else { return }
        focus = nil
        chrome.set(.focus, active: false)
        window.restorePlaybackFocus(chrome: chrome)
    }

    private func controlImage(_ symbol: String, primary: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: primary ? 16 : 12, weight: .semibold))
            .foregroundStyle(primary ? .black : .white)
            .frame(width: primary ? 42 : 29, height: primary ? 33 : 29)
            .background(primary ? FrameflowTheme.accent : .clear, in: .rect(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}

private struct PlaybackTimelineBar: View {
    let playback: PlaybackModel
    let chrome: PlayerChrome
    let window: PlayerWindow
    let preview: TimelinePreview
    @State private var sliderFrame = CGRect.zero
    @State private var scrubPosition: Double?
    @GestureState private var scrubbing = false
    @FocusState private var focused: Bool

    var body: some View {
        let timeline = playback.timeline
        let duration = timeline.duration ?? 0
        let position = scrubPosition ?? timeline.position

        HStack(spacing: 9) {
            Text(MediaTime.label(position))
                .frame(minWidth: 31, alignment: .leading)
                .accessibilityLabel("Current Playback Time")
                .accessibilityValue(MediaTime.label(position))
                .accessibilityIdentifier("playback-current-time")
            GeometryReader { geometry in
                let width = geometry.size.width
                let inset = 7.0
                let travel = max(0, width - 2 * inset)
                let filled = travel * min(1, max(0, position / max(duration, 0.01)))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.19)).frame(width: travel, height: 3).offset(x: inset)
                    Capsule().fill(FrameflowTheme.accent).frame(width: filled, height: 3).offset(x: inset)
                    Circle().fill(FrameflowTheme.accent).frame(width: 12, height: 12)
                        .position(x: inset + filled, y: geometry.size.height / 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .focusable()
                .focused($focused)
                .onMoveCommand { direction in
                    if direction == .left || direction == .right {
                        playback.seek(by: direction == .left ? -1 : 1)
                    }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($scrubbing) { _, active, _ in active = true }
                    .onChanged { event in
                        guard let time = TimelineMapping.timestamp(x: event.location.x, width: width,
                                                                   duration: duration, inset: inset) else { return }
                        preview.hide()
                        scrubPosition = time
                        chrome.set(.timeline, active: true)
                    }
                    .onEnded { event in
                        if let time = TimelineMapping.timestamp(x: event.location.x, width: width,
                                                                duration: duration, inset: inset) {
                            playback.engine.seek(to: time)
                        }
                        scrubPosition = nil
                        finishPointerSeek()
                    })
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        guard chrome.visible, scrubPosition == nil, playback.videoVisible, let item = playback.item,
                              let time = TimelineMapping.timestamp(x: point.x, width: width,
                                                                   duration: duration, inset: inset)
                        else { preview.hide(); return }
                        preview.hover(CGPoint(x: sliderFrame.minX + point.x, y: sliderFrame.minY),
                                      item: item, timestamp: time, duration: duration)
                    case .ended:
                        preview.hide()
                    }
                }
                .accessibilityRepresentation {
                    Slider(value: Binding(get: { min(position, max(duration, 0.01)) },
                                          set: { playback.engine.seek(to: $0) }),
                           in: 0...max(duration, 0.01)) { Text("Playback Position") }
                        .accessibilityIdentifier("timeline")
                        .accessibilityValue(MediaTime.label(position))
                }
            }
            .frame(height: 18)
            .environment(\.layoutDirection, .leftToRight)
            .disabled(!playback.transport.active || duration <= 0)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("timeline-stage")) } action: {
                sliderFrame = $0
                preview.hide()
            }

            Text(timeline.duration.map(MediaTime.label) ?? "–:––")
                .frame(minWidth: 31, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .onChange(of: scrubbing) { _, active in
            if !active, scrubPosition != nil {
                scrubPosition = nil
                finishPointerSeek()
            }
        }
        .onChange(of: focused) { _, value in chrome.set(.timelineFocus, active: value) }
        .task(id: playback.videoVisible ? playback.item?.id : nil) {
            preview.prepare(playback.videoVisible ? playback.item : nil, duration: playback.timeline.duration,
                            playhead: { playback.timeline.position })
        }
        .onChange(of: timeline.duration) { _, duration in
            preview.prepare(playback.videoVisible ? playback.item : nil, duration: duration,
                            playhead: { playback.timeline.position })
        }
        .onChange(of: playback.item?.id) {
            scrubPosition = nil
            preview.hide()
            chrome.set(.timeline, active: false)
        }
        .onChange(of: chrome.visible) { _, visible in if !visible { preview.hide() } }
        .onChange(of: playback.videoVisible) { _, visible in
            if !visible { preview.hide() }
        }
        .onDisappear {
            preview.stopIndex()
            chrome.set(.timeline, active: false)
            chrome.set(.timelineFocus, active: false)
        }
    }

    private func finishPointerSeek() {
        chrome.set(.timeline, active: false)
        guard chrome.allowsPlaybackFocus else { return }
        focused = false
        chrome.set(.timelineFocus, active: false)
        window.restorePlaybackFocus(chrome: chrome)
    }
}

private struct RatePopover: View {
    let playback: PlaybackModel
    private let presets = [0.5, 0.75, 1, 1.25, 1.5, 2.0]

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Playback Speed").font(.headline)
                Spacer()
                Text(rateLabel(playback.transport.speed))
                    .font(.system(size: 19, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FrameflowTheme.accent)
                    .accessibilityIdentifier("rate-current")
            }

            Slider(value: Binding(
                get: { playback.transport.speed }, set: playback.setRate
            ), in: 0.25...4, step: 0.05) {
                Text("Fine Playback Speed")
            }
            .labelsHidden()
            .tint(FrameflowTheme.accent)
            .accessibilityIdentifier("fine-rate")

            HStack {
                Text("0.25×")
                Spacer()
                Text("4×")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                ForEach(presets, id: \.self) { rate in
                    Button(rateLabel(rate)) { playback.setRate(rate) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(abs(rate - playback.transport.speed) < 0.001 ? FrameflowTheme.accent : nil)
                        .accessibilityIdentifier("preset-\(rate)")
                }
            }

            Divider()
            HStack {
                Label("Pitch preserved", systemImage: "waveform")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset to 1×") { playback.setRate(1) }
                    .buttonStyle(.plain)
                    .foregroundStyle(FrameflowTheme.accent)
                    .accessibilityIdentifier("rate-reset")
            }
        }
        .padding(16)
        .frame(width: 315)
    }
}

private struct TrackPopover: View {
    let title: String
    let tracks: [PlaybackTrack]
    let selected: Int64?
    let choose: (Int64?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ScrollView {
                VStack(spacing: 1) {
                    row("Off", id: nil)
                    ForEach(tracks) { row($0.title, id: $0.id) }
                }
            }
            .frame(height: CGFloat(min(tracks.count + 1, 7) * 30))
        }
        .padding(12)
        .frame(width: 218)
    }

    private func row(_ label: String, id: Int64?) -> some View {
        Button { choose(id) } label: {
            HStack {
                Text(label).lineLimit(1)
                Spacer()
                if selected == id { Image(systemName: "checkmark").foregroundStyle(FrameflowTheme.accent) }
            }
            .padding(.horizontal, 7)
            .frame(height: 29)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}

private func rateLabel(_ rate: Double) -> String {
    "\(rate.formatted(.number.precision(.fractionLength(0...2))))×"
}
