import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EmptyRoomKit

struct ExportTests {
    static let temp = FileManager.default.temporaryDirectory

    @Test func longEdgeNeverEnlarges() {
        let full = CGSize(width: 6000, height: 4000)
        #expect(JPEGExporter.targetSize(full: full, edge: .original) == full)
        #expect(JPEGExporter.targetSize(full: full, edge: .pixels(2048)) == CGSize(width: 2048, height: 1365))
        #expect(JPEGExporter.targetSize(full: full, edge: .pixels(9000)) == full)
        #expect(JPEGExporter.targetSize(full: CGSize(width: 3000, height: 4500), edge: .pixels(1500)) == CGSize(width: 1000, height: 1500))
    }

    @Test func planNamesAndConflicts() throws {
        let base = Self.temp.appending(path: "plan-\(UUID().uuidString)")
        let album = base.appending(path: "Trip")
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        try Data().write(to: album.appending(path: "A.jpg"))
        let photos = ["/x/A.ARW", "/x/B.ARW", "/y/B.DNG"].map { URL(filePath: $0) }
        let plan = ExportPlan(photos: photos, base: base, album: "Trip")
        #expect(plan.items.map(\.destination.lastPathComponent) == ["A.jpg", "B.jpg", "B-2.jpg"])
        #expect(plan.conflicts.map(\.destination.lastPathComponent) == ["A.jpg"])
        #expect(plan.resolved(.skip).count == 2)
        #expect(plan.resolved(.replace).count == 3)
        #expect(plan.resolved(.keepBoth).first?.destination.lastPathComponent == "A 2.jpg")
        #expect(ExportPlan.albums(in: base) == ["Trip"])
    }

    /// A Display P3 export embeds the Display P3 profile.
    @Test(arguments: RawDecoderTests.fixtures)
    func displayP3ExportEmbedsProfile(fixture: URL) throws {
        let out = Self.temp.appending(path: "export-\(UUID().uuidString)/p3.jpg")
        defer { try? FileManager.default.removeItem(at: out.deletingLastPathComponent()) }
        try JPEGExporter.export(
            photo: fixture, settings: .default, options: .init(quality: 80, longEdge: .pixels(512), colorSpace: .displayP3), to: out)
        let source = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        let exported = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(exported.colorSpace?.name == CGColorSpace.displayP3)
    }

    /// The export of a fixture matches the preview render scaled to the same size, carries
    /// capture date and camera from the raw, and is sRGB.
    @Test(arguments: RawDecoderTests.fixtures)
    func exportMatchesPreview(fixture: URL) throws {
        var values: [String: JSONValue] = [:]
        values["exposure"] = .number(0.5)
        let settings = DevelopSettings(values)
        let out = Self.temp.appending(path: "export-\(UUID().uuidString)/\(fixture.deletingPathExtension().lastPathComponent).jpg")
        defer { try? FileManager.default.removeItem(at: out.deletingLastPathComponent()) }
        try JPEGExporter.export(photo: fixture, settings: settings, options: .init(quality: 90, longEdge: .pixels(2048)), to: out)

        let source = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        let exported = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(exported.width, exported.height) == 2048)
        #expect(exported.colorSpace?.name == CGColorSpace.sRGB)
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let exif = try #require(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] != nil)
        let tiff = try #require(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        #expect(tiff[kCGImagePropertyTIFFModel] != nil)
        let rawSource = try #require(CGImageSourceCreateWithURL(fixture as CFURL, nil))
        let sourceProps = try #require(CGImageSourceCopyPropertiesAtIndex(rawSource, 0, nil) as? [CFString: Any])
        let sourceExif = try #require(sourceProps[kCGImagePropertyExifDictionary] as? [CFString: Any])
        if let lens = sourceExif[kCGImagePropertyExifLensModel] as? String {
            #expect(exif[kCGImagePropertyExifLensModel] as? String == lens)
        }

