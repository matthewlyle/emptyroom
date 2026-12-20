import CoreImage
import Foundation
import ImageIO

/// `WhiteBalance` is "As Shot" (default) or "Custom". Temperature and Tint only count when it is
/// not "As Shot" or when a preset sets them without it, as Lightroom presets do.
public struct WhiteBalanceGroup: AdjustmentGroup {
    public static let temperature = "Temperature"
    public static let tint = "Tint"
    public static let mode = "WhiteBalance"
    public static let asShot = "As Shot"
    public static let custom = "Custom"

    public let id = "whiteBalance"
    public let title = "White Balance"
    public let parameters = [
        AdjustmentParameter(temperature, "Temperature", range: 2000...50000, defaultValue: 5500, step: 50, bigStep: 500),
        AdjustmentParameter(tint, "Tint", range: -150...150, step: 1, bigStep: 10),
    ]

    public init() {}

    /// The temperature and tint to render with, or nil to keep the camera's.
    public func custom(in settings: DevelopSettings) -> (temperature: Double?, tint: Double?)? {
        if settings.string(Self.mode) == Self.asShot { return nil }
        let t = settings.number(Self.temperature).map { parameters[0].clamped($0) }
        let n = settings.number(Self.tint).map { parameters[1].clamped($0) }
        return t == nil && n == nil ? nil : (t, n)
    }

    /// Lightroom's temperature and tint against the decoder's (fitted on the fixtures, one formula
    /// for the whole range): in mireds the decoder sits `miredShift` below Lightroom's, easing to
    /// `lowShift` above it under about 3200 K; its tint is Lightroom's scaled and offset per
    /// camera model; and a green (negative) tint also pulls the temperature warmer.
    static let miredShift = 15.0
    static let lowShift = 8.0
    static let lowKnee = 315.0
    static let lowWidth = 12.0
    static let tintScale = 0.93
    static let greenWarming = 0.3

    /// The decoder's mireds for Lightroom's `mired`.
    static func decoderMired(_ mired: Double) -> Double {
        let low = 1 / (1 + exp(-(mired - lowKnee) / lowWidth))
        return mired - miredShift + (miredShift + lowShift) * low
    }

    /// The decoder's temperature for Lightroom's `kelvin` at Lightroom's `tint`.
    static func decoderTemperature(_ kelvin: Double, tint: Double) -> Double {
        1e6 / max(decoderMired(1e6 / kelvin) + greenWarming * min(tint, 0), 20)
    }

    /// Lightroom's temperature for the decoder's `kelvin` (the camera's as-shot, tint 0 of the
    /// formula above): `decoderMired` rises with its argument, so bisect.
    static func lightroomTemperature(_ kelvin: Double) -> Double {
        let target = 1e6 / kelvin
        var (lo, hi) = (20.0, 1e6 / 1000)
        for _ in 0..<50 {
            let mid = (lo + hi) / 2
            if decoderMired(mid) < target { lo = mid } else { hi = mid }
        }
        return 1e6 / ((lo + hi) / 2)
    }

    /// Where the decoder puts Lightroom's tint 0, per camera model (its tint axis is calibrated
    /// differently for each sensor); 0 for models not measured.
    static let tintOffsets = ["ILCE-7M2": -6.0, "DSC-RX100M3": 0.0]

    static func tintOffset(of raw: CIRAWFilter) -> Double {
        let tiff = raw.properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespaces)
        return model.flatMap { tintOffsets[$0] } ?? 0
    }

    /// The decoder's tint for Lightroom's `tint` on a camera with `offset`.
    static func decoderTint(_ tint: Double, offset: Double) -> Double { offset + tintScale * tint }
    /// Lightroom's tint for the decoder's `tint` on a camera with `offset`.
    static func lightroomTint(_ tint: Double, offset: Double) -> Double { (tint - offset) / tintScale }

    public func configure(_ raw: CIRAWFilter, settings: DevelopSettings) {
        guard let wb = custom(in: settings) else { return }
        if let t = wb.temperature {
            raw.neutralTemperature = Float(Self.decoderTemperature(t, tint: wb.tint ?? 0))
        }
        if let n = wb.tint { raw.neutralTint = Float(Self.decoderTint(n, offset: Self.tintOffset(of: raw))) }
    }
}
