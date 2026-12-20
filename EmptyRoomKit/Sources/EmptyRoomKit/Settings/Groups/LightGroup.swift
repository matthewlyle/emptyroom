import CoreImage

public struct LightGroup: AdjustmentGroup {
    public let id = "light"
    public let title = "Light"
    public let parameters = [
        AdjustmentParameter("Exposure2012", "Exposure", range: -5...5, step: 0.05, bigStep: 0.5, decimals: 2),
        AdjustmentParameter("Contrast2012", "Contrast", range: -100...100),
        AdjustmentParameter("Highlights2012", "Highlights", range: -100...100),
        AdjustmentParameter("Shadows2012", "Shadows", range: -100...100),
        AdjustmentParameter("Whites2012", "Whites", range: -100...100),
        AdjustmentParameter("Blacks2012", "Blacks", range: -100...100),
    ]

    public init() {}

    public func apply(to developed: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        guard let table = ToneCurve.table(
            exposure: value("Exposure2012", in: settings), contrast: value("Contrast2012", in: settings),
            highlights: value("Highlights2012", in: settings), shadows: value("Shadows2012", in: settings),
            whites: value("Whites2012", in: settings), blacks: value("Blacks2012", in: settings))
        else { return developed }
        return ToneCurve.apply(table, to: developed)
    }
}

/// Exposure and the tone sliders as one curve on display-encoded values (0…1). Exposure is in
/// stops, the sliders −100…100. Each slider's shape is fitted to Lightroom's exports (`ToneShapes`).
public enum ToneCurve {
    public static let size = 256

    public static func value(
        _ x: Double, exposure: Double = 0, contrast: Double, highlights: Double, shadows: Double,
        whites: Double, blacks: Double
    ) -> Double {
        let x = ToneShapes.exposed(x, ev: exposure)
        let smooth = x * x * (3 - 2 * x)
        var y = x + contrast / 100 * (smooth - x)
        y += ToneShapes.highlights.value(at: x, amount: highlights / 100)
        y += ToneShapes.shadows.value(at: x, amount: shadows / 100)
        y += ToneShapes.whites.value(at: x, amount: whites / 100)
        y += ToneShapes.blacks.value(at: x, amount: blacks / 100)
        return y
    }

    /// A monotonic lookup table, or nil when every slider is 0 (the identity).
    public static func table(
        exposure: Double = 0, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> [Float]? {
        if exposure == 0 && contrast == 0 && highlights == 0 && shadows == 0 && whites == 0 && blacks == 0 { return nil }
        return monotonic((0..<size).map {
            value(Double($0) / Double(size - 1), exposure: exposure, contrast: contrast, highlights: highlights,
                  shadows: shadows, whites: whites, blacks: blacks)
        })
    }

    /// Clamps to 0…1 and never lets the output fall as the input rises.
    static func monotonic(_ ys: [Double]) -> [Float] {
        var top = 0.0
        return ys.map { y in
            top = max(top, min(max(y, 0), 1))
            return Float(top)
        }
    }

    /// Maps each channel through `table`, in display encoding, with a color cube.
    public static func apply(_ table: [Float], to image: CIImage) -> CIImage {
        let n = 64
        let lut = (0..<n).map { i -> Float in
            let x = Double(i) / Double(n - 1) * Double(table.count - 1)
            let lo = Int(x), hi = min(lo + 1, table.count - 1)
            return table[lo] + (table[hi] - table[lo]) * Float(x - Double(lo))
        }
        var cube = [Float]()
        cube.reserveCapacity(n * n * n * 4)
        for b in 0..<n { for g in 0..<n { for r in 0..<n { cube += [lut[r], lut[g], lut[b], 1] } } }
        return image
            .applyingFilter("CILinearToSRGBToneCurve")
            .applyingFilter("CIColorCube", parameters: [
                "inputCubeDimension": n, "inputCubeData": cube.withUnsafeBytes { Data($0) },
            ])
            .applyingFilter("CISRGBToneCurveToLinear")
    }
}