        let preview = try #require(PhotoRenderer.shared.render(at: fixture, settings: settings, scale: 0.5))
        let expected = try JPEGExporter.convert(preview, to: CGSize(width: exported.width, height: exported.height))
        // Compared at ~256 px, halving step by step (one big resample aliases): tone and colour must
        // agree. The renderer itself differs by 3 to 4 between scale 1 and 0.5 (raw decode at another
        // scale), so 5 is the bound.
        let a = GoldenTests.pixels(try Self.shrunk(exported)), b = GoldenTests.pixels(try Self.shrunk(expected))
        let mean = { () -> Double in
            var total = 0
            for i in stride(from: 0, to: a.count, by: 4) {
                for c in 0..<3 { total += abs(Int(a[i + c]) - Int(b[i + c])) }
            }
            return Double(total) / Double(a.count / 4 * 3)
        }()
        #expect(mean < 5.0, "mean channel difference \(mean)")
    }

    /// Capture date, camera, lens and GPS survive `metadata(of:)`; orientation and the source's
    /// pixel size do not (the exported pixels are already upright).
    @Test func metadataCopiesDateCameraLensAndGPS() throws {
        let url = Self.temp.appending(path: "meta-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let context = try #require(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: JPEGExporter.colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let pixels = try #require(context.makeImage())
        let source: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:05:01 10:20:30",
                kCGImagePropertyExifLensModel: "FE 24-70mm F2.8 GM",
                kCGImagePropertyExifPixelXDimension: 4,
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "SONY", kCGImagePropertyTIFFModel: "ILCE-7M2",
                kCGImagePropertyTIFFOrientation: 6,
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 38.7223, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 9.1393, kCGImagePropertyGPSLongitudeRef: "W",
            ],
        ]
        let sink = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(sink, pixels, source as CFDictionary)
        #expect(CGImageDestinationFinalize(sink))

        let copied = JPEGExporter.metadata(of: url)
        let exif = try #require(copied[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try #require(copied[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        let gps = try #require(copied[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:05:01 10:20:30")
        #expect(exif[kCGImagePropertyExifLensModel] as? String == "FE 24-70mm F2.8 GM")
        #expect(exif[kCGImagePropertyExifPixelXDimension] == nil)
        #expect(tiff[kCGImagePropertyTIFFModel] as? String == "ILCE-7M2")
        #expect(tiff[kCGImagePropertyTIFFOrientation] == nil)
        #expect(gps[kCGImagePropertyGPSLatitude] as? Double == 38.7223)
        #expect(gps[kCGImagePropertyGPSLongitude] as? Double == 9.1393)
        #expect(gps[kCGImagePropertyGPSLongitudeRef] as? String == "W")
    }

    /// DESIGN budget: a full-resolution a7 III JPEG export within 1.5 s (first export, cold renderer).
    @Test func fullResolutionExportSpeed() throws {
        let fixture = try #require(RawDecoderTests.fixtures.first { $0.lastPathComponent.contains("ILCE-7M2__DSC1066") })
        let out = Self.temp.appending(path: "speed-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: out) }
        let clock = ContinuousClock()
        let took = try clock.measure {
            try JPEGExporter.export(photo: fixture, settings: DevelopSettings(["exposure": .number(0.5)]),
                                    options: .init(quality: 90, longEdge: .original), to: out)
        }
        print("EXPORT-SPEED full-resolution a7 III export: \(took)")
        #expect(took < .milliseconds(1500))
    }

    static func shrunk(_ image: CGImage) throws -> CGImage {
        var image = image
        while max(image.width, image.height) > 400 {
            image = try JPEGExporter.convert(image, to: CGSize(width: image.width / 2, height: image.height / 2))
        }
        return image
    }

    @Test func preferencesRoundTrip() throws {
        let dir = Self.temp.appending(path: "prefs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ExportPreferences.load(from: dir) == ExportPreferences())
        let prefs = ExportPreferences(albumsPath: "/a", customFolder: "/b", album: "X", options: .init(quality: 70, longEdge: .pixels(1000)))
        try prefs.save(to: dir)
        #expect(ExportPreferences.load(from: dir) == prefs)
    }
}
