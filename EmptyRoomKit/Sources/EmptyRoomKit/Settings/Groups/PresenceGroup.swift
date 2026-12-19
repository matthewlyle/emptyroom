import CoreImage

public struct PresenceGroup: AdjustmentGroup {
    public let id = "presence"
    public let title = "Presence"
    public let parameters = [
        AdjustmentParameter("Texture", "Texture", range: -100...100),
        AdjustmentParameter("Clarity2012", "Clarity", range: -100...100),
        AdjustmentParameter("Dehaze", "Dehaze", range: -100...100),
        AdjustmentParameter("Vibrance", "Vibrance", range: -100...100),
        AdjustmentParameter("Saturation", "Saturation", range: -100...100),
    ]

    public init() {}

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        var out = image
        let texture = value("Texture", in: settings), clarity = value("Clarity2012", in: settings)
        let dehaze = value("Dehaze", in: settings), vibrance = value("Vibrance", in: settings)
        let saturation = value("Saturation", in: settings)
        if dehaze != 0 {
            let d = dehaze / 100
            out = ToneCurve.apply(ToneCurve.monotonic((0..<ToneCurve.size).map { i in
                let x = Double(i) / Double(ToneCurve.size - 1)
                return (x + d * 0.3 * (x * x * (3 - 2 * x) - x)) * (1 - 0.08 * d)
            }), to: out)
            out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + 0.2 * d])
        }
        if clarity != 0 { out = Self.localContrast(out, radius: 24 * context.scale, amount: clarity / 100 * 0.8) }
        if texture != 0 { out = Self.localContrast(out, radius: 3 * context.scale, amount: texture / 100 * 0.8) }
        if vibrance != 0 { out = out.applyingFilter("CIVibrance", parameters: [kCIInputAmountKey: vibrance / 100]) }
        if saturation != 0 {
            out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + saturation / 100])
        }
        return out
    }

    /// Adds `amount` × (image − blur) of detail; a negative amount blends toward the blur.
    static func localContrast(_ image: CIImage, radius: Double, amount: Double) -> CIImage {
        let extent = image.extent
        if amount > 0 {
            return image.applyingFilter(
                "CIUnsharpMask", parameters: [kCIInputRadiusKey: max(radius, 0.5), kCIInputIntensityKey: amount])
        }
        let blur = image.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(radius, 0.5)])
            .cropped(to: extent)
        return image.applyingFilter(
            "CIDissolveTransition", parameters: [kCIInputTargetImageKey: blur, kCIInputTimeKey: min(-amount, 1)])
    }
}
