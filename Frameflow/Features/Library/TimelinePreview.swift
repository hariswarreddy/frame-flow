import Observation
import SwiftUI

enum TimelineMapping {
    static func timestamp(x: Double, width: Double, duration: Double, inset: Double = 8) -> Double? {
        guard x.isFinite, width.isFinite, duration.isFinite, duration > 0, width > inset * 2 else { return nil }
        return duration * min(1, max(0, (x - inset) / (width - inset * 2)))
    }

    static func bucket(_ timestamp: Double, duration: Double) -> Double {
        let step = max(0.5, (duration / 600).rounded(.up) * 0.5)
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
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var requestedItem: URL?
    @ObservationIgnored private var requestedTime: Double?
    @ObservationIgnored private let service: ThumbnailService

    init(service: ThumbnailService = .shared) { self.service = service }
    deinit { task?.cancel() }

    func hover(_ point: CGPoint, item: MediaItem, timestamp: Double, duration: Double) {
        self.point = point
        let time = TimelineMapping.bucket(timestamp, duration: duration)
        if requestedItem != item.id {
            frame = nil
        } else if requestedTime == time {
            return
        }
        requestedItem = item.id
        requestedTime = time
        task?.cancel()
        task = Task { [weak self, service] in
            do {
                try await Task.sleep(for: .milliseconds(55))
                let result = try await service.request(item, at: time, priority: .hover)
                try Task.checkCancellation()
                if let image = result?.image {
                    self?.frame = Frame(image: image, time: time)
                } else {
                    self?.frame = nil
                }
            } catch {}
        }
    }

    func hide() {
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
                    Image(decorative: frame.image, scale: 1)
                        .resizable().scaledToFit()
                        .frame(width: width, height: height)
                        .background(.black)
                    Text(Duration.seconds(frame.time).formatted(
                        .time(pattern: frame.time >= 3600 ? .hourMinuteSecond : .minuteSecond)
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(FrameflowTheme.accent)
                    .frame(height: 29)
                }
                .background(FrameflowTheme.surface)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(FrameflowTheme.border) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Thumbnail preview at \(Duration.seconds(frame.time).formatted(.time(pattern: .minuteSecond)))")
                .accessibilityIdentifier("timeline-preview")
                .position(x: x, y: y)
            }
        }
        .allowsHitTesting(false)
    }
}
