import CoreImage
import Foundation

/// Lightroom's calibration: hue and saturation of the red, green and blue primaries and a shadow
/// tint. It has no panel; presets set it. The primaries are a 3×3 matrix in the working space that
/// rotates and scales each primary's chroma around the gray axis, with rows normalized so neutrals stay neutral.
public struct CalibrationGroup: AdjustmentGroup {
    public static let primaries = ["Red", "Green", "Blue"]
    public static let shadowTint = "ShadowTint"

    public let id = "calibration"
    public let title = "Calibration"
    public var showsInPanel: Bool { false }
    public let parameters: [AdjustmentParameter] =
        primaries.flatMap { [AdjustmentParameter("\($0)Hue", "\($0) Hue", range: -100...100),
                             AdjustmentParameter("\($0)Saturation", "\($0) Saturation", range: -100...100)] }
        + [AdjustmentParameter(shadowTint, "Shadow Tint", range: -100...100)]

    public init() {}

    /// Degrees a primary turns at hue +100, and how fast its chroma grows with saturation: scale
    /// `exp(gain × saturation / 100)`. Fitted on the fixtures' Lightroom sweeps (#77).
    static let hueDegrees = [7.63, 33.84, 66.15]
    static let saturationGain = [1.043, 1.562, 1.046]

    /// Rows of the matrix whose columns are the new primaries.
    static func matrix(hue: [Double], saturation: [Double]) -> [[Double]] {
        var columns = [[Double]]()
        for i in 0..<3 {
            var v = [0.0, 0.0, 0.0]; v[i] = 1
            let gray = 1.0 / 3
            let chroma = v.map { $0 - gray }
            // Rodrigues rotation of the chroma about the gray axis (1,1,1)/√3.
            let t = hue[i] / 100 * Self.hueDegrees[i] * .pi / 180
            let a = 1 / 3.0.squareRoot()
            let k = [a, a, a]
            let cross = [k[1] * chroma[2] - k[2] * chroma[1], k[2] * chroma[0] - k[0] * chroma[2], k[0] * chroma[1] - k[1] * chroma[0]]
            let along = k[0] * chroma[0] + k[1] * chroma[1] + k[2] * chroma[2]
            let scale = exp(Self.saturationGain[i] * saturation[i] / 100)
            columns.append((0..<3).map {
                gray + scale * (chroma[$0] * cos(t) + cross[$0] * sin(t) + k[$0] * along * (1 - cos(t)))
            })
        }
        // Each row sums to 1, so white stays white however the primaries move.
        return (0..<3).map { row in
            let r = (0..<3).map { columns[$0][row] }
            let sum = r.reduce(0, +)
            return r.map { $0 / sum }
        }
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        guard parameters.contains(where: { value($0.key, in: settings) != 0 }) else { return image }
        // Lightroom tints the camera's shadows before it moves the primaries.
        var out = image
        let tint = value(Self.shadowTint, in: settings)
        if tint != 0 { out = MetalKernels.shadowTint.apply(extent: out.extent, arguments: [out, tint]) ?? out }
        let hue = Self.primaries.map { value("\($0)Hue", in: settings) }
        let sat = Self.primaries.map { value("\($0)Saturation", in: settings) }
        if hue.contains(where: { $0 != 0 }) || sat.contains(where: { $0 != 0 }) {
            let m = Self.matrix(hue: hue, saturation: sat)
            func row(_ r: Int) -> CIVector { CIVector(x: m[r][0], y: m[r][1], z: m[r][2], w: 0) }
            out = out.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": row(0), "inputGVector": row(1), "inputBVector": row(2),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
                // A rotated primary can push dark colors out of gamut; negative light has no meaning here.
                .applyingFilter("CIColorClamp", parameters: [
                    "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1e4, y: 1e4, z: 1e4, w: 1)])
        }
        return out
    }
}
