import AVFoundation
import ImageIO

struct MediaPresentation: Sendable {
    var title: String?
    var artist: String?
    var album: String?
    var artwork: CGImage?
    var videoDetail: String?

    static func load(_ item: MediaItem) async -> Self {
        let hasAccess = item.accessURL.startAccessingSecurityScopedResource()
        defer { if hasAccess { item.accessURL.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: item.url)
        var result = Self()

        if item.format == .video {
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let size = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let oriented = size.applying(transform)
                let dimensions = "\(Int(abs(oriented.width))) × \(Int(abs(oriented.height)))"
                let rate = (try? await track.load(.nominalFrameRate)) ?? 0
                result.videoDetail = rate > 0 ? "\(dimensions)  ·  \(rate.formatted(.number.precision(.fractionLength(0...2)))) fps" : dimensions
            }
            return result
        }

        guard let tags = try? await asset.load(.commonMetadata), !Task.isCancelled else { return result }
        result.title = await text(.commonIdentifierTitle, tags: tags)
        result.artist = await text(.commonIdentifierArtist, tags: tags)
        result.album = await text(.commonIdentifierAlbumName, tags: tags)

        if let cover = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await cover.load(.dataValue),
           !Task.isCancelled,
           let source = CGImageSourceCreateWithData(data as CFData, nil) {
            result.artwork = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary)
        }
        return result
    }

    private static func text(_ key: AVMetadataIdentifier, tags: [AVMetadataItem]) async -> String? {
        guard let tag = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: key).first,
              let value = try? await tag.load(.stringValue) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
