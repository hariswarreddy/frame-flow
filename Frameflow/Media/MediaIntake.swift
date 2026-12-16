import Foundation

struct MediaItem: Identifiable, Equatable, Sendable {
    let url: URL
    let format: MediaFormat

    let accessURL: URL

    init(url: URL, format: MediaFormat, accessURL: URL? = nil) {
        self.url = url
        self.format = format
        self.accessURL = accessURL ?? url
    }

    var id: URL { url.standardizedFileURL }
    var name: String { url.lastPathComponent }
}

struct MediaSelection: Equatable, Sendable {
    let items: [MediaItem]
    let skippedCount: Int
}

enum MediaIntake {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isPackageKey
    ]

    static func read(_ urls: [URL], includeHidden: Bool) async throws -> MediaSelection {
        let worker = Task.detached(priority: .userInitiated) {
            try scan(urls, includeHidden: includeHidden)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func scan(_ urls: [URL], includeHidden: Bool) throws -> MediaSelection {
        var itemsByURL: [URL: MediaItem] = [:]
        var skippedCount = 0

        for url in urls {
            try Task.checkCancellation()
            guard url.isFileURL else {
                skippedCount += 1
                continue
            }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

            do {
                let values = try url.resourceValues(forKeys: resourceKeys)
                if values.isDirectory == true, values.isPackage != true {
                    let children = try FileManager.default.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: Array(resourceKeys),
                        options: includeHidden ? [] : [.skipsHiddenFiles]
                    )
                    for child in children {
                        try Task.checkCancellation()
                        if let item = try? readItem(at: child, accessURL: url) {
                            itemsByURL[item.id] = item
                        }
                    }
                } else if let item = try readItem(at: url, accessURL: url) {
                    itemsByURL[item.id] = item
                } else {
                    skippedCount += 1
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                skippedCount += 1
            }
        }

        try Task.checkCancellation()
        let items = itemsByURL.values.sorted { first, second in
            let order = first.name.localizedStandardCompare(second.name)
            if order == .orderedSame { return first.url.path < second.url.path }
            return order == .orderedAscending
        }
        return MediaSelection(items: items, skippedCount: skippedCount)
    }

    private static func readItem(at url: URL, accessURL: URL) throws -> MediaItem? {
        guard let format = MediaFormat(url: url),
              try url.resourceValues(forKeys: resourceKeys).isRegularFile == true else {
            return nil
        }
        return MediaItem(url: url, format: format, accessURL: accessURL)
    }
}
