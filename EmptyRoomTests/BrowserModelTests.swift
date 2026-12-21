import EmptyRoomKit
import Foundation
import Testing
@testable import EmptyRoom

/// A class so each test's temp folders go in `deinit`: copies of the fixture raws otherwise pile up.
@MainActor @Suite final class BrowserModelTests {
    let fixtures = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
        ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
    let root = FileManager.default.temporaryDirectory.appending(path: "emptyroom-test-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: root) }

    func folder(copying names: [String]) throws -> URL {
        let dir = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let raw = fixtures.appending(path: "ILCE-7M2__DSC1066.ARW")
        for n in names { try FileManager.default.copyItem(at: raw, to: dir.appending(path: n)) }
        return dir
    }

    func opened(_ names: [String]) async throws -> (BrowserModel, URL) {
        let dir = try folder(copying: names)
        let model = BrowserModel(dataDirectory: DataDirectory(environment: ["EMPTYROOM_DATA_DIR": dir.path + "-data"]))
        model.open(dir)
        for _ in 0..<200 where model.photos.count != names.count { try await Task.sleep(for: .milliseconds(25)) }
        return (model, dir)
    }

    @Test func selectToggleExtend() async throws {
        let (m, _) = try await opened(["a.ARW", "b.ARW", "c.ARW", "d.ARW"])
        let u = m.photos.map(\.url)
        #expect(m.selectedPhoto == u[0] && m.selection == [u[0]])
        m.select(u[1])
        #expect(m.selection == [u[1]])
        m.toggle(u[3])
        #expect(m.selection == [u[1], u[3]] && m.selectedPhoto == u[3])
        m.toggle(u[3])
        #expect(m.selection == [u[1]] && m.selectedPhoto == u[1])
        m.select(u[0])
        m.extend(to: u[2])
        #expect(m.selection == Set(u[0...2]) && m.selectedPhoto == u[2])
    }

    @Test func rescanDropsRemovedSelection() async throws {
        let (m, dir) = try await opened(["a.ARW", "b.ARW", "c.ARW"])
        let u = m.photos.map(\.url)
        m.select(u[1])
        try FileManager.default.removeItem(at: u[1])
        for _ in 0..<200 where m.photos.count != 2 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(m.photos.count == 2)
        #expect(!m.selection.contains(u[1]))
        #expect(m.selectedPhoto != u[1] && m.selectedPhoto != nil)
        _ = dir
    }
}
