import SwiftUI

struct LibraryView: View {
    private enum HeaderFocus { case open, queue }

    let model: LibraryModel
    let playback: PlaybackModel
    let settings: AppSettings
    var chrome = PlayerChrome()
    var playerWindow = PlayerWindow()

    @State private var dropActive = false
    @FocusState private var headerFocus: HeaderFocus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            if playback.item != nil || !model.queue.isEmpty {
                HStack(spacing: 0) {
                    PlaybackPane(playback: playback, library: model, chrome: chrome, window: playerWindow)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if chrome.queueVisible || playback.item == nil {
                        Rectangle().fill(FrameflowTheme.border).frame(width: 1)
                        QueueSidebar(model: model, playback: playback, chrome: chrome)
                            .frame(width: 236)
                    }
                }
            } else {
                welcome
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 660, minHeight: 440)
        .background(FrameflowTheme.background)
        .background(PlayerWindowBridge(window: playerWindow, chrome: chrome, playback: playback))
        .overlay {
            if dropActive {
                RoundedRectangle(cornerRadius: FrameflowTheme.corner)
                    .strokeBorder(FrameflowTheme.accent, lineWidth: 2)
                    .padding(5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: playback.videoVisible && playback.transport.playing, initial: true) {
            _, value in chrome.setPlayingVideo(value)
        }
        .onChange(of: voiceOver, initial: true) { _, value in chrome.set(.accessibility, active: value) }
        .onChange(of: playback.item?.id) { chrome.reveal() }
        .onChange(of: headerFocus) { _, value in chrome.set(.windowFocus, active: value != nil) }
        .dropDestination(for: URL.self) { urls, _ in
            let local = urls.filter(\.isFileURL)
            guard !local.isEmpty else { return false }
            load(local)
            return true
        } isTargeted: { targeted in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { dropActive = targeted }
        }
    }

    private var titleBar: some View {
        HStack(spacing: 9) {
            FrameflowMark().frame(width: 20, height: 20)
            Text("Frameflow").font(.system(size: 13, weight: .semibold))

            Spacer()

            if playback.item != nil || !model.queue.isEmpty {
                Button { open(.files) } label: {
                    Label("Open File", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .focused($headerFocus, equals: .open)
                .help("Open File")
            }

            if playback.item != nil {
                Button {
                    chrome.queueVisible.toggle()
                    chrome.reveal()
                } label: {
                    Label(chrome.queueVisible ? "Hide Queue" : "Show Queue", systemImage: "sidebar.right")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(chrome.queueVisible ? FrameflowTheme.accent : .secondary)
                }
                .buttonStyle(.borderless)
                .focused($headerFocus, equals: .queue)
                .help(chrome.queueVisible ? "Hide Queue" : "Show Queue")
                .accessibilityIdentifier("queue-toggle")
            }
        }
        .padding(.leading, chrome.fullscreen ? 18 : 88)
        .padding(.trailing, 20)
        .frame(height: 40)
        .background(FrameflowTheme.surface)
        .overlay {
            if let item = playback.item {
                Text(item.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 190)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(FrameflowTheme.border).frame(height: 1) }
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)

            VStack(spacing: 18) {
                FrameflowMark()
                    .frame(width: 44, height: 44)
                    .frame(width: 70, height: 70)
                    .background(FrameflowTheme.raised, in: .rect(cornerRadius: 19))
                    .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(FrameflowTheme.border) }

                VStack(spacing: 7) {
                    Text("Frameflow")
                        .font(.system(size: 32, weight: .semibold))
                        .tracking(-0.9)
                        .accessibilityAddTraits(.isHeader)
                    Text("Open a video or audio file to start playing.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    MediaActionButton(title: "Open File", image: "doc", primary: true) { open(.files) }
                        .accessibilityIdentifier("welcome-open-file")
                    MediaActionButton(title: "Open Folder", image: "folder", primary: false) { open(.folder) }
                        .accessibilityIdentifier("welcome-open-folder")
                }

                intakeStatus
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)

            Spacer(minLength: 20)

            Label("Drop files or folders anywhere in the window", systemImage: "arrow.down.to.line")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(dropActive ? FrameflowTheme.accent : .secondary)
                .padding(.bottom, 27)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var intakeStatus: some View {
        switch model.state {
        case .loading:
            ProgressView("Finding media…").controlSize(.small)
        case .unavailable(let message):
            Text(message).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        default:
            EmptyView()
        }
    }

    private func open(_ kind: MediaPicker.Kind) { MediaPicker.open(kind, completion: load) }

    private func load(_ urls: [URL]) {
        model.load(urls, includeHidden: settings.includeHiddenMedia, openFile: playback.play)
    }
}

private struct QueueSidebar: View {
    let model: LibraryModel
    let playback: PlaybackModel
    let chrome: PlayerChrome
    @FocusState private var focusedURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Queue")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(model.queue.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(model.queue.count) items")
            }
            .padding(16)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(model.queue) { item in
                        row(item)
                    }
                }
                .padding(.horizontal, 8)
            }

            switch model.state {
            case .loading:
                ProgressView("Finding media…").controlSize(.small).padding(12)
            case .unavailable(let message):
                Text(message).font(.caption).foregroundStyle(.secondary).padding(12)
            case .ready(let selection) where selection.skippedCount > 0:
                Text("Some selected files could not be opened.")
                    .font(.caption).foregroundStyle(.secondary).padding(12)
            default:
                EmptyView()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FrameflowTheme.surface)
        .onChange(of: focusedURL) { _, value in chrome.set(.queueFocus, active: value != nil) }
        .onDisappear { chrome.set(.queueFocus, active: false) }
    }

    private func row(_ item: MediaItem) -> some View {
        let current = playback.item?.id == item.id
        return Button {
            if playback.item == nil { chrome.queueVisible = true }
            if !current { playback.play(item) }
            chrome.reveal()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.format == .audio ? "waveform" : "film")
                    .font(.system(size: 12))
                    .foregroundStyle(current ? FrameflowTheme.accent : .secondary)
                    .frame(width: 21)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.system(size: 12, weight: current ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.middle)
                    Text(item.format == .audio ? "Audio" : "Video")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if current {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(FrameflowTheme.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(9)
            .contentShape(Rectangle())
            .background(current ? FrameflowTheme.accent.opacity(0.10) : .clear, in: .rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .focused($focusedURL, equals: item.id)
        .help(item.url.path)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("queue-\(item.name)")
    }
}
