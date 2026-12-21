import CoreImage
import Foundation

/// The color mixer: hue, saturation and luminance for 8 color bands, and black & white with
/// a gray mixer. One kernel pass (`erColorMixer`) does all of it.
public struct ColorMixerGroup: AdjustmentGroup {
    public static let bands = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]
    /// OkLCh hue in degrees at the center of each band; `erBandWeights` uses the same.
    static let centers: [Double] = [29, 65, 110, 146, 193, 264, 298, 331]
    public static let grayscale = "grayscale"

    public enum Channel: String, CaseIterable, Identifiable, Sendable {
        case hue = "hue", saturation = "saturation"
        case luminance = "luminance", gray = "gray"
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

    /// The band whose center is nearest the OkLCh hue of this color (display-encoded Display P3 RGB,
    /// 0…1); nil for colors too close to gray to have one.
    public static func band(red r: Double, green g: Double, blue b: Double) -> String? {
        let lab = WorkingSpace.oklab(SIMD3(
            WorkingSpace.displayDecode(r), WorkingSpace.displayDecode(g), WorkingSpace.displayDecode(b)))
        guard (lab.y * lab.y + lab.z * lab.z).squareRoot() > 0.02 else { return nil }
        let h = WorkingSpace.oklchHue(lab)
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
            arguments: [image] + hue + sat + lum + gray + [isGray ? 1.0 : 0.0, WorkingSpace.luminanceVector]) ?? image
    }
}
