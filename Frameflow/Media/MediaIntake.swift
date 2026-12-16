import Foundation

struct MediaItem: Identifiable, Equatable, Sendable {
    let url: URL
    let format: MediaFormat

    let accessURL: URL
    let modified: Date?

    init(url: URL, format: MediaFormat, accessURL: URL? = nil, modified: Date? = nil) {
        self.url = url
        self.format = format
        self.accessURL = accessURL ?? url
        self.modified = modified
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
        .isDirectoryKey, .isRegularFileKey, .isPackageKey, .contentModificationDateKey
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
                    for child in try readFolder(url, scope: url, includeHidden: includeHidden) {
                        itemsByURL[child.id] = child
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

    static func related(to item: MediaItem, includeHidden: Bool) async throws -> [MediaItem] {
        let worker = Task.detached(priority: .utility) {
            let parent = item.url.deletingLastPathComponent()
            let anchor = item.accessURL
            let scoped = anchor.startAccessingSecurityScopedResource()
            defer { if scoped { anchor.stopAccessingSecurityScopedResource() } }
            // A file grant may leave dirname enumeration unavailable. Preserve the existing
            // security scope, including when it is a folder bookmark.
            let scope = anchor.standardizedFileURL == item.id ? nil : anchor
            return try readFolder(parent, scope: scope, includeHidden: includeHidden)
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func readFolder(_ folder: URL, scope: URL?, includeHidden: Bool) throws -> [MediaItem] {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants, .skipsPackageDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(resourceKeys),
                                                               options: options, errorHandler: { _, error in
            failure = error
            return false
        }) else { throw CocoaError(.fileReadNoPermission) }
        var items: [MediaItem] = []
        for case let child as URL in enumerator {
            try Task.checkCancellation()
            if let item = try? readItem(at: child, accessURL: scope ?? child) { items.append(item) }
        }
        if let failure { throw failure }
        return items
    }

    private static func readItem(at url: URL, accessURL: URL) throws -> MediaItem? {
        guard let format = MediaFormat(url: url) else { return nil }
        let values = try url.resourceValues(forKeys: resourceKeys)
        guard values.isRegularFile == true else { return nil }
        return MediaItem(url: url, format: format, accessURL: accessURL, modified: values.contentModificationDate)
    }
}
