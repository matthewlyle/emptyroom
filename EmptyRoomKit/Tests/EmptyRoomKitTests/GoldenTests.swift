import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EmptyRoomKit

/// Renders every fixture with every case in `Tests/Golden/*.json` and compares it to
/// `Tests/Golden/<fixture>-<case>.png`. `EMPTYROOM_UPDATE_GOLDEN=1` rewrites the stored images.
struct GoldenTests {
    struct Case: Decodable, CustomTestStringConvertible {
        var name: String
        /// Fixture file stem this case runs on; every fixture when absent.
        var fixture: String?
        var scale: Double
        /// `[x, y, width, height]` in rendered pixels: only this part is stored and compared, for 1:1 cases.
        var crop: [Double]?
        var settings: DevelopSettings?
        /// A bundled preset, path relative to the preset packs folder (`EMPTYROOM_PRESETS_DIR`, default
        /// `~/Photos/LR Presets`). The packs are never committed, so the case is skipped where they're absent.
        var preset: String?
        var testDescription: String { name }
    }

    static let goldenDir = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Golden")
    static let cases: [Case] = {
        let files = (try? FileManager.default.contentsOfDirectory(at: goldenDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
            .compactMap { try? JSONDecoder().decode(Case.self, from: Data(contentsOf: $0)) }
    }()

    static let pairs: [(URL, Case)] = RawDecoderTests.fixtures.flatMap { fixture in
        cases.filter { $0.fixture == nil || $0.fixture == fixture.deletingPathExtension().lastPathComponent }
            .map { (fixture, $0) }
    }

    static func pixels(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        data.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: PhotoRenderer.displayColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return data
    }

    @Test(arguments: pairs)
    func matchesGolden(fixture: URL, golden: Case) throws {
        let name = fixture.deletingPathExtension().lastPathComponent
        LUTLibrary.shared.folder = Self.goldenDir.appending(path: "LUTs", directoryHint: .isDirectory)
        var settings = golden.settings ?? DevelopSettings()
        if let preset = golden.preset {
            let url = LightroomPresetTests.packsDir.appending(path: preset)
            guard FileManager.default.fileExists(atPath: url.path) else {
                print("golden \(name)-\(golden.name): skipped, preset packs not found")
                return
            }
            settings = try LightroomPreset.parse(contentsOf: url).settings
        }
        let png = Self.goldenDir.appending(path: "\(name)-\(golden.name).png")
        var image = try #require(PhotoRenderer.shared.render(at: fixture, settings: settings, scale: golden.scale))
        if let c = golden.crop, c.count == 4 {
            image = try #require(image.cropping(to: CGRect(x: c[0], y: c[1], width: c[2], height: c[3])))
        }

        if ProcessInfo.processInfo.environment["EMPTYROOM_UPDATE_GOLDEN"] == "1" {
            let dest = try #require(CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, image, nil)
            #expect(CGImageDestinationFinalize(dest))
            return
        }

        let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil), "no golden \(png.lastPathComponent)")
        let stored = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(stored.width == image.width && stored.height == image.height)
        guard stored.width == image.width, stored.height == image.height else { return }
        let a = Self.pixels(stored), b = Self.pixels(image)
        var total = 0
        for i in a.indices { total += abs(Int(a[i]) - Int(b[i])) }
        let mean = Double(total) / Double(a.count)
        print("golden \(name)-\(golden.name): mean difference \(String(format: "%.4f", mean)) / 255")
        #expect(mean < 1.0)
    }

    /// Fit view and 1:1 must give the same look, scaled. Decoding at a fit scale already differs a little from
    /// shrinking the 1:1 decode, so compare what the edit does at each scale: the change from the default render,
    /// at a fit scale and at 1:1 shrunk to its size.
    @Test(arguments: RawDecoderTests.fixtures)
    func fitScaleMatchesOneToOneShrunk(fixture: URL) throws {
        let json = #"{"Exposure2012": 0.5, "Contrast2012": 20, "Sharpness": 80, "SharpenRadius": 1.5, "LuminanceSmoothing": 40, "ColorNoiseReduction": 40}"#
        let edited = try JSONDecoder().decode(DevelopSettings.self, from: Data(json.utf8))
        func render(_ settings: DevelopSettings, _ scale: Double) throws -> CGImage {
            try #require(PhotoRenderer.shared.render(at: fixture, settings: settings, scale: scale))
        }
        let fit = try render(edited, 0.25), fitBase = try render(.default, 0.25)
        func shrunk(_ image: CGImage) throws -> [UInt8] {
            let ctx = try #require(CGContext(
                data: nil, width: fit.width, height: fit.height, bitsPerComponent: 8, bytesPerRow: fit.width * 4,
                space: PhotoRenderer.displayColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.interpolationQuality = CGInterpolationQuality.high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: fit.width, height: fit.height))
            return Self.pixels(try #require(ctx.makeImage()))
        }
        let full = try shrunk(try render(edited, 1)), fullBase = try shrunk(try render(.default, 1))
        let fitPx = Self.pixels(fit), fitBasePx = Self.pixels(fitBase)
        var total = 0
        for i in fitPx.indices {
            total += abs((Int(fitPx[i]) - Int(fitBasePx[i])) - (Int(full[i]) - Int(fullBase[i])))
        }
        let mean = Double(total) / Double(fitPx.count)
        print("fit vs 1:1 shrunk \(fixture.lastPathComponent): edit effect differs by \(String(format: "%.4f", mean)) / 255")
        #expect(mean < 5.0)  // measured 0.9-3.8; a radius left unscaled lands well above
    }
}
