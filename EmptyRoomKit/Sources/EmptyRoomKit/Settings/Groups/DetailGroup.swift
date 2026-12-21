import CoreImage

/// Sharpening, detail, noise reduction and moiré reduction: all of them the raw decoder's own
/// (`CIRAWFilter`), which runs them on the raw data inside the cached develop stage.
///
/// Settings hold the decoder's amount ×100. The decoder's defaults differ per photo (`Defaults`),
/// so a slider's default is read from the photo and a setting is only stored once it differs.
public struct DetailGroup: AdjustmentGroup {
    public static let keys = ["sharpening", "detail", "noiseLuminance", "noiseColor", "moire"]

    public let id = "detail"
    public let title = "Detail"
    public let parameters = [
        AdjustmentParameter("sharpening", "Sharpening", range: 0...200),
        AdjustmentParameter("detail", "Detail", range: 0...100),
        AdjustmentParameter("noiseLuminance", "Noise", range: 0...100),
        AdjustmentParameter("noiseColor", "Color Noise", range: 0...100),
        AdjustmentParameter("moire", "Moiré", range: 0...100),
    ]

    public init() {}

    /// What the decoder uses for one photo when no setting says otherwise, in slider units.
    public struct Defaults: Sendable, Equatable {
        public var sharpening: Double, detail: Double, noiseLuminance: Double, noiseColor: Double, moire: Double

        init(_ raw: CIRAWFilter) {
            sharpening = Double(raw.sharpnessAmount) * 100
            detail = Double(raw.detailAmount) * 100
            noiseLuminance = Double(raw.luminanceNoiseReductionAmount) * 100
            noiseColor = Double(raw.colorNoiseReductionAmount) * 100
            moire = Double(raw.moireReductionAmount) * 100
        }

        public subscript(key: String) -> Double? {
            switch key {
            case "sharpening": sharpening
            case "detail": detail
            case "noiseLuminance": noiseLuminance
            case "noiseColor": noiseColor
            case "moire": moire
            default: nil
            }
        }

        /// The decoder amounts (0...1, in `keys` order) for `settings`: a stored value, else this default.
        func amounts(for settings: DevelopSettings) -> [Float] {
            DetailGroup.keys.map { key in
                Float(settings.number(key).map { _ in DetailGroup().value(key, in: settings) } ?? self[key]! ) / 100
            }
        }
    }

    /// Hands decoder amounts from `Defaults.amounts(for:)` to the decoder. Only done when about to decode:
    /// the decoder slows down (~10 ms a call) once an amount has changed, so a draft never touches it.
    static func apply(_ amounts: [Float], to raw: CIRAWFilter) {
        raw.sharpnessAmount = amounts[0]
        raw.detailAmount = amounts[1]
        raw.luminanceNoiseReductionAmount = amounts[2]
        raw.colorNoiseReductionAmount = amounts[3]
        raw.moireReductionAmount = amounts[4]
    }
}
