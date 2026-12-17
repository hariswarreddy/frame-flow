import SwiftUI

struct PlaybackPane: View {
    let playback: PlaybackModel
    let library: LibraryModel
    let chrome: PlayerChrome
    let window: PlayerWindow

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactControls = false
    @State private var preview = TimelinePreview()

    var body: some View {
        ZStack(alignment: .bottom) {
            playback.videoVisible ? Color.black : FrameflowTheme.background
            VideoSurfaceView(surface: playback.engine.surface, showsVideo: playback.videoVisible)
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            backdrop
                .padding(.bottom, playback.videoVisible ? 0 : 126)

            if playback.videoVisible {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { window.toggleFullscreen() }
                    .accessibilityHidden(true)

                if let detail = playback.media.videoDetail {
                    Text(detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 5))
                        .padding(14)
                        .padding(.top, chrome.fullscreen ? 0 : 40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .opacity(chrome.visible ? 1 : 0)
                        .animation(fade, value: chrome.visible)
                        .allowsHitTesting(false)
                        .accessibilityHidden(!chrome.visible)
                }
            }

            if playback.item != nil {
                PlaybackHUD(playback: playback, library: library, chrome: chrome, window: window, compact: compactControls, preview: preview)
                    .frame(maxWidth: 690)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                    .opacity(chrome.visible ? 1 : 0)
                    .animation(fade, value: chrome.visible)
                    .allowsHitTesting(chrome.visible)
                    .accessibilityHidden(!chrome.visible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: "timeline-stage")
        .overlay { TimelinePreviewLayer(preview: preview) }
        .overlay(alignment: .top) { ShortcutFeedback(chrome: chrome) }
        .clipped()
        .onGeometryChange(for: Bool.self) { $0.size.width < 555 } action: { compactControls = $0 }
    }

    private var fade: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.17) }

    @ViewBuilder
    private var backdrop: some View {
        if let item = playback.item {
            switch playback.transport.status {
            case .idle, .loading:
                status { ProgressView("Opening media…").controlSize(.small) }
            case .failed(let message):
                status {
                    Label("Playback unavailable", systemImage: "exclamationmark.circle").font(.headline)
                    Text(message).foregroundStyle(.secondary)
                }
            case .stopped where item.format == .audio, .ended where item.format == .audio:
                MusicStage(item: item, media: playback.media, showsMetadata: chrome.visible)
            case .stopped:
                status { Label("Stopped", systemImage: "stop.fill") }
            case .ended:
                status { Label("Playback finished", systemImage: "checkmark.circle") }
            case .playing, .paused:
                if !playback.videoVisible {
                    MusicStage(item: item, media: playback.media, showsMetadata: chrome.visible)
                }
            }
        } else {
            status {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 29, weight: .light))
                    .foregroundStyle(FrameflowTheme.accent)
                Text("Choose a file from the queue").font(.headline)
            }
        }
    }

    private func status<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 11, content: content)
            .multilineTextAlignment(.center)
            .padding(FrameflowTheme.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MusicStage: View {
    let item: MediaItem
    let media: MediaPresentation
    let showsMetadata: Bool

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 360 || geometry.size.width < 500
            let layout = compact ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: 20))
            let artSize = compact ? min(146, geometry.size.width * 0.29) : min(244, geometry.size.height - 108)

            layout {
                cover
                    .frame(width: artSize, height: artSize)

                VStack(alignment: compact ? .leading : .center, spacing: 7) {
                    Text(media.title ?? item.url.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 23, weight: .semibold))
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("music-title")
                    let byline = [media.artist, media.album].compactMap { $0 }.joined(separator: "  ·  ")
                    if !byline.isEmpty {
                        Text(byline)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .accessibilityIdentifier("music-byline")
                    }
                }
                .opacity(showsMetadata ? 1 : 0)
                .accessibilityHidden(!showsMetadata)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(FrameflowTheme.background)
    }

    private var cover: some View {
        ZStack {
            FrameflowTheme.raised
            if let artwork = media.artwork {
                Image(decorative: artwork, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 45, weight: .ultraLight))
                    .foregroundStyle(FrameflowTheme.accent)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(.rect(cornerRadius: FrameflowTheme.corner))
        .overlay { RoundedRectangle(cornerRadius: FrameflowTheme.corner).strokeBorder(FrameflowTheme.border) }
    }
}

private struct ShortcutFeedback: View {
    let chrome: PlayerChrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let feedback = chrome.feedback {
                Text(feedback)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FrameflowTheme.accent)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(FrameflowTheme.surface.opacity(0.94), in: .capsule)
                    .overlay { Capsule().strokeBorder(FrameflowTheme.border) }
                    .padding(.top, chrome.fullscreen ? 16 : 52)
                    .transition(.opacity)
                    .accessibilityIdentifier("shortcut-feedback")
            }
        }
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: chrome.feedback != nil)
    }
}
