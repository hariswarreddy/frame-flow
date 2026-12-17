import SwiftUI

struct LibraryView: View {
    private enum HeaderFocus { case open, queue }

    let model: LibraryModel
    let playback: PlaybackModel
    let settings: AppSettings
    var chrome = PlayerChrome()
    var playerWindow = PlayerWindow()

    @State private var dropActive = false
    @State private var windowedQueue = false
    @FocusState private var headerFocus: HeaderFocus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        VStack(spacing: 0) {
            if playback.item == nil && !chrome.fullscreen { titleBar }
            if playback.item != nil || !model.queue.isEmpty {
                HStack(spacing: 0) {
                    PlaybackPane(playback: playback, library: model, chrome: chrome, window: playerWindow, settings: settings)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if chrome.queueVisible || playback.item == nil {
                        Rectangle().fill(FrameflowTheme.border).frame(width: 1)
                        QueueSidebar(model: model, playback: playback, chrome: chrome) { open(.folder) }
                            .frame(width: 236)
                    }
                }
            } else {
                welcome
            }
        }
        .overlay(alignment: .top) {
            if playback.item != nil && !chrome.fullscreen {
                titleBar
                    .opacity(chrome.visible ? 1 : 0)
                    .allowsHitTesting(chrome.visible)
                    .accessibilityHidden(!chrome.visible)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: chrome.visible)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 660, minHeight: 440)
        .background(FrameflowTheme.background)
        .background(PlayerWindowBridge(window: playerWindow, chrome: chrome, playback: playback,
                                       library: model, settings: settings, hideCursor: chrome.shouldHideCursor))
        .overlay {
            if dropActive {
                RoundedRectangle(cornerRadius: FrameflowTheme.corner)
                    .strokeBorder(FrameflowTheme.accent, lineWidth: 2)
                    .padding(5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: playback.transport.playing, initial: true) {
            _, value in chrome.setPlaying(value)
        }
        .onChange(of: settings.controlTimeout) { _, value in
            chrome.configure(delay: value.delay, hidesCursor: settings.hideCursor)
        }
        .onChange(of: settings.keepDisplayAwake) { playback.refreshPowerAssertion() }
        .onChange(of: settings.hideCursor) { _, value in
            chrome.configure(delay: settings.controlTimeout.delay, hidesCursor: value)
        }
        .onChange(of: chrome.fullscreen) { _, fullscreen in
            headerFocus = nil
            if fullscreen {
                windowedQueue = chrome.queueVisible
                chrome.queueVisible = false
            } else {
                chrome.queueVisible = windowedQueue
            }
        }
        .onChange(of: voiceOver, initial: true) { _, value in chrome.set(.accessibility, active: value) }
        .onChange(of: playback.item?.id) { chrome.reveal() }
        .onChange(of: playback.audioStudio.issue) { _, issue in
            if let issue { chrome.showFeedback(issue) }
        }
        .onChange(of: playback.transport.status) { _, status in
            if status == .ended, let next = model.nextAfterCompletion(playback.item) {
                playback.play(next, resume: 0)
            }
        }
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
        .padding(.leading, 88)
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

    @ViewBuilder
    private var welcome: some View {
        if let history = playback.history, !history.entries.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    welcomeActions
                    HistorySections(history: history, resumeEnabled: settings.resumePlayback) { entry in
                        model.openRecent(entry, includeHidden: settings.includeHiddenMedia) {
                            playback.play($0, resume: $1 ?? 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            welcomeActions
        }
    }

    private var welcomeActions: some View {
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
