import CoreImage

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

    public func configure(_ raw: CIRAWFilter, settings: DevelopSettings) {
        guard let wb = custom(in: settings) else { return }
        if let t = wb.temperature { raw.neutralTemperature = Float(t) }
        if let n = wb.tint { raw.neutralTint = Float(n) }
    }
}
