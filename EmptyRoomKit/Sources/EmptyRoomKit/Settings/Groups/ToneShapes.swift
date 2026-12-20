import Foundation

/// Lightroom's tone response, measured from its exports of the kit's `sweep-*` cases on the a7 II
/// fixture (`ILCE-7M2__DSC1066`, `Tools/lightroom-compare.sh`): per slider, the mean change in
/// encoded value at each brightness for the end of its range, and how it scales in between. The
/// sliders act on display-encoded values (0…1) after the camera profile.
enum ToneShapes {
    /// A slider's change in encoded value at `x`, for `amount` in −1…1: a table of the change at 20
    /// evenly spaced x (bin centers) for amount ±1, times |amount|^gamma. The sides differ because
    /// Lightroom's sliders are not symmetric.
    struct Shift {
        let positive: [Double], negative: [Double]
        let gammaPositive: Double, gammaNegative: Double

        func value(at x: Double, amount: Double) -> Double {
            if amount == 0 { return 0 }
            let table = amount > 0 ? positive : negative
            let gamma = amount > 0 ? gammaPositive : gammaNegative
            return Self.interpolate(table, at: x) * pow(abs(amount), gamma)
        }

        /// Between bin centers linearly; the two end bins fade to 70% at 0 and 1.
        static func interpolate(_ t: [Double], at x: Double) -> Double {
            let n = Double(t.count), half = 0.5 / n
            let x = min(max(x, 0), 1)
            if x < half { return t[0] * (0.7 + 0.3 * x / half) }
            if x > 1 - half { return t[t.count - 1] * (0.7 + 0.3 * (1 - x) / half) }
            let p = x * n - 0.5
            let i = min(Int(p), t.count - 2)
            return t[i] + (t[i + 1] - t[i]) * (p - Double(i))
        }
    }

    static let shadows = Shift(
        positive: [
            0.0651, 0.1046, 0.1256, 0.1240, 0.1054,
            0.0880, 0.0807, 0.0739, 0.0644, 0.0561,
            0.0461, 0.0334, 0.0222, 0.0168, 0.0133,
            0.0100, 0.0072, 0.0044, 0.0020, 0.0003,
        ],
        negative: [
            -0.0261, -0.0466, -0.0656, -0.0770, -0.0753,
            -0.0683, -0.0650, -0.0611, -0.0549, -0.0494,
            -0.0433, -0.0323, -0.0216, -0.0162, -0.0130,
            -0.0097, -0.0069, -0.0041, -0.0018, -0.0004,
        ],
        gammaPositive: 1.15, gammaNegative: 0.9)

    static let highlights = Shift(
        positive: [
            0.0018, 0.0030, 0.0054, 0.0080, 0.0105,
            0.0130, 0.0158, 0.0189, 0.0227, 0.0285,
            0.0354, 0.0484, 0.0726, 0.0900, 0.1076,
            0.1106, 0.1029, 0.0864, 0.0621, 0.0357,
        ],
        negative: [
            -0.0004, -0.0023, -0.0049, -0.0077, -0.0103,
            -0.0130, -0.0159, -0.0190, -0.0227, -0.0284,
            -0.0367, -0.0515, -0.0795, -0.1039, -0.1384,
            -0.1579, -0.1619, -0.1506, -0.1143, -0.0579,
        ],
        gammaPositive: 0.85, gammaNegative: 1.1)

    static let whites = Shift(
        positive: [
            0.0017, 0.0047, 0.0114, 0.0208, 0.0325,
            0.0470, 0.0645, 0.0860, 0.1094, 0.1292,
            0.1440, 0.1567, 0.1675, 0.1745, 0.1777,
            0.1764, 0.1667, 0.1324, 0.0880, 0.0478,
        ],
        negative: [
            -0.0001, -0.0009, -0.0024, -0.0046, -0.0074,
            -0.0108, -0.0152, -0.0206, -0.0271, -0.0348,
            -0.0435, -0.0507, -0.0584, -0.0665, -0.0755,
            -0.0852, -0.0944, -0.1022, -0.1021, -0.0881,
        ],
        gammaPositive: 1.7, gammaNegative: 0.85)

