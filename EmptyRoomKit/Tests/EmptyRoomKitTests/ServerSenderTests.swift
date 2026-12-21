import Foundation
import Testing
@testable import EmptyRoomKit

/// A class so each test's temp folders go in `deinit`: copies of the fixture raws otherwise pile up.
@Suite final class ServerSenderTests {
    let fixtures = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
        ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")

    let root = FileManager.default.temporaryDirectory.appending(path: "emptyroom-test-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: root) }

    func temp() throws -> URL {
        let dir = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A copy of a fixture raw in a fresh Inbox, with a sidecar.
    func inboxPhoto(sidecar: String? = "{\"a\":1}") throws -> Photo {
        let inbox = try temp()
        let url = inbox.appending(path: "ILCE-7M2__DSC1066.ARW")
        try FileManager.default.copyItem(at: fixtures.appending(path: "ILCE-7M2__DSC1066.ARW"), to: url)
        if let sidecar { try Data(sidecar.utf8).write(to: SidecarFile.url(for: url)) }
        return Photo(url: url, captureDate: PhotoFolder.captureDate(of: url))
    }

    @Test func movesRawAndSidecarTogetherIntoYearAndDay() throws {
        let photo = try inboxPhoto(), library = try temp()
        let original = try Data(contentsOf: photo.url)
        let result = ServerSender.run([photo], to: library)
        guard case .sent(let url) = result[0] else { Issue.record("\(result)"); return }
        let day = Importer.dayFolder(photo.captureDate)
        #expect(url.deletingLastPathComponent().path == library.appending(path: "\(day.prefix(4))/\(day)").path)
        #expect(try Data(contentsOf: url) == original)
        #expect(try String(contentsOf: SidecarFile.url(for: url), encoding: .utf8) == "{\"a\":1}")
        #expect(!FileManager.default.fileExists(atPath: photo.url.path))
        #expect(!FileManager.default.fileExists(atPath: SidecarFile.url(for: photo.url).path))
    }

    @Test func nameClashKeepsBothAndPairsSidecarWithItsRaw() throws {
        let photo = try inboxPhoto(), library = try temp()
        let day = Importer.dayFolder(photo.captureDate)
        let folder = library.appending(path: "\(day.prefix(4))/\(day)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let taken = folder.appending(path: photo.url.lastPathComponent)
        try Data([1, 2, 3]).write(to: taken)
        guard case .sent(let url) = ServerSender.run([photo], to: library)[0] else { Issue.record("not sent"); return }
        #expect(url.lastPathComponent == "ILCE-7M2__DSC1066 2.ARW")
        #expect(try Data(contentsOf: taken) == Data([1, 2, 3]))
        #expect(FileManager.default.fileExists(atPath: SidecarFile.url(for: url).path))
    }

    @Test func failedCopyLeavesPhotoLocalAndNothingPartialOnServer() throws {
        let photo = try inboxPhoto(), library = try temp()
        let day = Importer.dayFolder(photo.captureDate)
        let folder = library.appending(path: "\(day.prefix(4))/\(day)")
        // A directory where the sidecar must go makes the second rename fail after the raw is placed.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let blocker = SidecarFile.url(for: folder.appending(path: photo.url.lastPathComponent))
        try FileManager.default.createDirectory(at: blocker.appending(path: "x"), withIntermediateDirectories: true)
        // That name is taken, so the send moves on to " 2": make that fail too by locking the folder.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        guard case .failed = ServerSender.run([photo], to: library)[0] else { Issue.record("expected failure"); return }
        #expect(FileManager.default.fileExists(atPath: photo.url.path))
        #expect(FileManager.default.fileExists(atPath: SidecarFile.url(for: photo.url).path))
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!left.contains { $0.hasSuffix(".partial") })
    }

    @Test func cancelStopsBeforeTheNextPhoto() throws {
        let a = try inboxPhoto(), b = try inboxPhoto(), library = try temp()
        var sent = 0
        let result = ServerSender.run([a, b], to: library, cancelled: { sent >= 1 }, progress: { _, _ in sent += 1 })
        guard case .sent = result[0] else { Issue.record("\(result)"); return }
        #expect(result[1] == .cancelled)
        #expect(FileManager.default.fileExists(atPath: b.url.path))
    }

    @Test func rerunAfterInterruptionDoesNotDuplicate() throws {
        let photo = try inboxPhoto(), library = try temp()
        // An earlier send placed both files but died before removing the local copies.
        let day = Importer.dayFolder(photo.captureDate)
        let folder = library.appending(path: "\(day.prefix(4))/\(day)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let there = folder.appending(path: photo.url.lastPathComponent)
        try FileManager.default.copyItem(at: photo.url, to: there)
        try FileManager.default.copyItem(at: SidecarFile.url(for: photo.url), to: SidecarFile.url(for: there))
        guard case .sent(let url) = ServerSender.run([photo], to: library)[0] else { Issue.record("not sent"); return }
        #expect(url == there)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
        #expect(!FileManager.default.fileExists(atPath: photo.url.path))
    }

    @Test func rerunAfterSidecarWasRemovedDoesNotCopyRawAgain() throws {
        let photo = try inboxPhoto(), library = try temp()
        let day = Importer.dayFolder(photo.captureDate)
        let folder = library.appending(path: "\(day.prefix(4))/\(day)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let there = folder.appending(path: photo.url.lastPathComponent)
        try FileManager.default.copyItem(at: photo.url, to: there)
        try FileManager.default.copyItem(at: SidecarFile.url(for: photo.url), to: SidecarFile.url(for: there))
        // The earlier send died after removing the local sidecar, before the raw.
        try FileManager.default.removeItem(at: SidecarFile.url(for: photo.url))
        guard case .sent(let url) = ServerSender.run([photo], to: library)[0] else { Issue.record("not sent"); return }
        #expect(url == there)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == [there.lastPathComponent, SidecarFile.url(for: there).lastPathComponent])
        #expect(!FileManager.default.fileExists(atPath: photo.url.path))
    }

    @Test func unmountedLibraryIsAClearError() {
        #expect(ServerSender.problem(library: nil) != nil)
        #expect(ServerSender.problem(library: URL(filePath: "/Volumes/nope-\(UUID().uuidString)"))?.contains("mounted") == true)
    }
}
