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
        AdjustmentParameter("noiseLuminance", "Noise Reduction", range: 0...100),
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

        /// Puts the decoder back to these values.
        func restore(_ raw: CIRAWFilter) {
            raw.sharpnessAmount = Float(sharpening / 100)
            raw.detailAmount = Float(detail / 100)
            raw.luminanceNoiseReductionAmount = Float(noiseLuminance / 100)
            raw.colorNoiseReductionAmount = Float(noiseColor / 100)
            raw.moireReductionAmount = Float(moire / 100)
        }
    }

    public func configure(_ raw: CIRAWFilter, settings: DevelopSettings) {
        func set(_ key: String, _ supported: Bool, _ assign: (Float) -> Void) {
            guard supported, settings.number(key) != nil else { return }
            assign(Float(value(key, in: settings) / 100))
        }
        set("sharpening", raw.isSharpnessSupported) { raw.sharpnessAmount = $0 }
        set("detail", raw.isDetailSupported) { raw.detailAmount = $0 }
        set("noiseLuminance", raw.isLuminanceNoiseReductionSupported) { raw.luminanceNoiseReductionAmount = $0 }
        set("noiseColor", raw.isColorNoiseReductionSupported) { raw.colorNoiseReductionAmount = $0 }
        set("moire", raw.isMoireReductionSupported) { raw.moireReductionAmount = $0 }
    }
}