    static let blacks = Shift(
        positive: [
            0.0555, 0.0719, 0.0875, 0.0950, 0.0975,
            0.0975, 0.0959, 0.0934, 0.0899, 0.0839,
            0.0741, 0.0634, 0.0527, 0.0429, 0.0331,
            0.0237, 0.0159, 0.0092, 0.0042, 0.0012,
        ],
        negative: [
            -0.0455, -0.0910, -0.1370, -0.1786, -0.2056,
            -0.2022, -0.1867, -0.1677, -0.1509, -0.1375,
            -0.1255, -0.1108, -0.0912, -0.0730, -0.0567,
            -0.0413, -0.0287, -0.0177, -0.0093, -0.0042,
        ],
        gammaPositive: 1.25, gammaNegative: 1.5)

    static let parametric = Shift(
        positive: [
            0.1323, 0.2150, 0.3119, 0.3998, 0.4562,
            0.4726, 0.4672, 0.4579, 0.4524, 0.4485,
            0.4398, 0.4238, 0.3971, 0.3624, 0.3188,
            0.2677, 0.2147, 0.1551, 0.0967, 0.0499,
        ],
        negative: [
            -0.0459, -0.0956, -0.1550, -0.2107, -0.2615,
            -0.3047, -0.3439, -0.3781, -0.4003, -0.4060,
            -0.4087, -0.4193, -0.4399, -0.4652, -0.4899,
            -0.5030, -0.4938, -0.4483, -0.3522, -0.2241,
        ],
        gammaPositive: 1.15, gammaNegative: 1.15)

    static let dehaze = Shift(
        positive: [
            -0.0301, -0.0547, -0.0831, -0.1093, -0.1332,
            -0.1484, -0.1494, -0.1433, -0.1396, -0.1299,
            -0.1166, -0.1057, -0.0917, -0.0851, -0.0869,
            -0.0715, -0.0532, -0.0338, -0.0154, -0.0024,
        ],
        negative: [
            0.1910, 0.2386, 0.2885, 0.3212, 0.3460,
            0.3591, 0.3543, 0.3410, 0.3258, 0.2986,
            0.2609, 0.2273, 0.1928, 0.1671, 0.1512,
            0.1250, 0.0971, 0.0647, 0.0317, 0.0046,
        ],
        gammaPositive: 1.1, gammaNegative: 1.1)

    /// Lightroom applies Exposure before its base tone curve, in scene light; the render here has
    /// that curve baked in. This is the base curve (encoded output at `log2(scene)` knots from
    /// `baseFirst` in steps of `baseStep`), fitted so that `exposed` reproduces the exposure sweep.
    static let baseFirst = -14.0, baseStep = 16.0 / 27.0
    static let base: [Double] = [

        0.00000, 0.00068, 0.00068, 0.00893, 0.00893, 0.01734, 0.01830,
        0.03606, 0.05479, 0.08454, 0.12082, 0.17277, 0.24104, 0.32200,
        0.42588, 0.54605, 0.67586, 0.78537, 0.87476, 0.93033, 0.97354,
        0.98482, 0.99411, 0.99641, 0.99911, 0.99929, 0.99997, 1.00000,
    ]

    /// `x` (encoded, 0…1) after `ev` stops of exposure: through the base curve's inverse, up `ev`
    /// stops, and back through the curve.
    static func exposed(_ x: Double, ev: Double) -> Double {
        if ev == 0 { return x }
        let scene = baseFirst + baseStep * inverse(min(max(x, 0), 1)) + ev
        return forward(scene)
    }

    /// Knot position (fractional) at which the base curve reaches `y`.
    private static func inverse(_ y: Double) -> Double {
        var lo = 0, hi = base.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if base[mid] <= y { lo = mid } else { hi = mid }
        }
        let span = base[hi] - base[lo]
        return Double(lo) + (span > 0 ? (y - base[lo]) / span : 0)
    }

    private static func forward(_ scene: Double) -> Double {
        let p = (scene - baseFirst) / baseStep
        if p <= 0 { return 0 }
        if p >= Double(base.count - 1) { return 1 }
        let i = Int(p)
        return base[i] + (base[i + 1] - base[i]) * (p - Double(i))
    }
}
