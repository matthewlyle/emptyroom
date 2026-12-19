import CoreImage
import Foundation
import Testing
@testable import EmptyRoomKit

struct EffectsTests {
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Mid-gray image of `width` × `width * 2 / 3`, run through the effects group.
    static func render(_ values: [String: Double], width: Int) -> (px: [Float], w: Int, h: Int) {
        let h = width * 2 / 3
        let gray = CIImage(color: CIColor(red: 0.2, green: 0.2, blue: 0.2, colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)!)
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: h))
        var settings = DevelopSettings()
        for (k, v) in values { settings.values[k] = .number(v) }
        let out = EffectsGroup().apply(to: gray, settings: settings, context: RenderContext(scale: 1))
        var px = [Float](repeating: 0, count: width * h * 4)
        context.render(out, toBitmap: &px, rowBytes: width * 16, bounds: out.extent, format: .RGBAf, colorSpace: nil)
        return (px, width, h)
    }

    static func red(_ r: (px: [Float], w: Int, h: Int), _ x: Int, _ y: Int) -> Float { r.px[(y * r.w + x) * 4] }

    @Test func vignetteDarkensCornersNotCenter() {
        let r = Self.render(["PostCropVignetteAmount": -50], width: 300)
        #expect(Self.red(r, 150, 100) > 0.19)
        #expect(Self.red(r, 2, 2) < 0.15)
    }

    @Test func positiveVignetteLightensCorners() {
        let r = Self.render(["PostCropVignetteAmount": 50], width: 300)
        #expect(Self.red(r, 2, 2) > 0.25)
    }

    @Test func grainIsDeterministic() {
        let a = Self.render(["GrainAmount": 50], width: 120), b = Self.render(["GrainAmount": 50], width: 120)
        #expect(a.px == b.px)
        #expect(Set(a.px.indices.filter { $0 % 4 == 0 }.map { a.px[$0] }).count > 50)
    }

    /// The same grain at 2× the pixels: its statistics match and its spatial scale matches, so
    /// the noise at half resolution is correlated with the downsampled full-size noise.
    @Test func grainScalesWithImageSize() {
        let small = Self.render(["GrainAmount": 60], width: 300), big = Self.render(["GrainAmount": 60], width: 900)
        func stats(_ r: (px: [Float], w: Int, h: Int)) -> (mean: Double, std: Double, lag1: Double) {
            let v = stride(from: 0, to: r.px.count, by: 4).map { Double(r.px[$0]) }
            let m = v.reduce(0, +) / Double(v.count)
            let variance = v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count)
            var c = 0.0
            for y in 0..<r.h { for x in 0..<(r.w - 1) { c += (v[y * r.w + x] - m) * (v[y * r.w + x + 1] - m) } }
            return (m, variance.squareRoot(), c / Double(r.h * (r.w - 1)) / variance)
        }
        let a = stats(small), b = stats(big)
        #expect(abs(a.std - b.std) < 0.15 * b.std)
        // Neighboring pixels are far more alike at 900 px (cells span 3× more pixels).
        #expect(b.lag1 > a.lag1)
    }
}
