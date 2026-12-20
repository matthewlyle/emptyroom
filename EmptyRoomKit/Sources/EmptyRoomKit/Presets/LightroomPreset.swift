import Foundation
import os

/// A Lightroom preset read from a `.lrtemplate` (Lua table) or `.xmp` (`crs:` attributes) file.
/// Both formats give the same `settings` for the same preset.
public struct LightroomPreset: Equatable, Sendable {
    public var name: String
    public var settings: DevelopSettings
    /// Things the user should know about this preset, e.g. a camera profile that fell back.
    public var info: [String]
    /// Settings keys the renderer doesn't read. They stay in `settings`.
    public var unknownKeys: [String]
    /// Local edits (masks, healing, red eye) the file holds. They are not read.
    public var localEdits: [String] = []

    public enum ParseError: Error, Equatable {
        case unreadable(String)
        case noSettings
        case unsupportedExtension(String)
    }

    private static let log = Logger(subsystem: "gg.mld.emptyroom", category: "presets")

    public static func parse(contentsOf url: URL) throws -> LightroomPreset {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ParseError.unreadable(error.localizedDescription) }
        let fallback = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "lrtemplate": return try parseLrtemplate(String(decoding: data, as: UTF8.self), fallbackName: fallback)
        case "xmp": return try parseXMP(data, fallbackName: fallback)
        case let ext: throw ParseError.unsupportedExtension(ext)
        }
    }

    public static func parseLrtemplate(_ text: String, fallbackName: String = "Preset") throws -> LightroomPreset {
        let root: JSONValue
        do { root = try LuaTable.parse(text) } catch { throw ParseError.unreadable("\(error)") }
        guard case .object(let top) = root, case .object(let value)? = top["value"],
            case .object(let raw)? = value["settings"]
        else { throw ParseError.noSettings }
        var name = fallbackName
        if case .string(let title)? = top["title"], !title.isEmpty { name = title }
        return make(name: name, raw: raw)
    }

    public static func parseXMP(_ data: Data, fallbackName: String = "Preset") throws -> LightroomPreset {
        let reader = XMPReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw ParseError.unreadable(parser.parserError?.localizedDescription ?? "invalid XML") }
        guard !reader.raw.isEmpty else { throw ParseError.noSettings }
        var preset = make(name: reader.name ?? fallbackName, raw: reader.raw)
        preset.localEdits = reader.localEdits
        return preset
    }

    // MARK: - Normalising

    /// Keys whose text is never a number, even when it looks like one.
    private static let textKeys: Set<String> = [
        "ProcessVersion", "CameraProfile", "ToneCurveName", "ToneCurveName2012", "WhiteBalance", "LookName", "Look",
    ]
    /// Describes the preset file, not the photo: never copied onto a photo.
    static let presetInfoKeys: Set<String> = [
        "PresetType", "UUID", "SupportsAmount", "SupportsColor", "SupportsMonochrome", "SupportsHighDynamicRange",
        "SupportsNormalDynamicRange", "SupportsSceneReferred", "SupportsOutputReferred", "RequiresRGBTables",
        "ShortName", "SortName", "Group", "Cluster", "Description", "Copyright", "Version", "Name",
    ]
    private static let curveKeys = Set(ToneCurveGroup.pointKeys)
    /// Metadata, switches and tone settings the renderer deliberately ignores; not worth counting as unknown.
    private static let metadataKeys: Set<String> = [
        "HasSettings", "ProcessVersion", "CameraProfile", "ToneCurveName2012", "ToneCurveName", "WhiteBalance",
        "ConvertToGrayscale", "EnableCalibration", "EnableColorAdjustments", "EnableDetail", "EnableEffects",
        "EnableSplitToning", "EnableLensCorrections", "EnableToneCurve", "EnableGradientBasedCorrections",
        "EnableRetouch", "EnableRedEye", "EnablePaintBasedCorrections", "EnableCircularGradientBasedCorrections",
    ]
    /// Develop keys of process versions before 2012. Lightroom doesn't apply them to a PV2012 photo,
    /// and a PV2012 preset has no use for them.
    static let legacyKeys: Set<String> = [
        "Exposure", "Brightness", "Contrast", "Shadows", "FillLight", "HighlightRecovery", "Highlight",
        "ToneCurve", "ToneCurveRed", "ToneCurveGreen", "ToneCurveBlue", "ParametricHighlights2010",
    ]
    private static let renderedKeys: Set<String> = {
        var keys = Set<String>()
        for group in AdjustmentGroups.all {
            keys.formUnion(group.parameters.map(\.key))
            keys.formUnion(group.curveKeys)
        }
        return keys
    }()

    static func make(name: String, raw: [String: JSONValue]) -> LightroomPreset {
        var settings: [String: JSONValue] = [:]
        var info: [String] = []

        for (key, value) in raw where key != "HasSettings" && !presetInfoKeys.contains(key) {
            if curveKeys.contains(key) {
                settings[key] = pointCurve(value)
            } else {
                settings[key] = value
            }
        }

        // Process versions before PV2012 (below 6.7) keep their own tone controls.
        let version = settings["ProcessVersion"].flatMap { v -> Double? in
            if case .string(let s) = v { return Double(s) }
            if case .number(let n) = v { return n }
            return nil
        }
        let legacy = settings.keys.filter { legacyKeys.contains($0) }.sorted()
        if !legacy.isEmpty {
            for key in legacy { settings[key] = nil }
            if let version, version < 6.7 {
                info.append("Process version \(version) tone settings (\(legacy.joined(separator: ", "))) skipped; PV2012 only")
            } else {
                info.append("Pre-PV2012 settings skipped: \(legacy.joined(separator: ", "))")
            }
        }

        // A third-party camera profile (VSCO's `PX-680 C`, `… - SO`) can't be loaded: use Adobe Standard.
        if case .string(let profile)? = settings["CameraProfile"], !profile.hasPrefix("Adobe") {
            settings["CameraProfile"] = .string("Adobe Standard")
            info.append("Camera profile \"\(profile)\" isn't available; using the Adobe Standard look")
        }

        let unknown = settings.keys.filter { !renderedKeys.contains($0) && !metadataKeys.contains($0) }.sorted()
        if !unknown.isEmpty {
            log.debug("preset \(name, privacy: .public): \(unknown.count) unknown keys kept, ignored when rendering: \(unknown.joined(separator: ","), privacy: .public)")
        }
        return LightroomPreset(name: name, settings: DevelopSettings(settings), info: info, unknownKeys: unknown)
    }

    /// Curve points as `[[x, y], …]`: a `.lrtemplate` lists them flat, an `.xmp` as `"x,y"` strings.
    private static func pointCurve(_ value: JSONValue) -> JSONValue {
        guard case .array(let items) = value else { return value }
        var numbers: [Double] = []
        for item in items {
            switch item {
            case .number(let n): numbers.append(n)
            case .string(let s):
                numbers.append(contentsOf: s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) })
            case .array(let xy):
                for case .number(let n) in xy { numbers.append(n) }
            default: break
            }
        }
        let pairs = stride(from: 0, to: numbers.count - 1, by: 2).map {
            JSONValue.array([.number(numbers[$0]), .number(numbers[$0 + 1])])
        }
        return .array(pairs)
    }

    fileprivate static func scalar(_ text: String, key: String) -> JSONValue {
        if !textKeys.contains(key), let n = Double(text) { return .number(n) }
        switch text.lowercased() {
        case "true" where !textKeys.contains(key): return .bool(true)
        case "false" where !textKeys.contains(key): return .bool(false)
        default: return .string(text)
        }
    }
}

