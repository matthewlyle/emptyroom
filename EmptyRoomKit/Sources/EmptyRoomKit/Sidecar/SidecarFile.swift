import Foundation

/// What opening `<raw>.emptyroom` found.
public enum SidecarLoad: Equatable, Sendable {
    case none
    case loaded(Sidecar)
    /// Written by a newer build: shown read-only, never overwritten. `current` is a best-effort read.
    case newer(format: Int, current: DevelopSettings?)
    /// Not valid JSON for this format: the photo opens unedited and the file is left alone.
    case unreadable(String)
}

/// Reads and writes the sidecar next to a raw. Only the sidecar is ever written; the raw is not.
public enum SidecarFile {
    public static let pathExtension = "emptyroom"

    /// `DSC01234.ARW` -> `DSC01234.ARW.emptyroom`.
    public static func url(for photo: URL) -> URL {
        photo.appendingPathExtension(pathExtension)
    }

    public static func load(for photo: URL) -> SidecarLoad {
        let data: Data
        do {
            data = try Data(contentsOf: url(for: photo))
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return .none
        } catch {
            return .unreadable("\(error)")
        }
        return decode(data)
    }

    public static func decode(_ data: Data) -> SidecarLoad {
        struct Probe: Decodable { var format: Int; var current: DevelopSettings? }
        let decoder = makeDecoder()
        do {
            let probe = try decoder.decode(Probe.self, from: data)
            if probe.format > Sidecar.currentFormat { return .newer(format: probe.format, current: probe.current) }
            return .loaded(try decoder.decode(Sidecar.self, from: data))
        } catch {
            return .unreadable("\(error)")
        }
    }

    public static func encode(_ sidecar: Sidecar) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(sidecar)
    }

    /// Atomic: written to a temporary file and renamed over the sidecar.
    public static func save(_ sidecar: Sidecar, for photo: URL) throws {
        try encode(sidecar).write(to: url(for: photo), options: .atomic)
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
