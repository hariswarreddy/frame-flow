import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Thumbnail: Sendable {
    let image: CGImage?
    let duration: Double?
}

struct ThumbnailStatistics: Sendable {
    var memoryHits = 0
    var diskHits = 0
    var extractions = 0
    var extractionSeconds = 0.0
}

private final class ThumbnailCancellation: @unchecked Sendable {
    let pointer: OpaquePointer

    init?() {
        guard let pointer = ffthumbnail_cancel_create() else { return nil }
        self.pointer = pointer
    }

    deinit { ffthumbnail_cancel_free(pointer) }
    func cancel() { ffthumbnail_cancel_request(pointer) }
}

private final class ThumbnailReader {
    let pointer: OpaquePointer
    private let url: URL
    private let scoped: Bool

    init?(item: MediaItem, cancel: ThumbnailCancellation, timeout: Int32) {
        let url = item.accessURL
        let scoped = url.startAccessingSecurityScopedResource()
        var duration = 0.0
        guard let pointer = ffthumbnail_reader_open(item.id.path, 448, cancel.pointer, timeout, &duration) else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.pointer = pointer
        self.url = url
        self.scoped = scoped
    }

    deinit {
        ffthumbnail_reader_free(pointer)
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
}

// The worker owns disk caching and decoding. Memory lookups can bypass the worker.
final class ThumbnailService: @unchecked Sendable {
    enum Priority { case hover, queue, background }

    static let shared = ThumbnailService(root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("Frameflow/Thumbnails-v1", isDirectory: true))

    private struct TimelineSample {
        let session: UUID
        let time: Double
        let coarse: Bool
    }

    private struct Entry {
        let result: Thumbnail
        let bytes: Int
        var used: UInt64
        var sample: TimelineSample?
    }

    private struct DiskEntry {
        let bytes: Int
        var used: Date
    }

    private let worker: OperationQueue
    private let root: URL?
    private let memoryLimit: Int
    private let diskLimit: Int
    private let memoryLock = NSLock()
    private var memory: [String: Entry] = [:]
    private var timelineKeys: Set<String> = []
    private var activeTimeline: UUID?
    private var timelineReader: ThumbnailReader?
    private var readerIdentity: String?
    private var memoryBytes = 0
    private var clock: UInt64 = 0
    private var disk: [String: DiskEntry]?
    private var diskBytes = 0
    private var counters = ThumbnailStatistics()

    init(root: URL?, memoryLimit: Int = 24 * 1024 * 1024, diskLimit: Int = 160 * 1024 * 1024) {
        self.root = root
        self.memoryLimit = memoryLimit
        self.diskLimit = diskLimit
        worker = OperationQueue()
        worker.name = "app.frameflow.thumbnails"
        worker.qualityOfService = .utility
        worker.maxConcurrentOperationCount = 1
    }

