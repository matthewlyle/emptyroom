import Foundation

/// A preset ready to apply: its settings, parsed once when the library loads.
public struct PresetEntry: Identifiable, Equatable, Sendable {
    /// The file's path inside the pack folder; unique across packs.
    public let id: String
    public let name: String
    public let settings: DevelopSettings

    public init(id: String, name: String, settings: DevelopSettings) {
        self.id = id
        self.name = name
        self.settings = settings
    }
}

public struct PresetPack: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let presets: [PresetEntry]

    public init(name: String, presets: [PresetEntry]) {
        self.name = name
        self.presets = presets
    }
}

/// The presets bundled with the app: `Presets/<pack>/…/<name>.lrtemplate`, copied in at build time.
public enum PresetLibrary {
    public static func bundledFolder(_ bundle: Bundle = .main) -> URL? {
        bundle.resourceURL?.appending(path: "Presets", directoryHint: .isDirectory)
    }

    /// Every pack under `folder`, packs and presets sorted by name. Files that don't parse are left out.
    public static func load(from folder: URL) -> [PresetPack] {
        let fm = FileManager.default
        let packDirs = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return packDirs.compactMap { dir -> PresetPack? in
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                let files = fm.enumerator(at: dir, includingPropertiesForKeys: nil)
            else { return nil }
            var entries: [PresetEntry] = []
            for case let file as URL in files where ["lrtemplate", "xmp"].contains(file.pathExtension.lowercased()) {
                guard let preset = try? LightroomPreset.parse(contentsOf: file) else { continue }
                let id = String(file.path.dropFirst(dir.path.count + 1))
                entries.append(PresetEntry(id: "\(dir.lastPathComponent)/\(id)", name: preset.name, settings: preset.settings))
            }
            guard !entries.isEmpty else { return nil }
            entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return PresetPack(name: dir.lastPathComponent, presets: entries)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Lightroom's preset Amount: how far each numeric setting a preset sets moves from where it was.
public enum PresetBlend {
    /// `preset` on top of `base`. At 0 the result is `base`, at 1 the preset's values; above 1 it goes
    /// past them, clamped to each slider's range. Settings the preset doesn't set are kept; values
    /// that aren't numbers (curves, names) switch to the preset's from half way.
    public static func apply(_ preset: DevelopSettings, to base: DevelopSettings, amount: Double) -> DevelopSettings {
        var parameters: [String: AdjustmentParameter] = [:]
        for group in AdjustmentGroups.all { for p in group.parameters { parameters[p.key] = p } }
        var result = base
        for (key, value) in preset.values {
            if case .number(let target) = value {
                let p = parameters[key]
                let from = base.number(key) ?? p?.defaultValue ?? 0
                let blended = from + (target - from) * amount
                result.values[key] = .number(p?.clamped(blended) ?? blended)
            } else if amount >= 0.5 {
                result.values[key] = value
            }
        }
        return result
    }
}