/// Collects `crs:` attributes and `crs:` children holding an `rdf:Seq` (curves) or `rdf:Alt` (name).
private final class XMPReader: NSObject, XMLParserDelegate {
    var raw: [String: JSONValue] = [:]
    var name: String?
    /// Readable names of the local-edit elements found, in file order.
    var localEdits: [String] = []

    static let localKeys: [String: String] = [
        "MaskGroupBasedCorrections": "Masks",
        "GradientBasedCorrections": "Graduated filters",
        "CircularGradientBasedCorrections": "Radial filters",
        "PaintBasedCorrections": "Brush adjustments",
        "RetouchAreas": "Healing and clone",
        "RedEyeInfo": "Red eye",
    ]
    /// Depth inside a local-edit element, whose nested `rdf:Description`s must not read as photo settings.
    private var localDepth = 0
    private var currentKey: String?
    private var items: [String] = []
    private var text = ""
    private var inItem = false

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
    ) {
        if localDepth > 0 {
            localDepth += 1
            return
        }
        if element.hasPrefix("crs:"), let label = Self.localKeys[String(element.dropFirst(4))] {
            if !localEdits.contains(label) { localEdits.append(label) }
            localDepth = 1
            return
        }
        if element == "rdf:Description" {
            for (k, v) in attributes where k.hasPrefix("crs:") {
                let key = String(k.dropFirst(4))
                raw[key] = LightroomPreset.scalar(v, key: key)
            }
        } else if element.hasPrefix("crs:") {
            currentKey = String(element.dropFirst(4))
            items = []
        } else if element == "rdf:li" {
            inItem = true
            text = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if localDepth == 0, inItem { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if localDepth > 0 {
            localDepth -= 1
            return
        }
        if element == "rdf:li" {
            inItem = false
            items.append(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } else if element.hasPrefix("crs:"), let key = currentKey, key == String(element.dropFirst(4)) {
            if key == "Name" { name = items.first } else if !items.isEmpty { raw[key] = .array(items.map { .string($0) }) }
            currentKey = nil
        }
    }
}
