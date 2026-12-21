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

    /// Display-encoded Display P3 RGB (0…1) of a mid-light, moderately chromatic color at this OkLCh
    /// hue in degrees, gamut-clamped: what a hue slider's track shows.
    public static func hueSwatch(_ hue: Double) -> (r: Double, g: Double, b: Double) {
        let rad = hue * .pi / 180
        let c = WorkingSpace.fromOklab(SIMD3(0.75, 0.12 * cos(rad), 0.12 * sin(rad)))
        func enc(_ x: Double) -> Double { WorkingSpace.displayEncode(min(max(x, 0), 1)) }
        return (enc(c.x), enc(c.y), enc(c.z))
    }

    /// The kernel's tint for one region: an Oklab a, b offset (chroma 0.08 × saturation at the OkLCh
    /// hue, so it doesn't change lightness) and an L offset.
    func tint(_ region: Region, in settings: DevelopSettings) -> CIVector {
        let hue = value(region.hueKey, in: settings) * .pi / 180
        let sat = value(region.saturationKey, in: settings) / 100
        let lum = value(region.luminanceKey, in: settings) / 100
        let k = sat * 0.08
        return CIVector(x: k * cos(hue), y: k * sin(hue), z: 0, w: lum * 0.07)
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let touched = parameters.contains { $0.key != Self.blending.key && $0.key != Self.balance.key && value($0.key, in: settings) != 0 }
        guard touched else { return image }
        let balance = value(Self.balance.key, in: settings) / 100
        let blend = value(Self.blending.key, in: settings) / 100
        return MetalKernels.colorGrade.apply(
            extent: image.extent,
            arguments: [image] + Region.allCases.map { tint($0, in: settings) }
                + [cbrt(WorkingSpace.midGray) + 0.04 - 0.3 * balance, 0.05 + 0.45 * blend]) ?? image
    }
}
