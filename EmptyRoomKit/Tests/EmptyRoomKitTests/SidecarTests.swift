import Foundation
import Testing
@testable import EmptyRoomKit

private func s(_ pairs: [String: Double]) -> DevelopSettings {
    DevelopSettings(pairs.mapValues { .number($0) })
}

private func tempPhoto(_ bytes: [UInt8] = [1, 2, 3, 4]) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appending(path: "DSC00001.ARW")
    try Data(bytes).write(to: url)
    return url
}

struct SidecarTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func roundTripsThroughJSON() throws {
        var a = Sidecar(date: t0)
        a.record(s(["Exposure2012": 0.35]), label: "Exposure +0.35", date: t0)
        a.record(s(["Exposure2012": 0.35, "Contrast2012": 15]), label: "Contrast +15", date: t0)
        a.addSnapshot(name: "Warm", date: t0)
        a.undo()
        let data = try SidecarFile.encode(a)
        #expect(SidecarFile.decode(data) == .loaded(a))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["format"] as? Int == 1)
        #expect(json["cursor"] as? Int == 1)
        #expect((json["history"] as? [Any])?.count == 3)
    }

    @Test func undoRedoAndBranching() {
        var a = Sidecar(date: t0)
        a.record(s(["A": 1]), label: "A", date: t0)
        a.record(s(["A": 2]), label: "B", date: t0)
        a.undo()
        #expect(a.current == s(["A": 1]) && a.canRedo)
        a.redo()
        #expect(a.current == s(["A": 2]) && !a.canRedo)
        a.jump(to: 0)
        #expect(a.current == .default && !a.canUndo)
        a.record(s(["C": 3]), label: "C", date: t0) // from step 0: drops A and B
        #expect(a.history.map(\.label) == ["Original", "C"])
        #expect(!a.canRedo)
    }

    @Test func snapshotApplyIsAStep() {
        var a = Sidecar(date: t0)
        a.record(s(["A": 1]), label: "A", date: t0)
        a.addSnapshot(name: "One", date: t0)
        a.record(s(["A": 5]), label: "A", date: t0)
        a.applySnapshot(a.snapshots[0].id, date: t0)
        #expect(a.current == s(["A": 1]))
        #expect(a.history.last?.label == "Snapshot: One")
        a.undo()
        #expect(a.current == s(["A": 5]))
    }

    @MainActor @Test func newerFormatAndCorruptAreNotOverwritten() throws {
        let newer = Data(#"{"format":2,"current":{"Exposure2012":1},"history":"???"}"#.utf8)
        #expect(SidecarFile.decode(newer) == .newer(format: 2, current: s(["Exposure2012": 1])))
        for bad in ["not json", #"{"format":1}"#, #"{"format":1,"current":{},"history":[],"cursor":0}"#] {
            guard case .unreadable = SidecarFile.decode(Data(bad.utf8)) else { Issue.record("\(bad)"); continue }
        }

        for (text, notice) in [(String(decoding: newer, as: UTF8.self), true), ("garbage", false)] {
            let photo = try tempPhoto()
            try Data(text.utf8).write(to: SidecarFile.url(for: photo))
            let session = EditSession(photo: photo)
            #expect(session.isReadOnly)
            #expect((session.notice == .newerFormat(2)) == notice)
            session.edit(s(["Exposure2012": 2]))
            session.flush()
            #expect(try Data(contentsOf: SidecarFile.url(for: photo)) == Data(text.utf8))
        }
    }
}

@MainActor
struct EditSessionTests {
    @Test func oneDragIsOneStepAndPersists() throws {
        let photo = try tempPhoto()
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let session = EditSession(photo: photo, now: { clock })
        for v in [0.1, 0.2, 0.35] {
            clock += 0.1
            session.edit(s(["Exposure2012": v]))
        }
        #expect(session.sidecar.history.map(\.label) == ["Original", "Exposure +0.35"])
        clock += 0.1
        session.edit(s(["Exposure2012": 0.35, "Contrast2012": 15])) // another slider: new step
        #expect(session.sidecar.history.map(\.label) == ["Original", "Exposure +0.35", "Contrast +15"])
        clock += 5
        session.edit(s(["Exposure2012": 0.35, "Contrast2012": 20])) // same slider after a pause: new step
        #expect(session.sidecar.history.count == 4)

        session.flush() // quitting mid-drag
        let reopened = EditSession(photo: photo)
        // Dates are stored to the second.
        #expect(reopened.sidecar.history.map(\.label) == session.sidecar.history.map(\.label))
        #expect(reopened.sidecar.cursor == session.sidecar.cursor)
        #expect(reopened.settings == s(["Exposure2012": 0.35, "Contrast2012": 20]))
    }

    @Test func undoThenEditDropsRedo() throws {
        let session = EditSession(photo: try tempPhoto())
        session.edit(s(["Exposure2012": 1]))
        session.edit(s(["Exposure2012": 1, "Contrast2012": 10]))
        session.undo()
        #expect(session.settings == s(["Exposure2012": 1]) && session.canRedo)
        session.edit(s(["Exposure2012": 1, "Highlights2012": -20]))
        #expect(!session.canRedo)
        #expect(session.sidecar.history.map(\.label) == ["Original", "Exposure +1.00", "Highlights -20"])
        session.jump(to: 1)
        #expect(session.settings == s(["Exposure2012": 1]))
    }

    @Test func rawBytesAndDateNeverChange() throws {
        let photo = try tempPhoto()
        let before = try FileManager.default.attributesOfItem(atPath: photo.path)
        let session = EditSession(photo: photo)
        session.edit(s(["Exposure2012": 1]))
        session.addSnapshot(name: "x")
        session.flush()
        let after = try FileManager.default.attributesOfItem(atPath: photo.path)
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(try Data(contentsOf: photo) == Data([1, 2, 3, 4]))
        #expect(FileManager.default.fileExists(atPath: photo.path + ".emptyroom"))
    }

    @Test func unchangedPhotoWritesNothing() throws {
        let photo = try tempPhoto()
        let session = EditSession(photo: photo)
        session.flush()
        #expect(!FileManager.default.fileExists(atPath: SidecarFile.url(for: photo).path))
    }
}
