import Foundation

/// Which settings keys belong to which adjustment group, for choosing what a saved preset holds.
public enum PresetGroups {
    /// Groups a new preset includes unless the user changes it: everything but crop.
    public static var defaultSelection: Set<String> { Set(AdjustmentGroups.all.map(\.id)).subtracting(["crop"]) }

    public static func keys(of group: any AdjustmentGroup) -> Set<String> {
        var keys = Set(group.parameters.map(\.key)).union(group.curveKeys)
        switch group.id {
        case "crop": keys.formUnion(CropFrame.keys + [CropOrientation.key])
        case "whiteBalance": keys.insert(WhiteBalanceGroup.mode)
        case "colorMixer": keys.insert(ColorMixerGroup.grayscale)
        case "calibration": keys.insert("CameraProfile")
        default: break
        }
        return keys
    }

    /// `settings` cut down to the groups in `selection`, the way Lightroom's New Preset does: only
    /// settings the photo has set.
    public static func filter(_ settings: DevelopSettings, groups selection: Set<String>) -> DevelopSettings {
        var allowed = Set<String>()
        for group in AdjustmentGroups.all where selection.contains(group.id) { allowed.formUnion(Self.keys(of: group)) }
        return DevelopSettings(settings.values.filter { allowed.contains($0.key) })
    }

    /// Pastes `copied` onto `target` the way Lightroom's Paste Settings does: every setting of the
    /// chosen groups is replaced, so one the copy doesn't set goes back to its default; other groups are kept.
    public static func paste(_ copied: DevelopSettings, groups selection: Set<String>, onto target: DevelopSettings) -> DevelopSettings {
        let replaced = keys(in: selection)
        let cleared = target.values.filter { !replaced.contains($0.key) }
        return DevelopSettings(cleared).merging(filter(copied, groups: selection))
    }

    private static func keys(in selection: Set<String>) -> Set<String> {
        AdjustmentGroups.all.filter { selection.contains($0.id) }.reduce(into: Set<String>()) { $0.formUnion(keys(of: $1)) }
    }
}

/// Writes a preset as a Lightroom `.xmp` (`crs:` attributes, curves as `rdf:Seq`) that Lightroom
/// also reads.
public enum LightroomPresetWriter {
    static let ns = "http://ns.adobe.com/camera-raw-settings/1.0/"

