import Foundation
import Testing
@testable import EmptyRoomKit

/// A class so each test's temp folders go in `deinit`: copies of the fixture raws otherwise pile up.
@Suite final class ImporterTests {
    let fixtures = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
        ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
    let root = FileManager.default.temporaryDirectory.appending(path: "emptyroom-test-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: root) }

    func temp() throws -> URL {
        let dir = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A folder shaped like a card: `DCIM/100MSDCF` holding two raws and a JPEG.
    func makeCard() throws -> Card {
        let root = try temp()
        let shots = root.appending(path: "DCIM/100MSDCF")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        for name in ["ILCE-7M2__DSC1066.ARW", "ILCE-7M2__DSC1067.ARW"] {
            try FileManager.default.copyItem(
                at: fixtures.appending(path: "ILCE-7M2__DSC1066.ARW"), to: shots.appending(path: name))
        }
        try Data([0]).write(to: shots.appending(path: "DSC0011.JPG"))
        return Card(root: root, name: "CARD")
    }

    @Test func listsRawsUnderDCIM() throws {
        let card = try makeCard()
        #expect(card.hasDCIM)
        #expect(card.photos().map(\.url.lastPathComponent) == ["ILCE-7M2__DSC1066.ARW", "ILCE-7M2__DSC1067.ARW"])
        #expect(!Card(root: try temp()).hasDCIM)
    }

    @Test func copiesIntoDatedFolderAndSkipsOnSecondRun() throws {
        let card = try makeCard()
        let inbox = try temp(), data = try temp()
        let photos = card.photos()
        var ledger = ImportLedger(directory: data)
        let first = Importer.run(photos, into: inbox, ledger: &ledger)
        let copied = first.compactMap { if case .imported(let u) = $0 { u } else { nil } }
        #expect(copied.count == 2)
        for (photo, url) in zip(photos, copied) {
            #expect(url.deletingLastPathComponent().lastPathComponent == Importer.dayFolder(photo.captureDate))
            #expect(try Data(contentsOf: url) == Data(contentsOf: photo.url))
        }
        // A reloaded ledger still knows them.
        var reloaded = ImportLedger(directory: data)
        #expect(Importer.run(photos, into: inbox, ledger: &reloaded) == [.skipped, .skipped])
    }

    @Test func differentFileWithSameNameIsNotOverwritten() throws {
        let card = try makeCard()
        let inbox = try temp()
        let photo = card.photos()[0]
        let folder = inbox.appending(path: Importer.dayFolder(photo.captureDate))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = folder.appending(path: photo.url.lastPathComponent)
        try Data([1, 2, 3]).write(to: existing)
        var ledger = ImportLedger(directory: try temp())
        let result = Importer.run([photo], into: inbox, ledger: &ledger)
        guard case .imported(let url) = result[0] else { Issue.record("not imported"); return }
        #expect(url.lastPathComponent.contains(" 2."))
        #expect(try Data(contentsOf: existing) == Data([1, 2, 3]))
    }

    @Test func cardIsLeftUntouchedAndNoPartialsRemain() throws {
        let card = try makeCard()
        let before = try FileManager.default.subpathsOfDirectory(atPath: card.root.path).sorted()
        let inbox = try temp()
        var ledger = ImportLedger(directory: try temp())
        _ = Importer.run(card.photos(), into: inbox, ledger: &ledger)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: card.root.path).sorted() == before)
        let all = try FileManager.default.subpathsOfDirectory(atPath: inbox.path)
        #expect(!all.contains { $0.hasSuffix(".partial") })
    }

    @Test func unreadableSourceFailsWithoutRecording() throws {
        let card = try makeCard()
        let photo = card.photos()[0]
        try FileManager.default.removeItem(at: photo.url)
        var ledger = ImportLedger(directory: try temp())
        let result = Importer.run([photo], into: try temp(), ledger: &ledger)
        guard case .failed = result[0] else { Issue.record("expected failure"); return }
        #expect(!ledger.contains(photo))
    }

    @Test func inboxDefaultsThenFollowsSetting() throws {
        let data = try temp()
        let setting = InboxSetting(directory: data)
        #expect(setting.url.path == NSHomeDirectory() + "/Pictures/EmptyRoom Inbox")
        let chosen = try temp()
        try setting.set(chosen)
        #expect(setting.url.path == chosen.path)
    }
}