    func request(_ item: MediaItem, at seconds: Double, priority: Priority, session: UUID? = nil,
                 coarse: Bool = false) async throws -> Thumbnail? {
        try Task.checkCancellation()
        guard let cancel = ThumbnailCancellation() else { return nil }
        let operation = BlockOperation()
        operation.queuePriority = priority == .hover ? .veryHigh : priority == .queue ? .low : .veryLow
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                operation.addExecutionBlock {
                    let sample = session.map { TimelineSample(session: $0, time: seconds, coarse: coarse) }
                    let result = self.read(item, at: seconds, priority: priority, sample: sample, cancel: cancel)
                    continuation.resume(returning: result)
                }
                worker.addOperation(operation)
            }
        } onCancel: {
            // Leave the operation queued so its continuation is always resumed.
            // A cancelled decoder exits before it can open or cache any media.
            cancel.cancel()
        }
        try Task.checkCancellation()
        return result
    }

    func cachedTimelineFrame(session: UUID, near time: Double) -> (image: CGImage, time: Double)? {
        memoryLock.withLock {
            guard activeTimeline == session,
                  let nearest = timelineKeys.min(by: {
                      abs((memory[$0]?.sample?.time ?? .infinity) - time) <
                      abs((memory[$1]?.sample?.time ?? .infinity) - time)
                  }),
                  let entry = memory[nearest], let sample = entry.sample, let image = entry.result.image
            else { return nil }
            return (image, sample.time)
        }
    }

    func retireTimeline(_ session: UUID) {
        let operation = BlockOperation {
            let wasActive = self.memoryLock.withLock {
                guard self.activeTimeline == session else { return false }
                self.activeTimeline = nil
                self.timelineKeys.removeAll()
                return true
            }
            if wasActive {
                self.timelineReader = nil
                self.readerIdentity = nil
            }
        }
        operation.queuePriority = .veryHigh
        worker.addOperation(operation)
    }

    func statistics() async -> ThumbnailStatistics {
        await withCheckedContinuation { continuation in
            worker.addOperation { continuation.resume(returning: self.counters) }
        }
    }

    func clear() async {
        await withCheckedContinuation { continuation in
            let operation = BlockOperation {
                self.memoryLock.withLock {
                    self.memory.removeAll()
                    self.memoryBytes = 0
                    self.timelineKeys.removeAll()
                }
                self.timelineReader = nil
                self.readerIdentity = nil
                self.disk = nil
                self.diskBytes = 0
                if let root = self.root { try? FileManager.default.removeItem(at: root) }
                continuation.resume()
            }
            operation.queuePriority = .veryHigh
            worker.addOperation(operation)
        }
    }

    private func read(_ item: MediaItem, at seconds: Double, priority: Priority, sample: TimelineSample?, cancel: ThumbnailCancellation) -> Thumbnail? {
        guard !ffthumbnail_cancelled(cancel.pointer), item.url.isFileURL else { return nil }
        let scoped = item.accessURL.startAccessingSecurityScopedResource()
        defer { if scoped { item.accessURL.stopAccessingSecurityScopedResource() } }
        let path = item.id.path
        guard let file = try? FileManager.default.attributesOfItem(atPath: path),
              let size = file[.size] as? NSNumber,
              let modified = file[.modificationDate] as? Date else { return nil }

        let inode = (file[.systemFileNumber] as? NSNumber)?.stringValue ?? ""
        let device = (file[.systemNumber] as? NSNumber)?.stringValue ?? ""
        let displayWidth = item.format == .audio ? 0 : priority == .queue ? 144 : 448
        let displayHeight = priority == .queue ? 81 : 252
        let milliseconds = Int(max(0, min(seconds.isFinite ? seconds : 0, 31_536_000)) * 1000)
        let sourceIdentity = "nearest-v2:\(path.utf8.count):\(path):\(device):\(inode):\(size):\(modified.timeIntervalSinceReferenceDate.bitPattern):\(displayWidth)"
        let identity = "\(sourceIdentity):\(milliseconds)"
        if let sample {
            let identity = "\(sample.session):\(sourceIdentity)"
            if readerIdentity != identity {
                timelineReader = nil
                readerIdentity = identity
                memoryLock.withLock {
                    activeTimeline = sample.session
                    timelineKeys.removeAll()
                }
            }
        }
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()

        let cached = memoryLock.withLock { () -> Thumbnail? in
            guard var entry = memory[key] else { return nil }
            clock &+= 1
            entry.used = clock
            if let sample, entry.result.image != nil {
                if entry.sample?.session != sample.session || entry.sample?.coarse != true { entry.sample = sample }
                timelineKeys.insert(key)
            }
            memory[key] = entry
            return entry.result
        }
        if let cached {
            counters.memoryHits += 1
            return cached
        }
        loadDiskIndex()
        if let result = readDisk(key) {
            counters.diskHits += 1
            remember(result, key: key, sample: sample)
            return result
        }

        guard !ffthumbnail_cancelled(cancel.pointer) else { return nil }
        let started = ContinuousClock.now
        var frame = FFThumbnail()
        counters.extractions += 1
        let seconds = Double(milliseconds) / 1000
        let code: Int32
        if sample != nil {
            let timeout: Int32 = priority == .background ? 450 : 1500
            if timelineReader == nil { timelineReader = ThumbnailReader(item: item, cancel: cancel, timeout: timeout) }
            guard let reader = timelineReader else { return nil }
            code = ffthumbnail_reader_read(reader.pointer, seconds, Int32(displayWidth), Int32(displayHeight),
                                           cancel.pointer, timeout, &frame)
        } else {
            code = ffthumbnail_read(path, seconds, Int32(displayWidth), Int32(displayHeight), cancel.pointer, &frame)
        }
        let elapsed = started.duration(to: .now).components
        counters.extractionSeconds += Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        defer { ffthumbnail_free(&frame) }
        guard !ffthumbnail_cancelled(cancel.pointer), code >= 0 || frame.duration > 0 && priority == .queue else { return nil }

        let duration = frame.duration.isFinite && frame.duration > 0 ? frame.duration : nil
        let result = Thumbnail(image: Self.image(from: frame), duration: duration)
        guard result.image != nil || priority == .queue && duration != nil else { return nil }
        remember(result, key: key, sample: sample)
        writeDisk(result, key: key)
        return result
    }

    private static func image(from frame: FFThumbnail) -> CGImage? {
        guard let pixels = frame.pixels, frame.width > 0, frame.height > 0,
              let provider = CGDataProvider(data: Data(bytes: pixels, count: Int(frame.stride * frame.height)) as CFData) else {
            return nil
        }
        return CGImage(width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: Int(frame.stride),
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func remember(_ result: Thumbnail, key: String, sample: TimelineSample?) {
        let bytes = (result.image.map { $0.bytesPerRow * $0.height } ?? 0) + 256
        guard bytes <= memoryLimit else { return }
        memoryLock.withLock {
            clock &+= 1
            while memoryBytes + bytes > memoryLimit,
                  let oldest = memory.min(by: { first, second in
                      let firstCoarse = first.value.sample?.coarse == true && timelineKeys.contains(first.key)
                      let secondCoarse = second.value.sample?.coarse == true && timelineKeys.contains(second.key)
                      if firstCoarse != secondCoarse { return !firstCoarse }
                      return first.value.used < second.value.used
                  }) {
                memoryBytes -= oldest.value.bytes
                memory.removeValue(forKey: oldest.key)
                timelineKeys.remove(oldest.key)
            }
            memory[key] = Entry(result: result, bytes: bytes, used: clock, sample: sample)
            if sample != nil, result.image != nil { timelineKeys.insert(key) }
            memoryBytes += bytes
        }
    }

    private func loadDiskIndex() {
        guard disk == nil else { return }
        disk = [:]
        guard let root, diskLimit > 0 else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))) ?? []
        for url in urls where url.pathExtension == "thumb" {
            guard let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  let bytes = info.fileSize else { continue }
            disk?[url.deletingPathExtension().lastPathComponent] = DiskEntry(bytes: bytes, used: info.contentModificationDate ?? .distantPast)
            diskBytes += diskCost(bytes)
        }
        trimDisk()
    }

    private func diskURL(_ key: String) -> URL? { root?.appendingPathComponent(key + ".thumb") }

    private func readDisk(_ key: String) -> Thumbnail? {
        guard let entry = disk?[key], entry.bytes >= 8, entry.bytes < 1_000_000, let url = diskURL(key),
              let data = try? Data(contentsOf: url), data.count >= 8 else { return nil }
        let value = Double(bitPattern: data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) })
        let duration = value.isFinite && value > 0 ? value : nil
        var image: CGImage?
        if data.count > 8 {
            guard let source = CGImageSourceCreateWithData(Data(data.dropFirst(8)) as CFData, nil),
                  let decoded = CGImageSourceCreateImageAtIndex(source, 0, [
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { return nil }
            image = decoded
        }
        let now = Date()
        disk?[key]?.used = now
        if now.timeIntervalSince(entry.used) > 60 {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        }
        return Thumbnail(image: image, duration: duration)
    }

    private func writeDisk(_ result: Thumbnail, key: String) {
        guard diskLimit > 0, let url = diskURL(key) else { return }
        var bits = (result.duration ?? 0).bitPattern.littleEndian
        var data = withUnsafeBytes(of: &bits) { Data($0) }
        if let image = result.image {
            let jpeg = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return }
            data.append(jpeg as Data)
        }
        guard data.count <= diskLimit else { return }
        do {
            try data.write(to: url, options: .atomic)
            diskBytes -= (disk?[key]).map { diskCost($0.bytes) } ?? 0
            disk?[key] = DiskEntry(bytes: data.count, used: Date())
            diskBytes += diskCost(data.count)
            trimDisk()
        } catch {
            // Memory remains available when the disk cache can't be written.
        }
    }

    private func diskCost(_ bytes: Int) -> Int { max(4096, ((bytes + 4095) / 4096) * 4096) }

    private func trimDisk() {
        while diskBytes > diskLimit || (disk?.count ?? 0) > 4096, let oldest = disk?.min(by: { $0.value.used < $1.value.used }),
              let url = diskURL(oldest.key) {
            do { try FileManager.default.removeItem(at: url) }
            catch where FileManager.default.fileExists(atPath: url.path) { return }
            catch {}
            diskBytes -= diskCost(oldest.value.bytes)
            disk?.removeValue(forKey: oldest.key)
        }
    }
}