    public static func xmp(name: String, settings: DevelopSettings, uuid: UUID = UUID()) -> Data {
        var attributes: [String] = []
        var curves: [String] = []
        for (key, value) in settings.values.sorted(by: { $0.key < $1.key }) {
            switch value {
            case .number(let n): attributes.append("crs:\(key)=\"\(format(n))\"")
            case .string(let s): attributes.append("crs:\(key)=\"\(escape(s))\"")
            case .bool(let b): attributes.append("crs:\(key)=\"\(b ? "True" : "False")\"")
            case .array(let points):
                let items = points.compactMap { point -> String? in
                    guard case .array(let xy) = point, xy.count == 2, case .number(let x) = xy[0], case .number(let y) = xy[1]
                    else { return nil }
                    return "     <rdf:li>\(format(x)), \(format(y))</rdf:li>"
                }
                curves.append("   <crs:\(key)>\n    <rdf:Seq>\n\(items.joined(separator: "\n"))\n    </rdf:Seq>\n   </crs:\(key)>")
            case .object, .null: continue
            }
        }
        let header = [
            "crs:PresetType=\"Normal\"", "crs:UUID=\"\(uuid.uuidString)\"", "crs:SupportsAmount=\"True\"",
            "crs:SupportsColor=\"True\"", "crs:SupportsMonochrome=\"True\"", "crs:Version=\"15.0\"", "crs:HasSettings=\"True\"",
        ]
        let all = (header + attributes).map { "   \($0)" }.joined(separator: "\n")
        let text = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="EmptyRoom">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
           xmlns:crs="\(ns)"
        \(all)>
           <crs:Name>
            <rdf:Alt>
             <rdf:li xml:lang="x-default">\(escape(name))</rdf:li>
            </rdf:Alt>
           </crs:Name>
        \(curves.joined(separator: "\n"))
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>

        """
        return Data(text.utf8)
    }

    private static func format(_ n: Double) -> String {
        n == n.rounded() && abs(n) < 1e9 ? String(Int(n)) : String(n)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// The user's own presets: one Lightroom `.xmp` per preset in a single folder.
public struct UserPresets: Sendable {
    public static let packName = "User Presets"

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// A preset waiting to be imported.
    public struct Candidate: Equatable, Sendable {
        public let source: URL
        public let preset: LightroomPreset
    }

    public struct ImportPlan: Equatable, Sendable {
        /// Names no user preset has yet.
        public var fresh: [Candidate]
        /// Names a user preset already has, each with the preset it would replace.
        public var duplicates: [Candidate]
        /// Files that aren't presets.
        public var failed: [URL]
    }

    public enum Resolution: Sendable { case replace, keepBoth }

    // MARK: Reading

    public func load() -> [PresetEntry] {
        files().compactMap { file in
            guard let preset = try? LightroomPreset.parse(contentsOf: file) else { return nil }
            return PresetEntry(id: Self.id(of: file), name: preset.name, settings: preset.settings)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func id(of file: URL) -> String { "\(packName)/\(file.lastPathComponent)" }

    public func url(for entry: PresetEntry) -> URL {
        folder.appending(path: String(entry.id.dropFirst(Self.packName.count + 1)), directoryHint: .notDirectory)
    }

    private func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension.lowercased() == "xmp" }
    }

    private func existing() -> [(url: URL, name: String)] {
        files().compactMap { f in (try? LightroomPreset.parse(contentsOf: f)).map { (f, $0.name) } }
    }

    // MARK: Saving

    /// Writes `settings` cut to `groups` as `<name>.xmp`, replacing a user preset of the same name.
    @discardableResult
    public func save(name: String, settings: DevelopSettings, groups: Set<String>) throws -> PresetEntry {
        let cut = PresetGroups.filter(settings, groups: groups)
        let url = try write(name: name, settings: cut, replacing: existing().first { Self.same($0.name, name) }?.url)
        return PresetEntry(id: Self.id(of: url), name: name, settings: cut)
    }

    public func exists(name: String) -> Bool { existing().contains { Self.same($0.name, name) } }

    // MARK: Importing

    /// Reads `.lrtemplate` and `.xmp` files from `urls`, looking inside folders.
    public func plan(importing urls: [URL]) -> ImportPlan {
        var plan = ImportPlan(fresh: [], duplicates: [], failed: [])
        let known = existing().map(\.name)
        var seen: [String] = []
        for file in Self.presetFiles(in: urls) {
            guard let preset = try? LightroomPreset.parse(contentsOf: file) else { plan.failed.append(file); continue }
            let candidate = Candidate(source: file, preset: preset)
            if known.contains(where: { Self.same($0, preset.name) }) || seen.contains(where: { Self.same($0, preset.name) }) {
                plan.duplicates.append(candidate)
            } else {
                plan.fresh.append(candidate)
            }
            seen.append(preset.name)
        }
        return plan
    }

    /// Writes the candidates. Duplicates replace the user preset of that name, or keep both under
    /// `<name> 2`, `<name> 3`, ….
    @discardableResult
    public func commit(_ plan: ImportPlan, duplicates resolution: Resolution) throws -> Int {
        var count = 0
        for c in plan.fresh {
            try write(name: c.preset.name, settings: c.preset.settings, replacing: nil)
            count += 1
        }
        for c in plan.duplicates {
            switch resolution {
            case .replace:
                try write(name: c.preset.name, settings: c.preset.settings,
                          replacing: existing().first { Self.same($0.name, c.preset.name) }?.url)
            case .keepBoth:
                var n = 2
                while exists(name: "\(c.preset.name) \(n)") { n += 1 }
                try write(name: "\(c.preset.name) \(n)", settings: c.preset.settings, replacing: nil)
            }
            count += 1
        }
        return count
    }

    static func presetFiles(in urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
                out += files.filter { ["lrtemplate", "xmp"].contains($0.pathExtension.lowercased()) }
                    .sorted { $0.path < $1.path }
            } else if ["lrtemplate", "xmp"].contains(url.pathExtension.lowercased()) {
                out.append(url)
            }
        }
        return out
    }

    // MARK: Managing

    public func rename(_ entry: PresetEntry, to name: String) throws {
        let old = url(for: entry)
        let new = try write(name: name, settings: entry.settings, replacing: nil, avoiding: old)
        if new != old { try FileManager.default.removeItem(at: old) }
    }

    /// Removes the preset and returns what `restore` needs to bring it back.
    public func delete(_ entry: PresetEntry) throws -> Deleted {
        let file = url(for: entry)
        let data = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        return Deleted(name: entry.name, file: file, data: data)
    }

    public struct Deleted: Equatable, Sendable {
        public let name: String
        let file: URL
        let data: Data
    }

    public func restore(_ deleted: Deleted) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try deleted.data.write(to: deleted.file, options: .atomic)
    }

    // MARK: Files

    @discardableResult
    private func write(name: String, settings: DevelopSettings, replacing: URL?, avoiding: URL? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = LightroomPresetWriter.xmp(name: name, settings: settings)
        var target = replacing
        if target == nil {
            let base = Self.fileName(name)
            var n = 1
            var candidate = folder.appending(path: "\(base).xmp", directoryHint: .notDirectory)
            while FileManager.default.fileExists(atPath: candidate.path) && candidate != avoiding {
                n += 1
                candidate = folder.appending(path: "\(base) \(n).xmp", directoryHint: .notDirectory)
            }
            target = candidate
        }
        try data.write(to: target!, options: .atomic)
        return target!
    }

    static func fileName(_ name: String) -> String {
        let cleaned = name.map { "/:\\".contains($0) ? "-" : $0 }.map(String.init).joined()
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty || cleaned.hasPrefix(".") ? "Preset" : cleaned
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
