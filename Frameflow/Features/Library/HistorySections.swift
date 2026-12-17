import SwiftUI

struct HistorySections: View {
    let history: PlaybackHistory
    let resumeEnabled: Bool
    let open: (HistoryEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if resumeEnabled && !history.continuing.isEmpty {
                section("Continue Watching", entries: Array(history.continuing.prefix(4)), resume: true)
            }
            section("Recently Played", entries: history.entries, resume: false)
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
    }

    private func section(_ title: String, entries: [HistoryEntry], resume: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: 3) {
                ForEach(entries) { entry in
                    HistoryRow(entry: entry, resume: resume, open: { open(entry) }, remove: { history.remove(entry.id) })
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    let resume: Bool
    let open: () -> Void
    let remove: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: entry.format == MediaFormat.audio.rawValue ? "waveform" : "film")
                        .frame(width: 22).foregroundStyle(FrameflowTheme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).lineLimit(1).truncationMode(.middle)
                        Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    if resume, let duration = entry.duration, duration > 0 {
                        ProgressView(value: min(entry.position, duration), total: duration)
                            .tint(FrameflowTheme.accent).frame(width: 49).accessibilityHidden(true)
                    }
                }
                .padding(8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(resume ? "Continue Watching \(entry.name)" : "Open \(entry.name)")
            .accessibilityValue(detail)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier((resume ? "continue-" : "recent-") + entry.name)

            Button("Remove from History", systemImage: "xmark.circle") { remove() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove from History")
                .padding(.trailing, 8)
        }
        .background(hovered ? FrameflowTheme.raised : FrameflowTheme.surface, in: .rect(cornerRadius: 7))
        .onHover { hovered = $0 }
    }

    private var detail: String {
        if resume { return entry.playbackDetail }
        let lastPlayed = "Last played \(entry.opened.formatted(date: .abbreviated, time: .shortened))"
        guard let duration = entry.duration, duration > 0 else { return lastPlayed }
        return "Duration \(MediaTime.label(duration)) · \(lastPlayed)"
    }
}
