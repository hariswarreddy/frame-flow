import SwiftUI

struct LibraryView: View {
    let model: LibraryModel
    let playback: PlaybackModel
    let settings: AppSettings
    @State private var dropActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: FrameflowTheme.large) {
            header
            stage
        }
        .padding(FrameflowTheme.margin)
        .frame(minWidth: 620, minHeight: 440)
        .background(FrameflowTheme.background)
        .dropDestination(for: URL.self) { urls, _ in
            let localURLs = urls.filter(\.isFileURL)
            guard !localURLs.isEmpty else { return false }
            load(localURLs)
            return true
        } isTargeted: { targeted in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                dropActive = targeted
            }
        }
    }

    private var header: some View {
        HStack(spacing: FrameflowTheme.medium) {
            Label("Library", systemImage: "rectangle.stack")
                .font(.system(size: 19, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if showsPlayer { actions }
        }
        .frame(minHeight: 40)
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: FrameflowTheme.corner)
                .fill(FrameflowTheme.surface.gradient)
                .accessibilityHidden(true)

            if showsPlayer {
                HStack(spacing: 0) {
                    PlaybackPane(playback: playback)
                        .frame(minWidth: 330)
                    Divider()
                    sidebar
                        .frame(width: 220)
                }
            } else {
                emptyStage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: FrameflowTheme.corner))
        .overlay {
            RoundedRectangle(cornerRadius: FrameflowTheme.corner)
                .strokeBorder(dropActive ? FrameflowTheme.accent : FrameflowTheme.border,
                              lineWidth: dropActive ? 2 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var showsPlayer: Bool {
        if case .ready = model.state { return true }
        return playback.item != nil
    }

    @ViewBuilder
    private var sidebar: some View {
        switch model.state {
        case .ready(let selection):
            mediaList(selection)
        case .loading:
            ProgressView("Finding media…")
        case .unavailable(let message):
            Text(message).foregroundStyle(.secondary).padding()
        case .empty:
            EmptyView()
        }
    }

    @ViewBuilder
    private var emptyStage: some View {
        switch model.state {
        case .empty:
            placeholder(
                title: "Open something to watch or listen to",
                message: "Drop an audio or video file, or a folder, anywhere in this window.",
                icon: "play.rectangle"
            )
        case .loading:
            ProgressView("Finding media…")
        case .unavailable(let message):
            placeholder(title: "No media found", message: message, icon: "exclamationmark.circle")
        case .ready:
            EmptyView()
        }
    }

    private func placeholder(title: String, message: String, icon: String) -> some View {
        VStack(spacing: FrameflowTheme.medium) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(FrameflowTheme.accent)
                .frame(width: 72, height: 72)
                .background(FrameflowTheme.accent.opacity(0.08), in: .rect(cornerRadius: 20))
                .accessibilityHidden(true)
            VStack(spacing: FrameflowTheme.small) {
                Text(title)
                    .font(.system(size: 26, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            actions.padding(.top, FrameflowTheme.small)
        }
        .padding(FrameflowTheme.large)
    }

    private var actions: some View {
        HStack(spacing: FrameflowTheme.small) {
            MediaActionButton(title: "Open File", image: "doc", primary: true) {
                MediaPicker.open(.files, completion: load)
            }
            MediaActionButton(title: "Open Folder", image: "folder", primary: false) {
                MediaPicker.open(.folder, completion: load)
            }
        }
    }

    private func mediaList(_ selection: MediaSelection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Media files").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(selection.items.count, format: .number)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(selection.items.count) media files")
            }
            .padding(FrameflowTheme.medium)

            List(selection.items) { item in
                Button {
                    playback.play(item)
                } label: {
                    Label(item.name, systemImage: item.format == .audio ? "waveform" : "film")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.url.path)
                .listRowBackground(playback.item?.id == item.id ? FrameflowTheme.accent.opacity(0.14) : Color.clear)
            }
            .scrollContentBackground(.hidden)

            if selection.skippedCount > 0 {
                Text("Some selected items were unavailable or did not contain recognized media.")
                    .padding(FrameflowTheme.medium)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func load(_ urls: [URL]) {
        model.load(urls, includeHidden: settings.includeHiddenMedia, openFile: playback.play)
    }
}
