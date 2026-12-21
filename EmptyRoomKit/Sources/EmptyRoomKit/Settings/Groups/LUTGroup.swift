import CoreImage

/// A `.cube` LUT from the LUT folder, run after the color adjustments and blended in by opacity.
/// The settings hold the file name (`EmptyRoomLUT`) and the opacity in percent.
public struct LUTGroup: AdjustmentGroup {
    public static let file = "lut"
    public static let opacity = "lutOpacity"

    public let id = "lut"
    public let title = "LUT"
    public let parameters = [
        AdjustmentParameter(LUTGroup.opacity, "Opacity", range: 0...100, defaultValue: 100),
    ]
    public var curveKeys: [String] { [Self.file, LUTInput.settingsKey] }

    public init() {}

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        guard let name = settings.string(Self.file) else { return image }
        let opacity = value(Self.opacity, in: settings) / 100
        guard opacity > 0, let cube = LUTLibrary.shared.cube(named: name) else { return image }
        let input = LUTInput(settings: settings)
        let m = input.matrices
        let (dmin, dmax) = (cube.lut.domainMin, cube.lut.domainMax)
        let lo = CIVector(x: CGFloat(dmin.x), y: CGFloat(dmin.y), z: CGFloat(dmin.z))
        let hi = CIVector(x: CGFloat(dmax.x), y: CGFloat(dmax.y), z: CGFloat(dmax.z))
        // The lookup runs on the LUT's own input encoding; the result is blended in the output space.
        guard let encoded = MetalKernels.lutIn.apply(
            extent: image.extent, arguments: [image, input.transfer] + m.toInput + [lo, hi])
        else { return image }
        let looked = encoded.applyingFilter("CIColorCube", parameters: [
            "inputCubeDimension": cube.dimension,
            "inputCubeData": cube.data,
        ])
        let carry: Float = input == .slog3 || input == .acescct ? 0 : 1
        return MetalKernels.lutOut.apply(
            extent: image.extent,
            arguments: [image, looked, input.transfer, carry, Float(opacity), cube.outMin, cube.outScale] + m.toInput + m.toOutput + m.fromOutput + [lo, hi]) ?? image
    }
}
