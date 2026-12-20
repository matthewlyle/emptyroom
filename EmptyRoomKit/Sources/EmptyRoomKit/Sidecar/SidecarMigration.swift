import Foundation

/// Reads a format 1 sidecar, which stored settings under Lightroom's key names, into format 2.
/// This file is the only place the old names live.
enum SidecarMigration {
    /// Format 1 key -> format 2 key, for every setting that has a native equivalent.
    static let renames: [String: String] = {
        var map: [String: String] = [
            "Exposure2012": "exposure", "Contrast2012": "contrast", "Highlights2012": "highlights",
            "Shadows2012": "shadows", "Whites2012": "whites", "Blacks2012": "blacks",
            "WhiteBalance": "whiteBalance", "Temperature": "temperature", "Tint": "tint",
            "Texture": "texture", "Clarity2012": "clarity", "Dehaze": "dehaze",
            "Vibrance": "vibrance", "Saturation": "saturation",
            "ToneCurvePV2012": "toneCurve", "ToneCurvePV2012Red": "toneCurveRed",
            "ToneCurvePV2012Green": "toneCurveGreen", "ToneCurvePV2012Blue": "toneCurveBlue",
            "ConvertToGrayscale": "grayscale",
            "ColorGradeBlending": "gradeBlending", "SplitToningBalance": "gradeBalance",
            "Sharpness": "sharpening", "SharpenRadius": "sharpenRadius", "SharpenDetail": "sharpenDetail",
            "SharpenEdgeMasking": "sharpenMasking",
            "LuminanceSmoothing": "noiseLuminance", "LuminanceNoiseReductionDetail": "noiseLuminanceDetail",
            "LuminanceNoiseReductionContrast": "noiseLuminanceContrast",
            "ColorNoiseReduction": "noiseColor", "ColorNoiseReductionDetail": "noiseColorDetail",
            "ColorNoiseReductionSmoothness": "noiseColorSmoothness",
            "PostCropVignetteAmount": "vignetteAmount", "PostCropVignetteMidpoint": "vignetteMidpoint",
            "PostCropVignetteFeather": "vignetteFeather", "PostCropVignetteRoundness": "vignetteRoundness",
            "PostCropVignetteStyle": "vignetteStyle", "PostCropVignetteHighlightContrast": "vignetteHighlightContrast",
            "GrainAmount": "grainAmount", "GrainSize": "grainSize", "GrainFrequency": "grainRoughness",
            "Orientation": "orientation", "HasCrop": "hasCrop", "CropLeft": "cropLeft", "CropTop": "cropTop",
            "CropRight": "cropRight", "CropBottom": "cropBottom", "CropAngle": "cropAngle",
            "EmptyRoomLUT": "lut", "EmptyRoomLUTOpacity": "lutOpacity",
        ]
        for band in ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"] {
            map["HueAdjustment" + band] = "hue" + band
            map["SaturationAdjustment" + band] = "saturation" + band
            map["LuminanceAdjustment" + band] = "luminance" + band
            map["GrayMixer" + band] = "gray" + band
        }
        for (region, name) in [("Midtone", "Midtone"), ("Global", "Global")] {
            map["ColorGrade\(region)Hue"] = "grade\(name)Hue"
            map["ColorGrade\(region)Sat"] = "grade\(name)Saturation"
            map["ColorGrade\(region)Lum"] = "grade\(name)Luminance"
        }
        for region in ["Shadow", "Highlight"] {
            map["ColorGrade\(region)Lum"] = "grade\(region)Luminance"
            map["SplitToning\(region)Hue"] = "grade\(region)Hue"
            map["SplitToning\(region)Saturation"] = "grade\(region)Saturation"
        }
        return map
    }()

    /// The `ColorGrade…` spelling of shadow and highlight hue and saturation: the same setting as
    /// the split toning keys, and the one that wins when a file has both.
    static let preferred: [String: String] = {
        var map = [String: String]()
        for region in ["Shadow", "Highlight"] {
            map["ColorGrade\(region)Hue"] = "grade\(region)Hue"
            map["ColorGrade\(region)Sat"] = "grade\(region)Saturation"
        }
        return map
    }()

    /// `settings` under format 2 names; `dropped` is true when a key had no native equivalent
    /// (calibration, the parametric curve, the process version, anything unknown).
    static func migrate(_ settings: DevelopSettings) -> (settings: DevelopSettings, dropped: Bool) {
        var out = [String: JSONValue]()
        var dropped = false
        for (key, value) in settings.values.sorted(by: { $0.key < $1.key }) {
            if let new = preferred[key] {
                out[new] = value
            } else if let new = renames[key] {
                if out[new] == nil { out[new] = value }
            } else {
                dropped = true
            }
        }
        return (DevelopSettings(out), dropped)
    }
}
