import CoreImage

/// Sharpening and noise reduction under Lightroom's parameter names.
///
/// Luminance and color noise reduction amounts drive `CIRAWFilter`'s own controls, which run on the
/// raw data before demosaicing finishes (so they sit in the cached develop stage). The raw engine
/// has no detail/contrast/smoothness controls, so those shape the result in the image stage.
/// Sharpening is an unsharp mask on display-encoded values with Lightroom's radius, detail and
/// edge masking. Pixel radii scale with the render scale, so the fit view and 1:1 look the same.
///
/// Defaults are 0 for the amounts, not Lightroom's 40 and 25: an untouched raw renders as the raw
/// engine decodes it, which keeps every other golden unchanged.
public struct DetailGroup: AdjustmentGroup {
    public static let sharpness = "Sharpness"
    public static let edgeMasking = "SharpenEdgeMasking"
    /// Transient render flag, never stored in a sidecar: draw the sharpening mask instead of the photo.
    public static let maskPreview = "SharpenMaskPreview"

    public let id = "detail"
    public let title = "Detail"
    public let parameters = [
        AdjustmentParameter("Sharpness", "Sharpening", range: 0...150),
        AdjustmentParameter("SharpenRadius", "Radius", range: 0.5...3, defaultValue: 1, step: 0.1, bigStep: 0.5, decimals: 1),
        AdjustmentParameter("SharpenDetail", "Detail", range: 0...100, defaultValue: 25),
        AdjustmentParameter("SharpenEdgeMasking", "Masking", range: 0...100),
        AdjustmentParameter("LuminanceSmoothing", "Luminance", range: 0...100),
        AdjustmentParameter("LuminanceNoiseReductionDetail", "Lum. Detail", range: 0...100, defaultValue: 50),
        AdjustmentParameter("LuminanceNoiseReductionContrast", "Lum. Contr.", range: 0...100),
        AdjustmentParameter("ColorNoiseReduction", "Color", range: 0...100),
        AdjustmentParameter("ColorNoiseReductionDetail", "Color Detail", range: 0...100, defaultValue: 50),
        AdjustmentParameter("ColorNoiseReductionSmoothness", "Smoothness", range: 0...100, defaultValue: 50),
    ]

    public init() {}

    public func configure(_ raw: CIRAWFilter, settings: DevelopSettings) {
        if raw.isLuminanceNoiseReductionSupported, settings.number("LuminanceSmoothing") != nil {
            raw.luminanceNoiseReductionAmount = Float(value("LuminanceSmoothing", in: settings) / 100)
        }
        if raw.isColorNoiseReductionSupported, settings.number("ColorNoiseReduction") != nil {
            raw.colorNoiseReductionAmount = Float(value("ColorNoiseReduction", in: settings) / 100)
        }
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let luminance = value("LuminanceSmoothing", in: settings) / 100
        let color = value("ColorNoiseReduction", in: settings) / 100
        var out = image
        if luminance > 0 {
            // The raw engine smooths; Detail and Contrast give back fine and local contrast.
            let detail = (value("LuminanceNoiseReductionDetail", in: settings) - 50) / 50
            let contrast = value("LuminanceNoiseReductionContrast", in: settings) / 100
            if detail != 0 {
                out = PresenceGroup.localContrast(out, radius: 1.5 * context.scale, amount: detail * 0.6 * luminance)
            }
            if contrast > 0 {
                out = PresenceGroup.localContrast(out, radius: 8 * context.scale, amount: contrast * 0.5 * luminance)
            }
        }
        if color > 0 {
            let smoothness = value("ColorNoiseReductionSmoothness", in: settings) / 100
            let detail = value("ColorNoiseReductionDetail", in: settings) / 100
            out = Self.smoothChroma(out, radius: 10 * smoothness * (1 - 0.7 * detail) * color * context.scale)
        }
        let amount = value("Sharpness", in: settings) / 100
        let masking = value("SharpenEdgeMasking", in: settings) / 100
        let preview = settings.number(Self.maskPreview) == 1
        guard amount > 0 || preview else { return out }
        let encoded = out.applyingFilter("CILinearToSRGBToneCurve")
        let mask = masking > 0 ? Self.edgeMask(encoded, masking: masking, scale: context.scale) : nil
        if preview {
            let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: out.extent)
            return (mask ?? white).applyingFilter("CISRGBToneCurveToLinear")
        }
        let radius = value("SharpenRadius", in: settings) * context.scale
        let detail = value("SharpenDetail", in: settings) / 100
        // Low Detail leans on the wide pass (soft, few halos); high Detail adds a fine pass.
        var sharp = PresenceGroup.localContrast(encoded, radius: radius, amount: amount * (1 - 0.6 * detail))
        if detail > 0 {
            sharp = PresenceGroup.localContrast(sharp, radius: radius * 0.5, amount: amount * 0.6 * detail)
        }
        if let mask {
            sharp = sharp.applyingFilter(
                "CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: encoded, kCIInputMaskImageKey: mask])
        }
        return sharp.applyingFilter("CISRGBToneCurveToLinear")
    }

    private static let luma = (r: 0.2126, g: 0.7152, b: 0.0722)

    /// 1 on edges, 0 on flat areas; `masking` raises the edge strength a pixel needs to count.
    static func edgeMask(_ encoded: CIImage, masking: Double, scale: Double) -> CIImage {
        let extent = encoded.extent
        let gain = 40.0, threshold = masking * 4
        let w = luma
        let row = { (s: Double) in CIVector(x: w.r * s, y: w.g * s, z: w.b * s, w: 0) }
        return encoded.clampedToExtent()
            .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 1])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": row(gain), "inputGVector": row(gain), "inputBVector": row(gain),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: -threshold, y: -threshold, z: -threshold, w: 1),
            ])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(1.5 * scale, 0.5)])
            .applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
            ])
            .cropped(to: extent)
    }

    /// Keeps each pixel's luminance and takes its chroma from a blurred copy.
    static func smoothChroma(_ image: CIImage, radius: Double) -> CIImage {
        guard radius > 0.3 else { return image }
        let blur = image.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: image.extent)
        return MetalKernels.chromaSmooth.apply(extent: image.extent, arguments: [image, blur]) ?? image
    }
}
