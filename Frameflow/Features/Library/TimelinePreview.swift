import Observation
import SwiftUI

enum TimelineMapping {
    static func timestamp(x: Double, width: Double, duration: Double, inset: Double = 7) -> Double? {
        guard x.isFinite, width.isFinite, duration.isFinite, duration > 0, width > inset * 2 else { return nil }
        return duration * min(1, max(0, (x - inset) / (width - inset * 2)))
    }

    static func bucket(_ timestamp: Double, duration: Double) -> Double {
        let step = 0.25
        return min(max(0, duration - 0.04), max(0, (timestamp / step).rounded() * step))
    }
}

@Observable
@MainActor
final class TimelinePreview {
    struct Frame {
        let image: CGImage
        let time: Double
    }

    private(set) var point: CGPoint?
    private(set) var frame: Frame?
    private(set) var timestamp = 0.0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var requestedItem: URL?
    @ObservationIgnored private var requestedTime: Double?
    @ObservationIgnored private let service: ThumbnailService

    init(service: ThumbnailService = .shared) { self.service = service }
    deinit { task?.cancel() }

    func hover(_ point: CGPoint, item: MediaItem, timestamp: Double, duration: Double) {
        self.point = point
        self.timestamp = timestamp
        let time = TimelineMapping.bucket(timestamp, duration: duration)
        guard requestedItem != item.id || requestedTime != time else { return }
        frame = nil
        requestedItem = item.id
        requestedTime = time
        generation &+= 1
        let request = generation
        task?.cancel()
        task = Task { [weak self, service] in
            do {
                try await Task.sleep(for: .milliseconds(55))
                let result = try await service.request(item, at: time, priority: .hover)
                guard !Task.isCancelled, let self, generation == request else { return }
                if let image = result?.image { frame = Frame(image: image, time: time) }
            } catch {}
        }
    }

    func hide() {
        generation &+= 1
        point = nil
        frame = nil
        requestedItem = nil
        requestedTime = nil
        task?.cancel()
        task = nil
    }
}

struct TimelinePreviewLayer: View {
    let preview: TimelinePreview

    var body: some View {
        GeometryReader { geometry in
            if let point = preview.point, let frame = preview.frame {
                let width = min(214.0, max(1, geometry.size.width - 16))
                let height = min(120.0, max(1, geometry.size.height - 52))
                let cardHeight = height + 29
                let x = min(max(point.x, width / 2 + 8), geometry.size.width - width / 2 - 8)
                let y = min(max(point.y - cardHeight / 2 - 9, cardHeight / 2 + 8),
                            max(cardHeight / 2 + 8, geometry.size.height - cardHeight / 2 - 8))
                VStack(spacing: 0) {
                    Image(decorative: frame.image, scale: 2)
                        .resizable().scaledToFit()
                        .frame(width: width, height: height)
                        .background(.black)
                    Text(MediaTime.label(preview.timestamp))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(FrameflowTheme.accent)
                    .frame(height: 29)
                }
                .background(FrameflowTheme.surface)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(FrameflowTheme.border) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Thumbnail preview at \(MediaTime.label(preview.timestamp))")
                .accessibilityIdentifier("timeline-preview")
                .position(x: x, y: y)
            }
        }
        .allowsHitTesting(false)
    }
}
