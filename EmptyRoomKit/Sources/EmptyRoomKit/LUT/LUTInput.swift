import CoreImage
import Foundation

/// The color a `.cube` file expects as input, which a file never says. The render converts the
/// working space (linear Display P3) to this encoding, looks the LUT up, and converts the result
/// to the output space: display-encoded inputs come back in the same space, log inputs come back
/// as Rec.709 (sRGB transfer).
public enum LUTInput: String, CaseIterable, Sendable {
    case srgb, displayP3, slog3, acescct

    public static let settingsKey = "lutInput"
    public static let `default` = LUTInput.srgb

    public var title: String {
        switch self {
        case .srgb: "sRGB / Rec.709"
        case .displayP3: "Display P3"
        case .slog3: "Sony S-Log3 / S-Gamut3.Cine"
        case .acescct: "ACEScct"
        }
    }

    public init(settings: DevelopSettings) {
        self = settings.string(Self.settingsKey).flatMap(LUTInput.init(rawValue:)) ?? .default
    }

    /// Transfer function id the kernel switches on: 0 sRGB, 1 S-Log3, 2 ACEScct.
    var transfer: Float { switch self { case .srgb, .displayP3: 0; case .slog3: 1; case .acescct: 2 } }

    private var primaries: Primaries {
        switch self {
        case .srgb: .rec709
        case .displayP3: .p3
        case .slog3: .sGamut3Cine
        case .acescct: .ap1
        }
    }

    /// Display-encoded inputs output in their own space; log inputs output Rec.709.
    private var output: Primaries { self == .displayP3 ? .p3 : .rec709 }

    /// Row-major matrices as three row vectors each: working space → input RGB, working space →
    /// output RGB, and output RGB → working space.
    var matrices: (toInput: [CIVector], toOutput: [CIVector], fromOutput: [CIVector]) {
        let p3 = Primaries.p3
        let toOutput = p3.matrix(to: output)
        return (Self.rows(p3.matrix(to: primaries)), Self.rows(toOutput), Self.rows(Matrix3.invert(toOutput)))
    }

    private static func rows(_ m: Matrix3) -> [CIVector] {
        (0..<3).map { CIVector(x: m[$0][0], y: m[$0][1], z: m[$0][2]) }
    }
}

private typealias Matrix3 = [[CGFloat]]

private extension Matrix3 {
    static func mul(_ a: Matrix3, _ b: Matrix3) -> Matrix3 {
        (0..<3).map { i in (0..<3).map { j in (0..<3).reduce(0) { $0 + a[i][$1] * b[$1][j] } } }
    }

    static func invert(_ m: Matrix3) -> Matrix3 {
        let c = (0..<3).map { i in (0..<3).map { j -> CGFloat in
            let (r0, r1) = ((i + 1) % 3, (i + 2) % 3), (c0, c1) = ((j + 1) % 3, (j + 2) % 3)
            return m[r0][c0] * m[r1][c1] - m[r0][c1] * m[r1][c0]
        } }
        let det = m[0][0] * c[0][0] + m[0][1] * c[0][1] + m[0][2] * c[0][2]
        return (0..<3).map { i in (0..<3).map { j in c[j][i] / det } }
    }
}

/// RGB primaries and white point as CIE xy.
private struct Primaries {
    let r, g, b, white: SIMD2<Double>

    static let rec709 = Primaries(r: SIMD2(0.640, 0.330), g: SIMD2(0.300, 0.600), b: SIMD2(0.150, 0.060), white: d65)
    static let p3 = Primaries(
        r: WorkingSpace.primaries.r, g: WorkingSpace.primaries.g, b: WorkingSpace.primaries.b, white: WorkingSpace.white)
    static let sGamut3Cine = Primaries(r: SIMD2(0.766, 0.275), g: SIMD2(0.225, 0.800), b: SIMD2(0.089, -0.087), white: d65)
    static let ap1 = Primaries(r: SIMD2(0.713, 0.293), g: SIMD2(0.165, 0.830), b: SIMD2(0.128, 0.044), white: SIMD2(0.32168, 0.33767))
    static let d65 = SIMD2(0.3127, 0.3290)

    private static func xyz(_ p: SIMD2<Double>) -> [CGFloat] { [p.x / p.y, 1, (1 - p.x - p.y) / p.y].map { CGFloat($0) } }

    /// RGB → XYZ, with white (1, 1, 1) at the white point.
    var toXYZ: Matrix3 {
        let cols = [Self.xyz(r), Self.xyz(g), Self.xyz(b)]
        let m: Matrix3 = (0..<3).map { i in (0..<3).map { j in cols[j][i] } }
        let w = Self.xyz(white)
        let inv = Matrix3.invert(m)
        let s = (0..<3).map { i in (0..<3).reduce(CGFloat(0)) { $0 + inv[i][$1] * w[$1] } }
        return (0..<3).map { i in (0..<3).map { j in m[i][j] * s[j] } }
    }

    /// Linear RGB of `self` → linear RGB of `other`, Bradford-adapted when the whites differ.
    func matrix(to other: Primaries) -> Matrix3 {
        let bradford: Matrix3 = [[0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296]]
        let src = (0..<3).map { i in (0..<3).reduce(CGFloat(0)) { $0 + bradford[i][$1] * Self.xyz(white)[$1] } }
        let dst = (0..<3).map { i in (0..<3).reduce(CGFloat(0)) { $0 + bradford[i][$1] * Self.xyz(other.white)[$1] } }
        let scale: Matrix3 = (0..<3).map { i in (0..<3).map { $0 == i ? dst[i] / src[i] : 0 } }
        let adapt = Matrix3.mul(Matrix3.invert(bradford), Matrix3.mul(scale, bradford))
        return Matrix3.mul(Matrix3.invert(other.toXYZ), Matrix3.mul(adapt, toXYZ))
    }
}
