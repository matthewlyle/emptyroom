import CoreGraphics
import Foundation

/// ColorChecker Classic measurement: the 24 reference patches, display-P3 → CIELAB D50, and the
/// per-patch differences `Tools/colorchecker.sh` prints.
enum ColorChecker {
    /// X-Rite's post-2014 ColorChecker Classic values (M0, CIELAB D50), in chart order (row by row from
    /// the top left: dark skin … black). Checked patch by patch against X-Rite's `ColorChecker24_After_Nov2014.txt`,
    /// linked from xrite.com/service-support/new_color_specifications_for_colorchecker_sg_and_classic_charts.
    static let patches: [(name: String, lab: (Double, Double, Double))] = [
        ("dark skin", (37.54, 14.37, 14.92)), ("light skin", (64.66, 19.27, 17.50)),
        ("blue sky", (49.32, -3.82, -22.54)), ("foliage", (43.46, -12.74, 22.72)),
        ("blue flower", (54.94, 9.61, -24.79)), ("bluish green", (70.48, -32.26, -0.37)),
        ("orange", (62.73, 35.83, 56.50)), ("purplish blue", (39.43, 10.75, -45.17)),
        ("moderate red", (50.57, 48.64, 16.67)), ("purple", (30.10, 22.54, -20.87)),
        ("yellow green", (71.77, -24.13, 58.19)), ("orange yellow", (71.51, 18.24, 67.37)),
        ("blue", (28.37, 15.42, -49.80)), ("green", (54.38, -39.72, 32.27)),
        ("red", (42.43, 51.05, 28.62)), ("yellow", (81.80, 2.67, 80.41)),
        ("magenta", (50.63, 51.28, -14.12)), ("cyan", (49.57, -29.71, -28.32)),
        ("white", (95.19, -1.03, 2.93)), ("neutral 8", (81.29, -0.57, 0.44)),
        ("neutral 6.5", (66.89, -0.75, -0.06)), ("neutral 5", (50.76, -0.13, 0.14)),
        ("neutral 3.5", (35.63, -0.46, -0.48)), ("black", (20.64, 0.07, -0.46)),
    ]

    /// Where a chart sits in a camera's raw, in full-resolution pixels of the rendered image.
    struct Layout: Decodable {
        var file: String
        /// Centre of patch 1 (top left).
        var origin: [Double]
        /// Step from one patch to the next along a row, and from one row to the next.
        var column: [Double]
        var row: [Double]
        /// Half the side of the square averaged per patch.
        var half: Double
        /// Chart index (0-based) of the patch white balance is picked on.
        var neutral: Int

        func center(_ index: Int) -> (x: Double, y: Double) {
            let c = Double(index % 6), r = Double(index / 6)
            return (origin[0] + c * column[0] + r * row[0], origin[1] + c * column[1] + r * row[1])
        }
    }

    // Display P3 (D65) linear → XYZ (D65), then Bradford D65 → D50.
    private static let p3ToXYZ: [[Double]] = [
        [0.4865709, 0.2656677, 0.1982173], [0.2289746, 0.6917385, 0.0792869], [0, 0.0451134, 1.0439444],
    ]
    private static let bradford: [[Double]] = [
        [1.0478112, 0.0228866, -0.0501270], [0.0295424, 0.9904844, -0.0170491], [-0.0092345, 0.0150436, 0.7521316],
    ]
    private static let d50 = (0.96422, 1.0, 0.82521)

    private static func multiply(_ m: [[Double]], _ v: [Double]) -> [Double] {
        m.map { zip($0, v).reduce(0) { $0 + $1.0 * $1.1 } }
    }

    private static func decode(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    /// CIELAB D50 of linear display-P3 components.
    static func lab(linearP3 rgb: [Double]) -> (Double, Double, Double) {
        let xyz = multiply(bradford, multiply(p3ToXYZ, rgb))
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(xyz[0] / d50.0), fy = f(xyz[1] / d50.1), fz = f(xyz[2] / d50.2)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// Mean CIELAB D50 over the square of half-side `half` around (`x`, `y`) in a display-P3 RGBA8 image.
    static func lab(of pixels: [UInt8], width: Int, height: Int, x: Double, y: Double, half: Double) -> (Double, Double, Double)? {
        let x0 = max(0, Int((x - half).rounded())), x1 = min(width - 1, Int((x + half).rounded()))
        let y0 = max(0, Int((y - half).rounded())), y1 = min(height - 1, Int((y + half).rounded()))
        guard x0 <= x1, y0 <= y1 else { return nil }
        var sum = [0.0, 0.0, 0.0]
        for j in y0...y1 {
            for i in x0...x1 {
                for c in 0..<3 { sum[c] += decode(Double(pixels[(j * width + i) * 4 + c]) / 255) }
            }
        }
        let n = Double((x1 - x0 + 1) * (y1 - y0 + 1))
        return lab(linearP3: sum.map { $0 / n })
    }

    struct Difference {
        var deltaE: Double, dL: Double, dC: Double, dh: Double
    }

    /// Measured against reference: ΔE2000, ΔL*, ΔC* and the hue-angle difference Δh in degrees
    /// (measured − reference; 0 for a neutral reference, where hue is undefined).
    static func difference(measured m: (Double, Double, Double), reference r: (Double, Double, Double)) -> Difference {
        let cm = hypot(m.1, m.2), cr = hypot(r.1, r.2)
        var dh = 0.0
        if cm > 1, cr > 1 {
            dh = (atan2(m.2, m.1) - atan2(r.2, r.1)) * 180 / .pi
            if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        }
        return Difference(deltaE: ColorDifference.deltaE2000(r, m), dL: m.0 - r.0, dC: cm - cr, dh: dh)
    }
}
