import Foundation
import Testing

@testable import EmptyRoomKit

struct LUTTests {
    static func identity3D(_ n: Int) -> String {
        var lines = ["LUT_3D_SIZE \(n)"]
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            lines.append([r, g, b].map { String(Float($0) / Float(n - 1)) }.joined(separator: " "))
        } } }
        return lines.joined(separator: "\n")
    }

    @Test func parsesA3DLutWithCommentsAndTitle() throws {
        let lut = try CubeLUT.parse("# made by hand\nTITLE \"x\"\n" + Self.identity3D(2) + "\n")
        #expect(lut.kind == .threeD && lut.size == 2 && lut.table.count == 24)
    }

    @Test func a3DTableKeepsRedFastest() throws {
        let lut = try CubeLUT.parse(Self.identity3D(3))
        // Row 1 is r=1, g=0, b=0.
        #expect(Array(lut.table[3..<6]) == [0.5, 0, 0])
        let cube = lut.cubeData(opacity: 1)
        let floats = cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(cube.dimension == 3 && Array(floats[4..<8]) == [0.5, 0, 0, 1])
    }

    @Test func a1DLutExpandsPerChannel() throws {
        let lut = try CubeLUT.parse("LUT_1D_SIZE 2\n0 1 0\n1 0 1\n")
        #expect(lut.kind == .oneD)
        let cube = lut.cubeData(opacity: 1)
        let f = cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        // Red and blue rise, green falls: lattice corner (r=1,g=0,b=0) is (1, 1, 0).
        let n = cube.dimension
        #expect(Array(f[(n - 1) * 4..<(n - 1) * 4 + 3]) == [1, 1, 0])
    }

    @Test func opacityMovesEachValueTowardTheLut() throws {
        let lut = try CubeLUT.parse("LUT_3D_SIZE 2\n" + String(repeating: "1 1 1\n", count: 8))
        let f = lut.cubeData(opacity: 0.5).data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(Array(f[0..<3]) == [0.5, 0.5, 0.5])
        #expect(Array(f[4..<7]) == [1, 0.5, 0.5])
    }

    @Test func the64CubeLimitIsInclusive() throws {
        let ok = "LUT_3D_SIZE 64\n"
        #expect(throws: CubeLUTError.wrongCount(expected: 262_144, found: 0)) { try CubeLUT.parse(ok) }
        #expect(throws: CubeLUTError.tooLarge(kind: "3D", size: 65, limit: 64)) { try CubeLUT.parse("LUT_3D_SIZE 65\n") }
    }

    @Test func badFilesSayWhy() {
        #expect(throws: CubeLUTError.noSize) { try CubeLUT.parse("0 0 0\n") }
        #expect(throws: CubeLUTError.bothSizes) { try CubeLUT.parse("LUT_1D_SIZE 2\nLUT_3D_SIZE 2\n") }
        #expect(throws: CubeLUTError.unsupportedDomain) { try CubeLUT.parse("DOMAIN_MAX 2 2 2\nLUT_1D_SIZE 2\n") }
        #expect(throws: CubeLUTError.badLine(2, "1 banana 0")) { try CubeLUT.parse("LUT_1D_SIZE 2\n1 banana 0\n") }
        #expect(throws: CubeLUTError.wrongCount(expected: 8, found: 1)) { try CubeLUT.parse("LUT_3D_SIZE 2\n0 0 0\n") }
        #expect(CubeLUTError.noSize.description.contains("LUT_3D_SIZE"))
    }

    @Test func addingCopiesGoodFilesAndReportsBadOnes() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let source = root.appending(path: "src", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Self.identity3D(2).write(to: source.appending(path: "a.cube"), atomically: true, encoding: .utf8)
        try "nope".write(to: source.appending(path: "b.cube"), atomically: true, encoding: .utf8)
        let library = LUTLibrary(folder: root.appending(path: "luts", directoryHint: .isDirectory))
        #expect(library.add([source]).added == ["a.cube"])
        let again = library.add([source.appending(path: "a.cube"), source.appending(path: "b.cube")])
        #expect(again.added == ["a 2.cube"])
        #expect(again.failed.map(\.file) == ["b.cube"] && again.failed[0].reason == CubeLUTError.noSize.description)
        #expect(library.names() == ["a 2.cube", "a.cube"])
    }

    @MainActor @Test func lutAndOpacityAreHistorySteps() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let photo = dir.appending(path: "a.arw")
        let session = EditSession(photo: photo, saveDelay: .seconds(3600))
        var next = session.settings
        next.values[LUTGroup.file] = .string("Teal Orange.cube")
        session.edit(next, label: "LUT: Teal Orange")
        next.values[LUTGroup.opacity] = .number(60)
        session.edit(next)
        session.flush()
        let reopened = EditSession(photo: photo)
        #expect(reopened.settings.string(LUTGroup.file) == "Teal Orange.cube")
        #expect(reopened.settings.number(LUTGroup.opacity) == 60)
        #expect(reopened.sidecar.history.map(\.label).contains("LUT: Teal Orange"))
        reopened.undo()
        #expect(reopened.settings.number(LUTGroup.opacity) == nil)
        #expect(reopened.settings.string(LUTGroup.file) == "Teal Orange.cube")
    }
}
