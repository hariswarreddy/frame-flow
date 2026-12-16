import Foundation
import XCTest
@testable import Frameflow

final class MediaIntakeTests: XCTestCase {
    func testFolderScanSortsFiltersAndDeduplicatesFiles() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let second = try write("Clip 2.MP4", in: folder)
        _ = try write("Clip 10.mkv", in: folder)
        _ = try write("Notes.txt", in: folder)
        _ = try write(".hidden.flac", in: folder)
        let nested = folder.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        _ = try write("nested.mp3", in: nested)

        let selection = try await MediaIntake.read([folder, second], includeHidden: false)
        XCTAssertEqual(selection.items.map(\.name), ["Clip 2.MP4", "Clip 10.mkv"])
        XCTAssertEqual(selection.skippedCount, 0)

        let includingHidden = try await MediaIntake.read([folder], includeHidden: true)
        XCTAssertTrue(includingHidden.items.contains { $0.name == ".hidden.flac" && $0.format == .audio })
    }

    func testUnavailableAndNonlocalSelectionsAreReported() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = try write("Track.opus", in: folder)
        let note = try write("Notes.txt", in: folder)
        let remote = try XCTUnwrap(URL(string: "https://example.invalid/video.mp4"))

        let selection = try await MediaIntake.read(
            [audio, note, folder.appendingPathComponent("Missing.mp4"), remote],
            includeHidden: false
        )

        XCTAssertEqual(selection.items.map(\.name), ["Track.opus"])
        XCTAssertEqual(selection.skippedCount, 3)
    }

    @MainActor
    func testHiddenMediaPreferencePersists() throws {
        let domain = "FrameflowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.includeHiddenMedia)
        settings.includeHiddenMedia = true
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertTrue(reloaded.includeHiddenMedia)
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func write(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data().write(to: url)
        return url
    }
}
