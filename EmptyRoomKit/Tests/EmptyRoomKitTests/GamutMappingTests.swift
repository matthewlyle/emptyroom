import CoreImage
import Foundation
import Testing
@testable import EmptyRoomKit

@Suite struct GamutMappingTests {
    /// Reference OkLab of linear sRGB (Ottosson), independent of the kernel's P3 matrices.
    static func okLab(srgb c: SIMD3<Double>) -> SIMD3<Double> {
        let l = cbrt(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
        let m = cbrt(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
        let s = cbrt(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
        return SIMD3(
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func hue(_ o: SIMD3<Double>) -> Double { atan2(o.z, o.y) * 180 / .pi }

    /// Maps one linear Display P3 colour into `gamut`, returning that gamut's linear RGB.
    static func map(_ p3: SIMD3<Double>, into gamut: OutputGamut) -> SIMD3<Double> {
        let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!])
        let color = CIColor(red: p3.x, green: p3.y, blue: p3.z, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!)!
        let image = gamut.mapped(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        var pixel = [Float](repeating: 0, count: 4)
        context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: image.extent, format: .RGBAf,
                       colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!)
        let w = gamut.fromWorking
        let v = SIMD3(Double(pixel[0]), Double(pixel[1]), Double(pixel[2]))
        return SIMD3(
            w[0][0] * v.x + w[0][1] * v.y + w[0][2] * v.z,
            w[1][0] * v.x + w[1][1] * v.y + w[1][2] * v.z,
            w[2][0] * v.x + w[2][1] * v.y + w[2][2] * v.z)
    }

    /// Saturated P3 colours outside sRGB keep their OkLCh hue (2°) and lightness (0.01) in an sRGB export.
    @Test(arguments: [
        SIMD3(1.0, 0.0, 0.0), SIMD3(0.0, 1.0, 0.0), SIMD3(0.0, 0.2, 1.0), SIMD3(1.0, 0.5, 0.0),
        SIMD3(0.0, 0.8, 0.9), SIMD3(0.7, 0.0, 0.9), SIMD3(0.9, 0.9, 0.0),
    ])
    func keepsHueAndLightness(p3: SIMD3<Double>) {
        let w = OutputGamut.sRGB.fromWorking
        let raw = SIMD3(
            w[0][0] * p3.x + w[0][1] * p3.y + w[0][2] * p3.z,
            w[1][0] * p3.x + w[1][1] * p3.y + w[1][2] * p3.z,
            w[2][0] * p3.x + w[2][1] * p3.y + w[2][2] * p3.z)
        #expect(raw.min() < -0.001 || raw.max() > 1.001, "test colour is inside sRGB")
        let before = Self.okLab(srgb: raw)
        let mapped = Self.map(p3, into: .sRGB)
        #expect(mapped.min() >= -0.001 && mapped.max() <= 1.001)
        let after = Self.okLab(srgb: mapped)
        var dh = abs(Self.hue(before) - Self.hue(after))
        if dh > 180 { dh = 360 - dh }
        #expect(dh < 2, "hue moved \(dh)°")
        #expect(abs(before.x - after.x) < 0.01, "L moved \(abs(before.x - after.x))")
    }

    @Test func inGamutColourIsUntouched() {
        let c = SIMD3(0.3, 0.2, 0.1)
        let out = Self.map(c, into: .displayP3)
        #expect(abs(out.x - c.x) < 1e-5 && abs(out.y - c.y) < 1e-5 && abs(out.z - c.z) < 1e-5)
    }
}
