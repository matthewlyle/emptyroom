import Foundation

/// Opens a raw that has a Lightroom `.xmp` and no `.emptyroom` with the xmp's settings as its first
/// history step. The `.xmp` is only read; the `.emptyroom` is written on the first edit.
public enum LightroomImport {
    public static let label = "Imported from Lightroom"

    public struct Result: Equatable, Sendable {
        public var settings: DevelopSettings
        public var info: [String]
    }

    /// `DSC01234.ARW` -> `DSC01234.xmp`, Lightroom's name for a raw's sidecar.
    public static func xmpURL(for photo: URL) -> URL? {
        let base = photo.deletingPathExtension()
        return ["xmp", "XMP"].map { base.appendingPathExtension($0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Nil when there is no readable `.xmp` with develop settings next to the photo.
    public static func load(for photo: URL) -> Result? {
        guard let url = xmpURL(for: photo), let preset = try? LightroomPreset.parse(contentsOf: url),
            !preset.settings.values.isEmpty
        else { return nil }
        var info = preset.info
        if !preset.localEdits.isEmpty {
            info.append("Not imported: \(preset.localEdits.joined(separator: ", ")) (local edits)")
        }
        return Result(settings: preset.settings, info: info)
    }
}
