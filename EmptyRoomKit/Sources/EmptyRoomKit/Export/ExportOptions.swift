import Foundation

/// How the longest side of an export is sized.
public enum LongEdge: Codable, Equatable, Hashable, Sendable {
    case original
    case pixels(Int)

    public static let presets: [LongEdge] = [.original, .pixels(4096), .pixels(2048)]
}

/// What the Export sheet chooses, besides where the files go.
public struct ExportOptions: Codable, Equatable, Sendable {
    /// JPEG quality, 1...100.
    public var quality: Int
    public var longEdge: LongEdge
    /// The color space the JPEG is mapped into and tagged with.
    public var colorSpace: OutputGamut

    public init(quality: Int = 90, longEdge: LongEdge = .pixels(4096), colorSpace: OutputGamut = .sRGB) {
        self.quality = quality
        self.longEdge = longEdge
        self.colorSpace = colorSpace
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quality = try c.decode(Int.self, forKey: .quality)
        longEdge = try c.decode(LongEdge.self, forKey: .longEdge)
        colorSpace = try c.decodeIfPresent(OutputGamut.self, forKey: .colorSpace) ?? .sRGB
    }
}

/// What to do with a file that is already in the destination.
public enum ConflictPolicy: String, Codable, Equatable, Sendable {
    case replace, skip, keepBoth
}

/// Export choices that outlive the sheet: the server's Albums folder (from Settings) and the last
/// folder, album and options used. Stored as JSON in the settings directory.
public struct ExportPreferences: Codable, Equatable, Sendable {
    /// The server's Albums folder. Exports default to it.
    public var albumsPath: String
    /// Folder chosen with "Choose Folder…"; nil while the Albums folder is in use.
    public var customFolder: String?
    public var album: String
    public var options: ExportOptions

    public static let defaultAlbumsPath = NSHomeDirectory() + "/Pictures/EmptyRoom Albums"

    public init(albumsPath: String = defaultAlbumsPath, customFolder: String? = nil, album: String = "", options: ExportOptions = .init()) {
        self.albumsPath = albumsPath
        self.customFolder = customFolder
        self.album = album
        self.options = options
    }

    /// The folder exports are written under, before the album subfolder.
    public var baseFolder: URL { URL(filePath: customFolder ?? albumsPath, directoryHint: .isDirectory) }

    public static func file(in directory: URL) -> URL { directory.appending(path: "settings.json") }

    public static func load(from directory: URL) -> ExportPreferences {
        (try? JSONDecoder().decode(ExportPreferences.self, from: Data(contentsOf: file(in: directory)))) ?? ExportPreferences()
    }

    public func save(to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(self).write(to: Self.file(in: directory), options: .atomic)
    }
}
