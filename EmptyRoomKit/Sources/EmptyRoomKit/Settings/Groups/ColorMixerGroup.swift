import CoreImage
import Foundation

/// Lightroom's color mixer: hue, saturation and luminance for 8 color bands, and black & white with
/// a gray mixer. One kernel pass (`erColorMixer`) does all of it.
public struct ColorMixerGroup: AdjustmentGroup {
    public static let bands = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
    /// Hue in degrees at the center of each band; `erColorMixer` uses the same.
    static let centers: [Double] = [0, 30, 60, 120, 180, 240, 275, 315]
    public static let grayscale = "ConvertToGrayscale"

    public enum Channel: String, CaseIterable, Identifiable, Sendable {
        case hue = "HueAdjustment", saturation = "SaturationAdjustment"
        case luminance = "LuminanceAdjustment", gray = "GrayMixer"
        public var id: String { rawValue }
        public func key(_ band: String) -> String { rawValue + band }
    }

    public let id = "colorMixer"
    public let title = "Color Mixer"
    public var curveKeys: [String] { [Self.grayscale] }
    public let parameters: [AdjustmentParameter] = Channel.allCases.flatMap { channel in
        Self.bands.map { AdjustmentParameter(channel.key($0), $0, range: -100...100) }
    }

    public init() {}

    public static func parameters(for channel: Channel) -> [AdjustmentParameter] {
        bands.map { AdjustmentParameter(channel.key($0), $0, range: -100...100) }
    }

    /// The band whose center is nearest the hue of this color (display-encoded RGB, 0…1); nil for
    /// colors too close to gray to have one.
    public static func band(red r: Double, green g: Double, blue b: Double) -> String? {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        guard mx > 0, d / mx > 0.08 else { return nil }
        var h: Double
        if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
        h *= 60
        if h < 0 { h += 360 }
        let nearest = centers.indices.min { a, c in
            let da = abs(h - centers[a]), dc = abs(h - centers[c])
            return min(da, 360 - da) < min(dc, 360 - dc)
        }!
        return bands[nearest]
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let isGray: Bool
        if case .bool(true)? = settings.values[Self.grayscale] { isGray = true } else { isGray = false }
        func vectors(_ channel: Channel) -> [CIVector] {
            let v = Self.bands.map { value(channel.key($0), in: settings) }
            return [CIVector(x: v[0], y: v[1], z: v[2], w: v[3]), CIVector(x: v[4], y: v[5], z: v[6], w: v[7])]
        }
        let (hue, sat, lum, gray) = (vectors(.hue), vectors(.saturation), vectors(.luminance), vectors(.gray))
        let touched = parameters.contains { value($0.key, in: settings) != 0 }
        guard isGray || touched else { return image }
        return MetalKernels.colorMixer.apply(
            extent: image.extent,
            arguments: [image] + hue + sat + lum + gray + [isGray ? 1.0 : 0.0]) ?? image
    }
}
