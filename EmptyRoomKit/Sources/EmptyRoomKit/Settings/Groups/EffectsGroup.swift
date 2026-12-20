import CoreImage

/// Post-crop vignette and film grain. Grain is sized as a fraction of the image's long side and
/// its pattern is a pure function of position inside the image, so every render scale and every
/// export size shows the same grain, and re-rendering gives the same pixels.
public struct EffectsGroup: AdjustmentGroup {
    public let id = "effects"
    public let title = "Effects"
    public let parameters = [
        AdjustmentParameter("vignetteAmount", "Vignette", range: -100...100),
        AdjustmentParameter("vignetteMidpoint", "Midpoint", range: 0...100, defaultValue: 50),
        AdjustmentParameter("vignetteFeather", "Feather", range: 0...100, defaultValue: 50),
        AdjustmentParameter("vignetteRoundness", "Roundness", range: -100...100),
        /// 1 highlight priority, 2 color priority, 3 paint overlay.
        AdjustmentParameter("vignetteStyle", "Style", range: 1...3, defaultValue: 1),
        AdjustmentParameter("vignetteHighlightContrast", "Highlight Contrast", range: 0...100),
        AdjustmentParameter("grainAmount", "Grain", range: 0...100),
        AdjustmentParameter("grainSize", "Grain Size", range: 0...100, defaultValue: 25),
        AdjustmentParameter("grainRoughness", "Roughness", range: 0...100, defaultValue: 50),
    ]

    public init() {}

    /// Grain cell size as a fraction of the long side: about 2.4 px of a 6000 px image at size 25.
    static func grainCell(size: Double) -> Double { 0.00015 + size / 100 * 0.001 }
    static let grainSeed: Float = 3.7

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        var out = image
        let e = image.extent
        let geo = CIVector(x: e.minX, y: e.minY, z: e.width, w: e.height)
        let vignette = value("vignetteAmount", in: settings)
        if vignette != 0 {
            out = MetalKernels.vignette.apply(extent: e, arguments: [
                out, geo,
                CIVector(
                    x: vignette / 100, y: value("vignetteMidpoint", in: settings) / 100,
                    z: value("vignetteFeather", in: settings) / 100,
                    w: value("vignetteRoundness", in: settings) / 100),
                CIVector(
                    x: value("vignetteStyle", in: settings).rounded(),
                    y: value("vignetteHighlightContrast", in: settings) / 100, z: 0, w: 0),
            ]) ?? out
        }
        let grain = value("grainAmount", in: settings)
        if grain != 0 {
            let cell = max(Self.grainCell(size: value("grainSize", in: settings)) * max(e.width, e.height), 0.75)
            out = MetalKernels.grain.apply(extent: e, arguments: [
                out, geo,
                CIVector(
                    x: grain / 100 * 0.25, y: cell, z: value("grainRoughness", in: settings) / 100,
                    w: CGFloat(Self.grainSeed)),
                WorkingSpace.luminanceVector,
            ]) ?? out
        }
        return out
    }
}
