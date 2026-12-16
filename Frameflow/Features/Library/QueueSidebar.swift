import SwiftUI

struct QueueSidebar: View {
    @Bindable var model: LibraryModel
    let playback: PlaybackModel
    let chrome: PlayerChrome
    let chooseFolder: () -> Void

    @FocusState private var focusedURL: URL?
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text("Queue").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(model.visibleQueue.count, format: .number)
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    queueOptions
                }

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search filenames", text: $model.search)
                        .textFieldStyle(.plain)
                        .focused($searching)
                        .accessibilityIdentifier("queue-search")
                    if !model.search.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") { model.search = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(6)
                .background(FrameflowTheme.raised, in: .rect(cornerRadius: 6))

                Picker("Media Type", selection: $model.filter) {
                    ForEach(LibraryModel.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }
            .padding(12)

            if model.visibleQueue.isEmpty {
                Text(model.search.isEmpty ? "No media in this view" : "No matching filenames")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(model.visibleQueue) { item in
                        QueueRow(item: item, current: playback.item?.id == item.id,
                                 knownDuration: model.durations[item.id],
                                 reportDuration: { model.recordDuration($0, for: item) }) {
                            if playback.item == nil { chrome.queueVisible = true }
                            if playback.item?.id != item.id { playback.play(item) }
                            chrome.reveal()
                        }
                        .focused($focusedURL, equals: item.id)
                    }
                }
                .padding(.horizontal, 7)
            }

            if model.needsFolderAccess {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Open this file’s folder to include its other media.").font(.caption)
                    Button("Open Folder…", action: chooseFolder).controlSize(.small)
                }
                .foregroundStyle(.secondary)
                .padding(12)
            } else if case .unavailable(let message) = model.state {
                Text(message).font(.caption).foregroundStyle(.secondary).padding(12)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FrameflowTheme.surface)
        .onChange(of: focusedURL) { _, value in chrome.set(.queueFocus, active: value != nil) }
        .onChange(of: searching) { _, value in chrome.set(.search, active: value) }
        .onChange(of: chrome.searchRequest, initial: true) { _, request in
            if request > 0 { searching = true }
        }
        .onDisappear {
            chrome.set(.queueFocus, active: false)
            chrome.set(.search, active: false)
        }
    }

    private var queueOptions: some View {
        Menu {
            Picker("Sort by", selection: $model.sort) {
                ForEach(LibraryModel.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Divider()
            Toggle("Shuffle", isOn: $model.shuffle)
            Toggle("Autoplay", isOn: $model.autoplay)
            Picker("Repeat", selection: $model.repeatMode) {
                ForEach(LibraryModel.Repeat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label("Queue Options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Sort, Shuffle, Repeat and Autoplay")
        .accessibilityIdentifier("queue-options")
    }
}

private struct QueueRow: View {
    let item: MediaItem
    let current: Bool
    let knownDuration: Double?
    let reportDuration: (Double?) -> Void
    let choose: () -> Void

    @State private var result: Thumbnail?
    @State private var hovered = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                ZStack {
                    FrameflowTheme.raised
                    if let image = result?.image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        Image(systemName: item.format == .audio ? "waveform" : "film")
                            .font(.system(size: 12))
                            .foregroundStyle(current ? FrameflowTheme.accent : .secondary)
                    }
                }
                .frame(width: 47, height: 30)
                .clipShape(.rect(cornerRadius: 4))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.system(size: 11, weight: current ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 5) {
                        Text(item.format == .audio ? "Audio" : "Video")
                        if let duration = knownDuration ?? result?.duration {
                            Text("·").accessibilityHidden(true)
                            Text(Duration.seconds(duration.rounded(.down)).formatted(
                                .time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond)
                            )).monospacedDigit()
                        }
                    }
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if current {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8)).foregroundStyle(FrameflowTheme.accent).accessibilityHidden(true)
                }
            }
            .padding(6)
            .contentShape(Rectangle())
            .background(current ? FrameflowTheme.accent.opacity(0.17) : hovered ? FrameflowTheme.raised : .clear,
                        in: .rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(item.url.path)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("queue-\(item.name)")
        .task(id: item) {
            result = nil
            do {
                try await Task.sleep(for: .milliseconds(90))
                let thumbnail = try await ThumbnailService.shared.request(item, at: 0, priority: .queue)
                try Task.checkCancellation()
                result = thumbnail
                reportDuration(thumbnail?.duration)
            } catch {}
        }
        .onDisappear { result = nil }
    }
}
