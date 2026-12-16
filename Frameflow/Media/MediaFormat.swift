import Foundation
import UniformTypeIdentifiers

enum MediaFormat: String, Sendable {
    case audio
    case video

    private static let audioExtensions: Set<String> = [
        "aac", "aif", "aiff", "alac", "ape", "flac", "m4a", "mp3", "oga", "ogg", "opus", "wav", "wma"
    ]
    private static let videoExtensions: Set<String> = [
        "avi", "flv", "m2ts", "m4v", "mkv", "mov", "mp4", "mpeg", "mpg", "mts", "ogv", "ts", "webm", "wmv"
    ]

    static var pickerTypes: [UTType] {
        let extensions = audioExtensions.union(videoExtensions).sorted()
        return [.audio, .movie] + extensions.compactMap { UTType(filenameExtension: $0) }
    }

    init?(url: URL) {
        let pathExtension = url.pathExtension.lowercased()
        if Self.audioExtensions.contains(pathExtension) {
            self = .audio
        } else if Self.videoExtensions.contains(pathExtension) {
            self = .video
        } else if let type = UTType(filenameExtension: pathExtension), type.conforms(to: .audio) {
            self = .audio
        } else if let type = UTType(filenameExtension: pathExtension), type.conforms(to: .movie) {
            self = .video
        } else {
            return nil
        }
    }
}
