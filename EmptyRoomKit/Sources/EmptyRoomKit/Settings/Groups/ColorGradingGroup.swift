import CoreImage
import Foundation

/// Color grading: a hue/saturation/luminance tint for shadows, midtones, highlights and
/// the whole image, plus blending and balance.
public struct ColorGradingGroup: AdjustmentGroup {
    public enum Region: String, CaseIterable, Identifiable, Sendable {
        case shadows, midtones, highlights, global
        public var id: String { rawValue }
        public var title: String { rawValue.capitalized }

        public var hueKey: String {
            switch self {
            case .shadows: "gradeShadowHue"
            case .midtones: "gradeMidtoneHue"
            case .highlights: "gradeHighlightHue"
            case .global: "gradeGlobalHue"
            }
        }
        public var saturationKey: String {
            switch self {
            case .shadows: "gradeShadowSaturation"
            case .midtones: "gradeMidtoneSaturation"
            case .highlights: "gradeHighlightSaturation"
            case .global: "gradeGlobalSaturation"
            }
        }
        public var luminanceKey: String {
            switch self {
            case .shadows: "gradeShadowLuminance"
            case .midtones: "gradeMidtoneLuminance"
            case .highlights: "gradeHighlightLuminance"
            case .global: "gradeGlobalLuminance"
            }
        }
        public var parameters: [AdjustmentParameter] {
            [AdjustmentParameter(hueKey, "Hue", range: 0...360),
             AdjustmentParameter(saturationKey, "Saturation", range: 0...100),
             AdjustmentParameter(luminanceKey, "Luminance", range: -100...100)]
        }
    }

    public static let blending = AdjustmentParameter("gradeBlending", "Blending", range: 0...100, defaultValue: 50)
    public static let balance = AdjustmentParameter("gradeBalance", "Balance", range: -100...100)

    public let id = "colorGrading"
    public let title = "Color Grading"
    public let parameters: [AdjustmentParameter] =
        Region.allCases.flatMap(\.parameters) + [ColorGradingGroup.blending, ColorGradingGroup.balance]

    public init() {}

    /// Display-encoded RGB of a fully saturated color at this hue in degrees.
    static func hueRGB(_ hue: Double) -> (r: Double, g: Double, b: Double) {
        let h = (hue - 360 * floor(hue / 360)) / 60
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        switch Int(h) {
        case 0: return (1, x, 0)
        case 1: return (x, 1, 0)
        case 2: return (0, 1, x)
        case 3: return (0, x, 1)
        case 4: return (x, 0, 1)
        default: return (1, 0, x)
        }
    }

    /// The kernel's tint for one region: a chroma offset (the hue color minus its own luma, scaled by
    /// saturation, so the tint doesn't change brightness) and a luminance offset.
    func tint(_ region: Region, in settings: DevelopSettings) -> CIVector {
        let hue = value(region.hueKey, in: settings)
        let sat = value(region.saturationKey, in: settings) / 100
        let lum = value(region.luminanceKey, in: settings) / 100
        let c = Self.hueRGB(hue)
        let w = WorkingSpace.luminanceWeights
        let y = w.x * c.r + w.y * c.g + w.z * c.b
        let k = sat * 0.18
        return CIVector(x: (c.r - y) * k, y: (c.g - y) * k, z: (c.b - y) * k, w: lum * 0.07)
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let touched = parameters.contains { $0.key != Self.blending.key && $0.key != Self.balance.key && value($0.key, in: settings) != 0 }
        guard touched else { return image }
        let balance = value(Self.balance.key, in: settings) / 100
        let blend = value(Self.blending.key, in: settings) / 100
        return MetalKernels.colorGrade.apply(
            extent: image.extent,
            arguments: [image] + Region.allCases.map { tint($0, in: settings) }
                + [WorkingSpace.shapedMidGray + 0.04 - 0.3 * balance, 0.05 + 0.45 * blend, WorkingSpace.luminanceVector]) ?? image
    }
}
