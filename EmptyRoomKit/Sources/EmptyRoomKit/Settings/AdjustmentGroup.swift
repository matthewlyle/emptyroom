import CoreImage

/// One slider of an adjustment group, under Lightroom's parameter name and range.
public struct AdjustmentParameter: Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let label: String
    public let range: ClosedRange<Double>
    public let defaultValue: Double
    /// Arrow-key step, and the larger step with ⇧.
    public let step: Double
    public let bigStep: Double
    public let decimals: Int

    public init(
        _ key: String, _ label: String, range: ClosedRange<Double>, defaultValue: Double = 0,
        step: Double = 1, bigStep: Double = 10, decimals: Int = 0
    ) {
        self.key = key
        self.label = label
        self.range = range
        self.defaultValue = defaultValue
        self.step = step
        self.bigStep = bigStep
        self.decimals = decimals
    }

    public func clamped(_ value: Double) -> Double { min(max(value, range.lowerBound), range.upperBound) }
}

/// What a render stage knows about the render it is part of.
public struct RenderContext: Sendable {
    /// Fraction of full resolution being rendered. Pixel radii scale with it.
    public var scale: Double

    public init(scale: Double) { self.scale = scale }
}

/// A family of adjustments (white balance, light, presence, later curves, color mixer, …): its
/// parameters and its render stages. Add a group by adding a file and listing it in
/// `AdjustmentGroups.all`.
public protocol AdjustmentGroup: Sendable {
    var id: String { get }
    var title: String { get }
    var parameters: [AdjustmentParameter] { get }
    /// Settings keys that hold something other than a slider value (curve points, a LUT file name).
    var curveKeys: [String] { get }
    /// False for a group a tool owns (Crop): it renders but has no section in the adjustments panel.
    var showsInPanel: Bool { get }
    /// Raw stage: set what the raw engine handles itself (white balance, exposure).
    func configure(_ raw: CIRAWFilter, settings: DevelopSettings)
    /// Image stage, run on the developed raw in the working color space, in list order.
    func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage
}

public extension AdjustmentGroup {
    var curveKeys: [String] { [] }
    var showsInPanel: Bool { true }
    func configure(_ raw: CIRAWFilter, settings: DevelopSettings) {}
    func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage { image }

    /// The group's value for `key`, clamped to its range, or the parameter's default.
    func value(_ key: String, in settings: DevelopSettings) -> Double {
        guard let p = parameters.first(where: { $0.key == key }) else { return 0 }
        return settings.number(key).map(p.clamped) ?? p.defaultValue
    }
}

/// Every adjustment group, in panel and render order.
public enum AdjustmentGroups {
    public static let all: [any AdjustmentGroup] = [CropGroup(), WhiteBalanceGroup(), LightGroup(), PresenceGroup(), CalibrationGroup(), ToneCurveGroup(), ColorMixerGroup(), ColorGradingGroup(), LUTGroup(), DetailGroup(), EffectsGroup()]
}
