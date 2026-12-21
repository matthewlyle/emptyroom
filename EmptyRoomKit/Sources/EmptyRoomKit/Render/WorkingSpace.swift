import CoreImage
import Foundation

/// The working space's colorimetry, in one place: linear Display P3 (SMPTE EG 432-1 primaries,
/// D65 white). Everything that needs a luminance derives it from here.
enum WorkingSpace {
    /// CIE xy chromaticities of the Display P3 primaries and the D65 white point.
    static let primaries: (r: SIMD2<Double>, g: SIMD2<Double>, b: SIMD2<Double>) = (
        SIMD2(0.680, 0.320), SIMD2(0.265, 0.690), SIMD2(0.150, 0.060))
    static let white = SIMD2(0.3127, 0.3290)

    /// Y = wr R + wg G + wb B for linear RGB: the middle row of the RGB→XYZ matrix, found by
    /// scaling each primary so that RGB (1, 1, 1) is the white point (0.2290, 0.6917, 0.0793 for P3).
    static let luminanceWeights: SIMD3<Double> = {
        func xyz(_ p: SIMD2<Double>) -> SIMD3<Double> { SIMD3(p.x / p.y, 1, (1 - p.x - p.y) / p.y) }
        let (r, g, b, w) = (xyz(primaries.r), xyz(primaries.g), xyz(primaries.b), xyz(white))
        // Solve [r g b] * s = w by Cramer's rule.
        func det(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> Double {
            a.x * (b.y * c.z - b.z * c.y) - b.x * (a.y * c.z - a.z * c.y) + c.x * (a.y * b.z - a.z * b.y)
        }
        let d = det(r, g, b)
        let s = SIMD3(det(w, g, b) / d, det(r, w, b) / d, det(r, g, w) / d)
        return SIMD3(r.y * s.x, g.y * s.y, b.y * s.z)
    }()

    static var luminanceVector: CIVector {
        let w = luminanceWeights
        return CIVector(x: w.x, y: w.y, z: w.z)
    }

    /// Linear-light mid-gray (18% reflectance): the pivot of every tone tool.
    static let midGray = 0.18

    /// The scene-referred axis the tone and color kernels edit on (`erShape` in `Kernels.metal`):
    /// log2(1 + x / a) / D, odd in x, normalized so 5 stops over mid-gray is 1. One stop is about
    /// 1/`stops` of the axis; mid-gray lands on `shapedMidGray` whatever the edit.
    static let toe = 1.0 / 512
    static let stops = log2(1 + midGray * 32 / toe)
    static func shaper(_ x: Double) -> Double { copysign(log2(1 + abs(x) / toe) / stops, x) }
    static var shapedMidGray: Double { shaper(midGray) }

    /// The display-encoded axis (sRGB transfer function) that the curve editor, the histogram and
    /// preset files describe point curves on. It is used only to resample those curves onto the
    /// shaper axis when a LUT is built, never per pixel.
    static func displayEncode(_ x: Double) -> Double {
        let a = abs(x)
        return copysign(a <= 0.0031308 ? 12.92 * a : 1.055 * pow(a, 1 / 2.4) - 0.055, x)
    }
    static func displayDecode(_ e: Double) -> Double {
        let a = abs(e)
        return copysign(a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4), e)
    }
    /// Oklab (Ottosson 2020) of linear working-space light, as (L, a, b): Oklab's M1 composed with
    /// the Display P3 to XYZ matrix, rows normalized so white is exactly L = 1, a = b = 0. Keep the
    /// constants in step with `erToOklab` in `Kernels.metal`. L of a gray is the cube root of its value.
    static func oklab(_ c: SIMD3<Double>) -> SIMD3<Double> {
        let l = SIMD3(
            cbrt(0.481379855 * c.x + 0.462118372 * c.y + 0.056501773 * c.z),
            cbrt(0.228831942 * c.x + 0.653216819 * c.y + 0.117951239 * c.z),
            cbrt(0.083945754 * c.x + 0.224165269 * c.y + 0.691888977 * c.z))
        return SIMD3(
            0.210454255 * l.x + 0.793617785 * l.y - 0.004072047 * l.z,
            1.977998495 * l.x - 2.428592205 * l.y + 0.450593710 * l.z,
            0.025904037 * l.x + 0.782771766 * l.y - 0.808675766 * l.z)
    }
    /// Inverse of `oklab`.
    static func fromOklab(_ o: SIMD3<Double>) -> SIMD3<Double> {
        var l = SIMD3(
            o.x + 0.396337792 * o.y + 0.215803758 * o.z,
            o.x - 0.105561342 * o.y - 0.063854175 * o.z,
            o.x - 0.089484182 * o.y - 1.291485538 * o.z)
        l = l * l * l
        return SIMD3(
            3.127768957 * l.x - 2.257135766 * l.y + 0.129366809 * l.z,
            -1.091009016 * l.x + 2.413331714 * l.y - 0.322322698 * l.z,
            -0.026010809 * l.x - 0.508041322 * l.y + 1.534052131 * l.z)
    }
    /// OkLCh hue in degrees, 0..<360.
    static func oklchHue(_ o: SIMD3<Double>) -> Double {
        let h = atan2(o.z, o.y) * 180 / .pi
        return h < 0 ? h + 360 : h
    }

    /// Inverse of `shaper`.
    static func unshaper(_ s: Double) -> Double { copysign(toe * (pow(2, abs(s) * stops) - 1), s) }
}
