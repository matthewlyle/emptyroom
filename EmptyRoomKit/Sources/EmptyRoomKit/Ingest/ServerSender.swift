import Foundation

/// The server Library folder, set in Settings. Unset until the owner chooses one.
public struct LibrarySetting: Sendable {
    let file: URL

    public init(directory: URL) {
        file = directory.appending(path: "library-path.txt")
    }

    public var url: URL? {
        let text = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let text, !text.isEmpty else { return nil }
        return URL(filePath: text, directoryHint: .isDirectory)
    }

    public func set(_ url: URL) throws {
        try url.path.write(to: file, atomically: true, encoding: .utf8)
    }
}

/// Moves raws and their sidecars to `<library>/YYYY/YYYY-MM-DD/`.
public enum ServerSender {
    public enum Outcome: Equatable, Sendable {
        case sent(URL)
        case failed(String)
        /// Stopped before this photo started; it is untouched.
        case cancelled
    }

    /// Why a send can't start, or nil. The Library folder itself is never created: an unmounted
    /// share's path would otherwise be made on the local disk.
    public static func problem(library: URL?) -> String? {
        guard let library else { return "Set the server Library folder in Settings first." }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: library.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return "The server Library isn't available at \(library.path). Check that the share is mounted."
        }
        return nil
    }

    /// Sends each photo in turn, calling `progress` after each. A photo's raw and sidecar are
    /// copied to temporary names, checked byte for byte, renamed into place together, and only
    /// then removed locally, so every photo is always complete in at least one place. `cancelled`
    /// is checked between photos.
    public static func run(
        _ photos: [Photo], to library: URL, cancelled: () -> Bool = { false },
        progress: (Photo, Outcome) -> Void = { _, _ in }
    ) -> [Outcome] {
        photos.map { photo in
            let outcome: Outcome
            if cancelled() {
                outcome = .cancelled
            } else {
                do {
                    outcome = .sent(try send(photo, to: library))
                } catch {
                    outcome = .failed("\(photo.url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            progress(photo, outcome)
            return outcome
        }
    }

    static func send(_ photo: Photo, to library: URL) throws -> URL {
        let fm = FileManager.default
        let c = Calendar.current.dateComponents([.year], from: photo.captureDate)
        let folder = library
            .appending(path: String(format: "%04d", c.year!), directoryHint: .isDirectory)
            .appending(path: Importer.dayFolder(photo.captureDate), directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let raw = photo.url
        let sidecar = SidecarFile.url(for: raw)
        let hasSidecar = fm.fileExists(atPath: sidecar.path)
        let rawHash = try Importer.hash(of: raw)
        let sidecarHash = hasSidecar ? try Importer.hash(of: sidecar) : nil

        // The first name where neither file is taken by something else. A raw and sidecar already
        // there and identical are an earlier, interrupted send: nothing to copy.
        let stem = raw.deletingPathExtension().lastPathComponent, ext = raw.pathExtension
        var n = 1
        var rawDestination: URL
        var alreadyThere = false
        while true {
            let name = n == 1 ? raw.lastPathComponent : "\(stem) \(n).\(ext)"
            rawDestination = folder.appending(path: name)
            let sidecarDestination = SidecarFile.url(for: rawDestination)
            if rawDestination.standardizedFileURL == raw.standardizedFileURL { return raw }
            let rawTaken = fm.fileExists(atPath: rawDestination.path)
            let sidecarTaken = fm.fileExists(atPath: sidecarDestination.path)
            if !rawTaken && !sidecarTaken { break }
            if rawTaken, try Importer.hash(of: rawDestination) == rawHash {
                if let sidecarHash {
                    if sidecarTaken, try Importer.hash(of: sidecarDestination) == sidecarHash { alreadyThere = true; break }
                } else {
                    // No local sidecar: an earlier send got as far as removing it, so the raw
                    // already on the server is this photo.
                    alreadyThere = true; break
                }
            }
            n += 1
        }

        if !alreadyThere {
            let sidecarDestination = SidecarFile.url(for: rawDestination)
            var partials: [URL] = []
            var placed: [URL] = []
            do {
                let rawPartial = folder.appending(path: ".\(UUID().uuidString).partial")
                partials.append(rawPartial)
                try fm.copyItem(at: raw, to: rawPartial)
                guard try Importer.hash(of: rawPartial) == rawHash else { throw ImportError.verificationFailed(raw.lastPathComponent) }
                var sidecarPartial: URL?
                if let sidecarHash {
                    let partial = folder.appending(path: ".\(UUID().uuidString).partial")
                    partials.append(partial)
                    try fm.copyItem(at: sidecar, to: partial)
                    guard try Importer.hash(of: partial) == sidecarHash else { throw ImportError.verificationFailed(sidecar.lastPathComponent) }
                    sidecarPartial = partial
                }
                try fm.moveItem(at: rawPartial, to: rawDestination)
                placed.append(rawDestination)
                if let sidecarPartial {
                    try fm.moveItem(at: sidecarPartial, to: sidecarDestination)
                    placed.append(sidecarDestination)
                }
            } catch {
                for url in partials + placed { try? fm.removeItem(at: url) }
                throw error
            }
        }

        // Both are on the server and verified. Sidecar first, so a half-removed photo still has its raw.
        if hasSidecar { try fm.removeItem(at: sidecar) }
        try fm.removeItem(at: raw)
        return rawDestination
    }
}
