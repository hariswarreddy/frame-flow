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
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var refinement: Task<Void, Never>?
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var item: MediaItem?
    @ObservationIgnored private var duration = 0.0
    @ObservationIgnored private var coarseTimes: [Double] = []
    @ObservationIgnored private var neighbors: [Double] = []
    @ObservationIgnored private var samplesScheduled = 0
    @ObservationIgnored private var latestTarget: Double?
    @ObservationIgnored private var lastAttempt: Double?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var playhead: () -> Double = { 0 }
    @ObservationIgnored private let service: ThumbnailService

    init(service: ThumbnailService = .shared) { self.service = service }
    deinit {
        indexTask?.cancel()
        refinement?.cancel()
        if let session { service.retireTimeline(session) }
    }

    func prepare(_ item: MediaItem?, duration: Double?, playhead: @escaping () -> Double) {
        guard let item, let duration, duration.isFinite, duration > 0 else { stopIndex(); return }
        if self.item == item, abs(self.duration - duration) < 0.25 { return }
        stopIndex()
        self.item = item
        self.duration = duration
        self.playhead = playhead
        session = UUID()

        let intervals = Int(min(30, max(8, ceil(duration / 6))))
        let end = max(0, duration - 0.04)
        let step = end / Double(intervals)
        // Take endpoints then bisect the gaps so the first few frames span the clip.
        var ordered = [0, intervals]
        var gaps = [(0, intervals)]
        while !gaps.isEmpty {
            let (low, high) = gaps.removeFirst()
            guard high - low > 1 else { continue }
            let mid = (low + high) / 2
            ordered.append(mid)
            gaps.append((low, mid))
            gaps.append((mid, high))
        }
        var seen = Set<Double>()
        coarseTimes = ordered.map { TimelineMapping.bucket(Double($0) * step, duration: duration) }
            .filter { seen.insert($0).inserted }
        samplesScheduled = 0
        startBackgroundWork()
    }

    func hover(_ point: CGPoint, item: MediaItem, timestamp: Double, duration: Double) {
        if self.item != item || session == nil { prepare(item, duration: duration, playhead: { timestamp }) }
        self.point = point
        self.timestamp = timestamp
        latestTarget = TimelineMapping.bucket(timestamp, duration: duration)
        refreshFrame()
        refineIfNeeded()
    }

    func hide() {
        revision &+= 1
        point = nil
        frame = nil
        latestTarget = nil
        lastAttempt = nil
        neighbors.removeAll()
        refinement?.cancel()
        refinement = nil
    }

    func stopIndex() {
        hide()
        indexTask?.cancel()
        indexTask = nil
        if let session { service.retireTimeline(session) }
        session = nil
        item = nil
        coarseTimes.removeAll()
    }

    private func refreshFrame() {
        guard point != nil, let session,
              let cached = service.cachedTimelineFrame(session: session, near: timestamp)
        else { return }
        if frame?.time != cached.time || frame?.image !== cached.image {
            frame = Frame(image: cached.image, time: cached.time)
        }
    }

    private func refineIfNeeded() {
        guard refinement == nil, let session, let item, let target = latestTarget, target != lastAttempt,
              service.cachedTimelineFrame(session: session, near: target)?.time != target
        else { return }
        lastAttempt = target
        let revision = self.revision
        refinement = Task { [weak self, service] in
            _ = try? await service.request(item, at: target, priority: .hover, session: session)
            guard !Task.isCancelled, self?.session == session, self?.revision == revision else { return }
            // Pick from the cache against the current cursor, never the finished request.
            self?.refreshFrame()
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled, let self, self.session == session, self.revision == revision else { return }
            refinement = nil
            if latestTarget == target {
                neighbors = [-0.25, 0.25].map { TimelineMapping.bucket(target + $0, duration: duration) }
                    .filter { $0 != target && service.cachedTimelineFrame(session: session, near: $0)?.time != $0 }
                startBackgroundWork()
            }
            refineIfNeeded()
        }
    }

    private func startBackgroundWork() {
        guard indexTask == nil, let item, let session else { return }
        indexTask = Task { [weak self, service] in
            while !Task.isCancelled, let next = self?.nextBackgroundSample() {
                if service.cachedTimelineFrame(session: session, near: next.time)?.time != next.time || next.coarse {
                    _ = try? await service.request(item, at: next.time, priority: .background,
                                                   session: session, coarse: next.coarse)
                }
                guard !Task.isCancelled, self?.session == session else { return }
                self?.refreshFrame()
                // Give the primary player and the foreground preview time between decodes.
                try? await Task.sleep(for: .milliseconds(180))
            }
            if self?.session == session { self?.indexTask = nil }
        }
    }

    private func nextBackgroundSample() -> (time: Double, coarse: Bool)? {
        if !neighbors.isEmpty, refinement == nil { return (neighbors.removeFirst(), false) }
        guard !coarseTimes.isEmpty else { return nil }
        samplesScheduled += 1
        let position = playhead()
        let index = samplesScheduled % 4 == 1
            ? coarseTimes.indices.min { abs(coarseTimes[$0] - position) < abs(coarseTimes[$1] - position) } ?? 0
            : 0
        return (coarseTimes.remove(at: index), true)
    }

}

struct TimelinePreviewLayer: View {
    let preview: TimelinePreview

    var body: some View {
        GeometryReader { geometry in
            if let point = preview.point {
                let width = min(214.0, max(1, geometry.size.width - 16))
                let height = min(120.0, max(1, geometry.size.height - 52))
                let cardHeight = (preview.frame == nil ? 0 : height) + 29
                let x = min(max(point.x, width / 2 + 8), geometry.size.width - width / 2 - 8)
                let y = min(max(point.y - cardHeight / 2 - 9, cardHeight / 2 + 8),
                            max(cardHeight / 2 + 8, geometry.size.height - cardHeight / 2 - 8))
                VStack(spacing: 0) {
                    if let frame = preview.frame {
                        Image(decorative: frame.image, scale: 2)
                            .resizable().scaledToFit()
                            .frame(width: width, height: height)
                            .background(.black)
                    }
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
