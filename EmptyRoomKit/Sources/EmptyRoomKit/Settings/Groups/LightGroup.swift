import CoreImage

public struct LightGroup: AdjustmentGroup {
    public let id = "light"
    public let title = "Light"
    public let parameters = [
        AdjustmentParameter("exposure", "Exposure", range: -5...5, step: 0.05, bigStep: 0.5, decimals: 2),
        AdjustmentParameter("contrast", "Contrast", range: -100...100),
        AdjustmentParameter("highlights", "Highlights", range: -100...100),
        AdjustmentParameter("shadows", "Shadows", range: -100...100),
        AdjustmentParameter("whites", "Whites", range: -100...100),
        AdjustmentParameter("blacks", "Blacks", range: -100...100),
    ]

    public init() {}

    public func apply(to developed: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        // Exposure is a multiply in linear light, so it stays out of the raw stage and the decoded
        // raw is reused while the slider moves.
        var image = developed
        let ev = value("exposure", in: settings)
        if ev != 0 { image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev]) }
        guard let table = ToneCurve.table(
            contrast: value("contrast", in: settings), highlights: value("highlights", in: settings),
            shadows: value("shadows", in: settings), whites: value("whites", in: settings),
            blacks: value("blacks", in: settings))
        else { return image }
        return ToneCurve.apply(table, to: image)
    }
}

/// The tone sliders as one curve on the scene-referred shaper axis (0…1). Slider values are −100…100.
public enum ToneCurve {
    public static let size = 1024
    /// Mid-gray 0.18 on the shaper axis (5 stops over mid-gray is 1).
    static let pivot = WorkingSpace.shapedMidGray

    public static func value(
        _ x: Double, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> Double {
        // Each tool acts at a fixed number of stops from mid-gray (1 stop = 1/12 of the axis).
        func bump(_ stopsFromMid: Double) -> Double {
            exp(-pow((x - pivot - stopsFromMid / WorkingSpace.stops) / 0.12, 2))
        }
        // Contrast is a cubic through 0, 1 and mid-gray, so 0.18 linear never moves.
        var y = x + contrast / 100 * 1.6 * x * (1 - x) * (x - pivot)
        y += highlights / 100 * 0.15 * bump(2)
        y += shadows / 100 * 0.15 * bump(-2.5)
        y += whites / 100 * 0.09 * pow(x, 4)
        y += blacks / 100 * 0.09 * pow(1 - x, 4)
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

    /// Maps each channel through `table`, on the shaper axis, with the tone curve kernel.
    public static func apply(_ table: [Float], to image: CIImage) -> CIImage {
        var rgba = [Float]()
        rgba.reserveCapacity(table.count * 4)
        for y in table { rgba += [y, y, y, 1] }
        let lut = CIImage(
            bitmapData: rgba.withUnsafeBytes { Data($0) }, bytesPerRow: table.count * 16,
            size: CGSize(width: table.count, height: 1), format: .RGBAf, colorSpace: nil)
        return MetalKernels.toneCurve.apply(
            extent: image.extent,
            roiCallback: { index, rect in index == 0 ? rect : lut.extent },
            arguments: [image, lut, Float(table.count)]) ?? image
    }
}
