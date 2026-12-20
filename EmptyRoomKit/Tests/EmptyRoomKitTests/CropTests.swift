import CoreImage
import Foundation
import Testing
@testable import EmptyRoomKit

struct CropTests {
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    static let size = CGSize(width: 600, height: 400)

    @Test func orientationOperationsMatchEXIF() {
        var o = CropOrientation()
        o = o.rotatedRight
        #expect(o.exif == 6)
        #expect(o.rotatedRight.rotatedRight.rotatedRight == CropOrientation())
        #expect(CropOrientation().rotatedLeft.exif == 8)
        #expect(CropOrientation().flippedHorizontally.exif == 2)
        // Flipping a rotated photo flips what is on screen: rotate right then flip = EXIF 5 (transpose's mirror image).
        #expect(CropOrientation().rotatedRight.flippedHorizontally.exif == 5)
        for exif in 1...8 { #expect(CropOrientation(exif: exif).exif == exif) }
        #expect(CropOrientation(exif: 6).orientedSize(Self.size) == CGSize(width: 400, height: 600))
    }

    @Test func frameRoundTripsThroughSettings() {
        var settings = DevelopSettings()
        let frame = CropFrame(imageSize: Self.size, center: CGPoint(x: 300, y: 200), size: CGSize(width: 300, height: 240), angle: 2)
        frame.write(to: &settings)
        #expect(settings.flag("HasCrop"))
        #expect(settings.number("CropAngle") == -2)
        var level = DevelopSettings()
        CropFrame(imageSize: Self.size, center: CGPoint(x: 300, y: 200), size: CGSize(width: 300, height: 240)).write(to: &level)
        #expect(level.number("CropLeft") == 0.25 && level.number("CropBottom") == 0.8)
        let back = CropFrame(settings, imageSize: Self.size)
        #expect(abs(back.size.height - 240) < 1e-9 && abs(back.size.width - 300) < 1e-9 && back.center == frame.center && back.angle == 2)
        CropFrame.full(Self.size).write(to: &settings)
        #expect(settings.values.isEmpty)
    }

    /// Lightroom's export of the kit's `crop-straighten-5` (0.1…0.9 each way, `CropAngle` 5) on a 6000x4000 raw is 5061x2770.
    @Test func lightroomsStraightenedWindowIsTheRotatedDiagonal() {
        let settings = DevelopSettings([
            "HasCrop": .bool(true), "CropLeft": .number(0.1), "CropTop": .number(0.1), "CropRight": .number(0.9),
            "CropBottom": .number(0.9), "CropAngle": .number(5),
        ])
        let frame = CropFrame(settings, imageSize: CGSize(width: 6000, height: 4000))
        #expect(abs(frame.outputSize.width - 5061) <= 1 && abs(frame.outputSize.height - 2770) <= 1)
        #expect(frame.angle == -5)
        var back = DevelopSettings()
        frame.write(to: &back)
        #expect(abs((back.number("CropLeft") ?? 0) - 0.1) < 1e-9 && abs((back.number("CropBottom") ?? 0) - 0.9) < 1e-9)
    }

    @Test func rotatingAndFlippingTheFrameKeepsItOverTheSameContent() {
        let frame = CropFrame(imageSize: Self.size, center: CGPoint(x: 100, y: 50), size: CGSize(width: 80, height: 40), angle: 3)
        let right = frame.rotatedRight
        #expect(right.imageSize == CGSize(width: 400, height: 600))
        #expect(right.center == CGPoint(x: 350, y: 100))
        #expect(right.rotatedLeft == frame)
        #expect(frame.flippedHorizontally.center == CGPoint(x: 500, y: 50))
        #expect(frame.flippedHorizontally.angle == -3)
        #expect(right.fits)
    }

    @Test func straighteningShrinksTheWindowInsideThePhoto() {
        let f = CropFrame.full(Self.size).straightened(to: 10)
        #expect(f.fits)
        #expect(f.size.width < 600 && f.size.height < 400)
        #expect(f.size.width / f.size.height - 1.5 < 1e-6)
        #expect(CropFrame.full(Self.size).straightened(to: 90).angle == 45)
    }

    @Test func draggingStopsAtThePhotoEdge() {
        let f = CropFrame(imageSize: Self.size, center: CGPoint(x: 300, y: 200), size: CGSize(width: 200, height: 200))
        #expect(abs(f.moved(by: CGSize(width: 1000, height: 0)).center.x - 500) < 1e-3)
        let grown = f.resized(handle: (1, 1), by: CGSize(width: 1000, height: 1000))
        #expect(grown.fits)
        #expect(grown.size.height <= 400 + 1e-6)
        let locked = f.resized(handle: (1, 0), by: CGSize(width: 50, height: 0), ratio: 1)
        #expect(abs(locked.size.width - locked.size.height) < 1e-6)
        #expect(locked.size.width == 250)
    }

    @Test func aspectFitsLargestWindow() {
        let f = CropFrame.full(Self.size).fitted(ratio: 4.0 / 5.0)
        #expect(abs(f.size.height - 400) < 1e-3)
        #expect(abs(f.size.width - 320) < 1e-3)
        #expect(f.center == CGPoint(x: 300, y: 200))
    }

    @Test func levelToolStraightensTheDrawnHorizon() {
        // A horizon sinking 5° to the right needs the photo turned counterclockwise.
        let drop = tan(5.0 * .pi / 180) * 300
        #expect(abs(CropFrame.levelAngle(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 300, y: drop)) + 5) < 1e-9)
        #expect(abs(CropFrame.levelAngle(from: CGPoint(x: 300, y: drop), to: CGPoint(x: 0, y: 0)) + 5) < 1e-9)
    }

    /// A white dot at the photo point the window's top right corner covers lands at the output's top right.
    @Test func straightenedRenderPlacesPhotoContentWhereTheFrameShows() throws {
        var settings = DevelopSettings()
        let frame = CropFrame(imageSize: Self.size, center: CGPoint(x: 300, y: 200), size: CGSize(width: 200, height: 100), angle: 10)
        frame.write(to: &settings)
        let corner = frame.corners[1]
        let dot = CIImage(color: .white)
            .cropped(to: CGRect(x: corner.x - 3, y: Self.size.height - corner.y - 3, width: 6, height: 6))
        let photo = dot.composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: Self.size)))
        let out = CropGroup().apply(to: photo, settings: settings, context: RenderContext(scale: 1))
        #expect(out.extent == CGRect(x: 0, y: 0, width: 200, height: 100))
        var px = [UInt8](repeating: 0, count: 200 * 100 * 4)
        Self.context.render(out, toBitmap: &px, rowBytes: 800, bounds: out.extent, format: .RGBA8, colorSpace: nil)
        var sx = 0.0, sy = 0.0, n = 0.0
        for y in 0..<100 { for x in 0..<200 where px[(y * 200 + x) * 4] > 128 { sx += Double(x); sy += Double(y); n += 1 } }
        try #require(n > 0)
        #expect(abs(sx / n - 199) < 6)
        #expect(abs(sy / n - 1) < 6)
    }

    @Test func orientedRenderSwapsAxesAndOutputSizeMatches() {
        var settings = DevelopSettings()
        CropOrientation().rotatedRight.write(to: &settings)
        let photo = CIImage(color: .gray).cropped(to: CGRect(origin: .zero, size: Self.size))
        let out = CropGroup().apply(to: photo, settings: settings, context: RenderContext(scale: 1))
        #expect(out.extent.size == CGSize(width: 400, height: 600))
        CropFrame(imageSize: CGSize(width: 400, height: 600), center: CGPoint(x: 200, y: 300), size: CGSize(width: 240, height: 300))
            .write(to: &settings)
        #expect(CropGroup.outputSize(of: Self.size, settings: settings) == CGSize(width: 240, height: 300))
    }

    /// The vignette runs after the crop: it darkens the cropped frame's corners, not the old photo's.
    @Test func vignetteFollowsTheCrop() {
        var settings = DevelopSettings()
        settings.values["PostCropVignetteAmount"] = .number(-80)
        CropFrame(imageSize: Self.size, center: CGPoint(x: 150, y: 100), size: CGSize(width: 300, height: 200)).write(to: &settings)
        var image = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(origin: .zero, size: Self.size))
        for group in AdjustmentGroups.all { image = group.apply(to: image, settings: settings, context: RenderContext(scale: 1)) }
        #expect(image.extent.size == CGSize(width: 300, height: 200))
        var px = [Float](repeating: 0, count: 300 * 200 * 4)
        Self.context.render(image, toBitmap: &px, rowBytes: 300 * 16, bounds: image.extent, format: .RGBAf, colorSpace: nil)
        #expect(px[(100 * 300 + 150) * 4] > px[(2 * 300 + 2) * 4] + 0.05)
    }
}
