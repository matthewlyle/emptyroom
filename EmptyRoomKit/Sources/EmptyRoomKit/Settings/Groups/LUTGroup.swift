import CoreImage

/// A `.cube` LUT from the LUT folder, run after the color adjustments and blended in by opacity.
/// The settings hold the file name (`EmptyRoomLUT`) and the opacity in percent.
public struct LUTGroup: AdjustmentGroup {
    public static let file = "EmptyRoomLUT"
    public static let opacity = "EmptyRoomLUTOpacity"

    public let id = "lut"
    public let title = "LUT"
    public let parameters = [
        AdjustmentParameter(LUTGroup.opacity, "Opacity", range: 0...100, defaultValue: 100),
    ]
    public var curveKeys: [String] { [Self.file] }

    public init() {}

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        guard let name = settings.string(Self.file) else { return image }
        let opacity = value(Self.opacity, in: settings) / 100
        guard opacity > 0, let cube = LUTLibrary.shared.cube(named: name, opacity: opacity) else { return image }
        // LUTs are graded on display-encoded color: the filter converts into Display P3, looks up, converts back.
        return image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": cube.dimension,
            "inputCubeData": cube.data,
            "inputColorSpace": PhotoRenderer.displayColorSpace,
            "inputExtrapolate": true,
        ])
    }
}
