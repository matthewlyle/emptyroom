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
        AdjustmentParameter("hdr", "HDR", range: 0...100),
    ]

    public init() {}

    /// How each slider reaches the render (CIRAWFilter controls checked on the ILCE-7M2 fixture;
    /// the RX100 III is no longer supported):
    /// - The raw stage (`PhotoRenderer`) asks the decoder for its full range
    ///   (`extendedDynamicRangeAmount = 2`: values above 1.0 stay in the decode, to about 1.7× white).
    /// - Exposure multiplies scene-linear light after the decode, so a drag reuses the cached decode.
    /// - Contrast, Highlights, Shadows, Whites and Blacks are one curve in scene-linear light (the
    ///   shaper axis), 0…64×, so Highlights and Whites reach the range the decode kept.
    /// - HDR scales the light above SDR white at the end of the render (`PhotoRenderer`); at 0 the
    ///   photo is SDR and unchanged. The editor shows it above SDR white on an EDR display; export and
    ///   SDR displays tone-map it.
    /// - Not driven by a slider: `contrastAmount` (a fixed pivot we can't hold at 0.18),
    ///   `boostAmount` / `boostShadowAmount` / `shadowBias` (the decoder's own base tone curve;
    ///   changing them re-decodes the raw on every drag tick and moves the default look),
    ///   `localToneMapAmount` (unsupported on both cameras), `isHighlightRecoveryEnabled`
    ///   (left on; turning it off moves p99.9 by 0.4%).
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
        return ToneCurve.apply(table, span: ToneCurve.top, to: image)
    }
}

/// The tone sliders as one curve on the scene-referred shaper axis. Slider values are −100…100.
/// The table spans 0…`top` (64× linear, about 6 stops over white), not just 0…1, so values the
/// decoder keeps above SDR white (`extendedDynamicRangeAmount`, and Exposure) can still be pulled
/// down by Highlights and Whites. Contrast and Blacks act inside 0…1 only and leave the range above it alone.
public enum ToneCurve {
    public static let size = 1024
    /// Mid-gray 0.18 on the shaper axis (5 stops over mid-gray is 1).
    static let pivot = WorkingSpace.shapedMidGray
    /// Top of the table: 64× linear on the shaper axis.
    public static let top = WorkingSpace.shaper(64)
    /// Where Highlights starts, one stop over mid-gray.
    static let knee = pivot + 1 / WorkingSpace.stops

    public static func value(
        _ x: Double, contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> Double {
        // Each tool acts at a fixed number of stops from mid-gray (1 stop = 1/12 of the axis).
        func bump(_ stopsFromMid: Double) -> Double {
            exp(-pow((x - pivot - stopsFromMid / WorkingSpace.stops) / 0.12, 2))
        }
        // Contrast is a cubic through 0, 1 and mid-gray, so 0.18 linear never moves.
        var y = x < 1 ? x + contrast / 100 * 1.6 * x * (1 - x) * (x - pivot) : x
        // Highlights: everything over the knee. Negative rolls it off into a shoulder that tops out
        // below 1.0 linear however high the input goes; positive lifts it.
        let d = max(x - knee, 0)
        if highlights < 0 {
            y += d / (1 + 8 * -highlights / 100 * d) - d
        } else {
            y += highlights / 100 * 0.5 * d * d / (d + 0.1)
        }
        y += shadows / 100 * 0.15 * bump(-2.5)
        y += whites / 100 * 0.09 * pow(min(x, 1), 4)
        y += blacks / 100 * 0.09 * pow(max(1 - x, 0), 4)
        return y
    }

    /// A monotonic lookup table over 0…`top`, or nil when every slider is 0 (the identity).
    public static func table(
        contrast: Double, highlights: Double, shadows: Double, whites: Double, blacks: Double
    ) -> [Float]? {
        if contrast == 0 && highlights == 0 && shadows == 0 && whites == 0 && blacks == 0 { return nil }
        return monotonic((0..<size).map {
            value(Double($0) / Double(size - 1) * top, contrast: contrast, highlights: highlights,
                  shadows: shadows, whites: whites, blacks: blacks)
        }, ceiling: .infinity)
    }

    /// Clamps to 0…`ceiling` and never lets the output fall as the input rises.
    static func monotonic(_ ys: [Double], ceiling: Double = 1) -> [Float] {
        var top = 0.0
        return ys.map { y in
            top = max(top, min(max(y, 0), ceiling))
            return Float(top)
        }
    }

    /// Maps each channel through `table` (spanning 0…`span` on the shaper axis) with the tone curve kernel.
    public static func apply(_ table: [Float], span: Double = 1, to image: CIImage) -> CIImage {
        var rgba = [Float]()
        rgba.reserveCapacity(table.count * 4)
        for y in table { rgba += [y, y, y, 1] }
        let lut = CIImage(
            bitmapData: rgba.withUnsafeBytes { Data($0) }, bytesPerRow: table.count * 16,
            size: CGSize(width: table.count, height: 1), format: .RGBAf, colorSpace: nil)
        return MetalKernels.toneCurve.apply(
            extent: image.extent,
            roiCallback: { index, rect in index == 0 ? rect : lut.extent },
            arguments: [image, lut, Float(table.count), Float(span)]) ?? image
    }
}
