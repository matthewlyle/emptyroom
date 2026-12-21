import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import EmptyRoomKit

/// `LUTLibrary.shared` has one folder, so tests that point it somewhere hold this lock from the
/// moment they set it until they have rendered.
enum LUTFolderLock {
    private static let lock = NSLock()
    static func with<T>(_ folder: URL, _ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        LUTLibrary.shared.folder = folder
        return try body()
    }
}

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
        let cube = lut.cubeData()
        let floats = cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(cube.dimension == 3 && Array(floats[4..<8]) == [0.5, 0, 0, 1])
    }

    @Test func a1DLutExpandsPerChannel() throws {
        let lut = try CubeLUT.parse("LUT_1D_SIZE 2\n0 1 0\n1 0 1\n")
        #expect(lut.kind == .oneD)
        let cube = lut.cubeData()
        let f = cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        // Red and blue rise, green falls: lattice corner (r=1,g=0,b=0) is (1, 1, 0).
        let n = cube.dimension
        #expect(Array(f[(n - 1) * 4..<(n - 1) * 4 + 3]) == [1, 1, 0])
    }

    @Test func aWideDomainLoadsAndScalesTheLattice() throws {
        let lut = try CubeLUT.parse("DOMAIN_MIN -1 -1 -1\nDOMAIN_MAX 1.5 1.5 1.5\n" + Self.identity3D(2))
        #expect(lut.domainMin == SIMD3(repeating: -1) && lut.domainMax == SIMD3(repeating: 1.5))
        #expect(throws: CubeLUTError.badDomain) { try CubeLUT.parse("DOMAIN_MIN 1 1 1\nDOMAIN_MAX 1 1 1\n" + Self.identity3D(2)) }
    }

    // MARK: Rendering

    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Golden/LUTs", directoryHint: .isDirectory)

    static func render(_ colors: [SIMD3<Float>], lut: String, input: LUTInput, opacity: Double = 100) -> [SIMD3<Float>] {
        let settings = DevelopSettings([LUTGroup.file: .string(lut), LUTInput.settingsKey: .string(input.rawValue), LUTGroup.opacity: .number(opacity)])
        return LUTFolderLock.with(folder) { RenderPropertyTests.render(colors, settings, groups: [LUTGroup()]) }
    }

    static let colors: [SIMD3<Float>] = [
        [0.18, 0.18, 0.18], [0.02, 0.05, 0.4], [0.7, 0.3, 0.1], [0.05, 0.5, 0.2], [0.9, 0.9, 0.2], [1.8, 1.8, 1.8], [0.001, 0.001, 0.001],
        [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0],
    ]

    private static func worst(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>]) -> Double {
        zip(a, b).map { x, y in
            let (p, q) = (RenderPropertyTests.lab(x), RenderPropertyTests.lab(y))
            return ColorDifference.deltaE2000((p.x, p.y, p.z), (q.x, q.y, q.z))
        }.max() ?? 0
    }

    @Test(arguments: [LUTInput.srgb, .displayP3])
    func anIdentityLUTLeavesTheRenderUnchanged(input: LUTInput) {
        for file in ["Identity.cube", "Identity Wide.cube"] {
            let out = Self.render(Self.colors, lut: file, input: input)
            #expect(Self.worst(out, Self.colors) < 0.5, "\(file) in \(input)")
        }
    }

    /// A log input's identity LUT hands the log-encoded values on as Rec.709 code values.
    @Test(arguments: [LUTInput.slog3, .acescct])
    func anIdentityLUTOnALogInputOutputsTheLogCodeValuesAsRec709(input: LUTInput) {
        let neutral = Self.colors.prefix(7).filter { $0.x == $0.y && $0.y == $0.z }
        let out = Self.render(Array(neutral), lut: "Identity.cube", input: input)
        for (x, y) in zip(neutral, out) {
            let e: Double = input == .slog3
                ? (Double(x.x) >= 0.01125 ? (420 + log10((Double(x.x) + 0.01) / 0.19) * 261.5) / 1023 : (Double(x.x) * (171.2102946929 - 95) / 0.01125 + 95) / 1023)
                : (Double(x.x) <= 0.0078125 ? 10.5402377416545 * Double(x.x) + 0.0729055341958355 : (log2(Double(x.x)) + 9.72) / 17.52)
            #expect(abs(Double(y.x) - WorkingSpace.displayDecode(e)) < 0.002, "\(input) \(x.x) -> \(y.x)")
        }
    }

    @Test func opacityBlendsInTheOutputSpace() {
        // Half of a LUT that maps everything to white, in sRGB encoding: code value 0.5 + 0.5·e.
        let out = Self.render([[0.18, 0.18, 0.18]], lut: "White.cube", input: .srgb, opacity: 50)
        let expected = WorkingSpace.displayDecode((WorkingSpace.displayEncode(0.18) + 1) / 2)
        #expect(abs(Double(out[0].x) - expected) < 0.002)
        #expect(Self.render([[0.18, 0.18, 0.18]], lut: "White.cube", input: .srgb, opacity: 0)[0].x == 0.18)
    }
    @Test func the64CubeLimitIsInclusive() throws {
        let ok = "LUT_3D_SIZE 64\n"
        #expect(throws: CubeLUTError.wrongCount(expected: 262_144, found: 0)) { try CubeLUT.parse(ok) }
        #expect(throws: CubeLUTError.tooLarge(kind: "3D", size: 65, limit: 64)) { try CubeLUT.parse("LUT_3D_SIZE 65\n") }
    }

    @Test func badFilesSayWhy() {
        #expect(throws: CubeLUTError.noSize) { try CubeLUT.parse("0 0 0\n") }
        #expect(throws: CubeLUTError.bothSizes) { try CubeLUT.parse("LUT_1D_SIZE 2\nLUT_3D_SIZE 2\n") }
        #expect(throws: CubeLUTError.badDomain) { try CubeLUT.parse("DOMAIN_MAX 0 0 0\nLUT_1D_SIZE 2\n") }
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

    // MARK: Sony S-Log3 LUT

    /// Sony's SLog3SGamut3.CineToLC-709.cube (cached by `Tools/fixtures.sh`, not in git). Fed S-Log3 it
    /// gives a normal-contrast image, close to the unedited render's; fed as sRGB it is over-contrasted and clipped. `EMPTYROOM_LUT_SHOTS=<dir>` saves both.
    @Test func sonyLogLUTGivesNormalContrastOnTheA7II() throws {
        let luts = URL(filePath: NSHomeDirectory() + "/.cache/emptyroom-fixtures/luts", directoryHint: .isDirectory)
        let name = "SLog3SGamut3.CineToLC-709.cube"
        try #require(FileManager.default.fileExists(atPath: luts.appending(path: name).path), "Sony LUT not cached")
        let fixture = try #require(RawDecoderTests.fixtures.first { $0.lastPathComponent.contains("ILCE-7M2") })
        func render(_ input: LUTInput?) throws -> (spread: Double, image: CGImage) {
            var values: [String: JSONValue] = [:]
            if let input { values = [LUTGroup.file: .string(name), LUTInput.settingsKey: .string(input.rawValue)] }
            let image = try #require(LUTFolderLock.with(luts) { PhotoRenderer.shared.render(at: fixture, settings: DevelopSettings(values), scale: 0.125) })
            let px = GoldenTests.pixels(image)
            var luma: [Double] = []
            for i in stride(from: 0, to: px.count, by: 4) {
                let (r, g, b) = (Double(px[i]), Double(px[i + 1]), Double(px[i + 2]))
                luma.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
            }
            luma.sort()
            let spread: Double = (luma[luma.count * 95 / 100] - luma[luma.count * 5 / 100]) / 255
            return (spread, image)
        }
        let plain = try render(nil), log = try render(.slog3), flat = try render(.srgb)
        print("S-Log3 LUT 5–95% luma spread: none \(plain.spread), S-Log3 input \(log.spread), sRGB input \(flat.spread)")
        #expect(abs(log.spread - plain.spread) > 0.01, "the LUT changed nothing")
        #expect((0.6 * plain.spread...1.05 * plain.spread).contains(log.spread))
        if let dir = ProcessInfo.processInfo.environment["EMPTYROOM_LUT_SHOTS"] {
            for (label, r) in [("no-lut", plain), ("slog3", log), ("srgb-input", flat)] {
                let dest = try #require(CGImageDestinationCreateWithURL(
                    URL(filePath: dir).appending(path: "\(label).png") as CFURL, UTType.png.identifier as CFString, 1, nil))
                CGImageDestinationAddImage(dest, r.image, nil)
                CGImageDestinationFinalize(dest)
            }
        }
    }
}
