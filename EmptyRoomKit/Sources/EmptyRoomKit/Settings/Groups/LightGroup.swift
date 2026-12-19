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
        // Exposure is a multiply in linear light, so it stays out of the raw stage and the decoded
        // raw is reused while the slider moves.
        var image = developed
        let ev = value("Exposure2012", in: settings)
        if ev != 0 { image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev]) }
        guard let table = ToneCurve.table(
            contrast: value("Contrast2012", in: settings), highlights: value("Highlights2012", in: settings),
            shadows: value("Shadows2012", in: settings), whites: value("Whites2012", in: settings),
            blacks: value("Blacks2012", in: settings))
        else { return image }
        return ToneCurve.apply(table, to: image)
    }
}

/// The tone sliders as one curve on display-encoded values (0…1). Slider values are −100…100.
public enum ToneCurve {
    public static let size = 256

    public static func value(
        _ x: Double, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> Double {
        func bump(_ center: Double) -> Double { exp(-pow((x - center) / 0.2, 2)) }
        let smooth = x * x * (3 - 2 * x)
        var y = x + contrast / 100 * (smooth - x)
        y += highlights / 100 * 0.25 * bump(0.75)
        y += shadows / 100 * 0.25 * bump(0.25)
        y += whites / 100 * 0.15 * pow(x, 4)
        y += blacks / 100 * 0.15 * pow(1 - x, 4)
        return y
    }

    /// A monotonic lookup table, or nil when every slider is 0 (the identity).
    public static func table(
        contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> [Float]? {
        if contrast == 0 && highlights == 0 && shadows == 0 && whites == 0 && blacks == 0 { return nil }
        return monotonic((0..<size).map {
            value(Double($0) / Double(size - 1), contrast: contrast, highlights: highlights,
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
