import Foundation
import Testing
@testable import EmptyRoomKit

/// A class so each test's temp folders go in `deinit`: copies of the fixture raws otherwise pile up.
@Suite final class PhotoFolderTests {
    let fixtures = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
        ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
    let root = FileManager.default.temporaryDirectory.appending(path: "emptyroom-test-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: root) }

    func tempFolder() throws -> URL {
        let dir = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func listsOnlyARWs() throws {
        let dir = try tempFolder()
        let raw = fixtures.appending(path: "ILCE-7M2__DSC1066.ARW")
        try FileManager.default.copyItem(at: raw, to: dir.appending(path: "a.ARW"))
        for name in ["b.jpg", "c.txt", "d.JPEG"] {
            try Data([0]).write(to: dir.appending(path: name))
        }
        #expect(PhotoFolder.scan(dir).map(\.url.lastPathComponent) == ["a.ARW"])
    }

    @Test func sortsByCaptureTime() throws {
        let dir = try tempFolder()
        let raw = fixtures.appending(path: "ILCE-7M2__DSC1066.ARW")
        for name in ["a.ARW", "b.ARW"] { try FileManager.default.copyItem(at: raw, to: dir.appending(path: name)) }
        let photos = PhotoFolder.scan(dir)
        #expect(photos.count == 2)
        #expect(photos.map(\.captureDate) == photos.map(\.captureDate).sorted())
    }

    @Test func thumbnailsComeFromEmbeddedJPEGFast() throws {
        let urls = PhotoFolder.scan(fixtures).map(\.url)
        let start = ContinuousClock.now
        let thumbs = urls.compactMap { PhotoFolder.thumbnail(of: $0) }
        #expect(thumbs.count == urls.count)
        #expect(ContinuousClock.now - start < .milliseconds(500))
        #expect(thumbs.allSatisfy { max($0.width, $0.height) <= 240 })
    }

    @Test func reportsAddedFile() async throws {
        let dir = try tempFolder()
        var it = PhotoFolder.changes(in: dir).makeAsyncIterator()
        try Data([0]).write(to: dir.appending(path: "x.ARW"))
        #expect(await it.next() != nil)
    }

    @Test func reportsRemovedFile() async throws {
        let dir = try tempFolder()
        let file = dir.appending(path: "x.ARW")
        try Data([0]).write(to: file)
        var it = PhotoFolder.changes(in: dir).makeAsyncIterator()
        try FileManager.default.removeItem(at: file)
        #expect(await it.next() != nil)
    }

    @Test func fiveHundredPhotosScanAndThumbnailUnderTwoSeconds() throws {
        let dir = try tempFolder()
        let raw = fixtures.appending(path: "ILCE-7M2__DSC1066.ARW")
        for i in 0..<500 {
            try FileManager.default.copyItem(at: raw, to: dir.appending(path: String(format: "P%04d.ARW", i)))
        }
        let start = ContinuousClock.now
        let photos = PhotoFolder.scan(dir)
        let thumbs = PhotoFolder.thumbnails(of: photos.map(\.url))
        let elapsed = ContinuousClock.now - start
        #expect(photos.count == 500)
        #expect(thumbs.allSatisfy { $0 != nil })
        // The 2 s budget is for release (0.9 s measured); an unoptimised debug build is ~2.5x slower.
        #if DEBUG
        let budget = Duration.seconds(4)
        #else
        let budget = Duration.seconds(2)
        #endif
        #expect(elapsed < budget, "took \(elapsed)")
    }

    @Test func bookmarkRoundTrips() throws {
        let dir = try tempFolder()
        let store = FolderBookmark(directory: try tempFolder())
        #expect(store.resolve() == nil)
        try store.save(dir)
        #expect(store.resolve()?.standardizedFileURL.resolvingSymlinksInPath() == dir.standardizedFileURL.resolvingSymlinksInPath())
    }
}
