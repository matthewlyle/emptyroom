import CryptoKit
import Foundation

/// The photos already copied in, remembered by `CardPhoto.key`.
public struct ImportLedger: Sendable {
    let file: URL
    public private(set) var keys: Set<String>

    public init(directory: URL) {
        file = directory.appending(path: "imported.json")
        let list = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: file))) ?? []
        keys = Set(list)
    }

    public func contains(_ photo: CardPhoto) -> Bool { keys.contains(photo.key) }

    public mutating func record(_ photo: CardPhoto) throws {
        keys.insert(photo.key)
        try JSONEncoder().encode(keys.sorted()).write(to: file, options: .atomic)
    }
}

public enum ImportError: Error, Equatable {
    /// The copy's contents differ from the source; the copy was removed.
    case verificationFailed(String)
}

/// Copies raws from a card into `<inbox>/YYYY-MM-DD/`. Reads the card, never writes to it.
public enum Importer {
    public enum Outcome: Equatable, Sendable {
        case imported(URL)
        case skipped
        case failed(String)
    }

    /// Imports each photo in turn, calling `progress` after each. Failures don't stop the rest.
    public static func run(
        _ photos: [CardPhoto], into inbox: URL, ledger: inout ImportLedger,
        progress: (CardPhoto, Outcome) -> Void = { _, _ in }
    ) -> [Outcome] {
        photos.map { photo in
            let outcome: Outcome
            if ledger.contains(photo) {
                outcome = .skipped
            } else {
                do {
                    let destination = try copy(photo, into: inbox)
                    try ledger.record(photo)
                    outcome = .imported(destination)
                } catch {
                    outcome = .failed("\(photo.url.lastPathComponent): \(error)")
                }
            }
            progress(photo, outcome)
            return outcome
        }
    }

    /// Copies to a temporary name, checks it byte for byte (SHA-256) against the source, then
    /// renames it into place. An identical file already there counts as the copy; a different
    /// one with the same name gets ` 2`, ` 3`, … before the extension.
    static func copy(_ photo: CardPhoto, into inbox: URL) throws -> URL {
        let fm = FileManager.default
        let folder = inbox.appending(path: dayFolder(photo.captureDate), directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let sourceHash = try hash(of: photo.url)
        let name = photo.url.deletingPathExtension().lastPathComponent
        let ext = photo.url.pathExtension
        var destination = folder.appending(path: photo.url.lastPathComponent)
        var n = 1
        while fm.fileExists(atPath: destination.path) {
            if try hash(of: destination) == sourceHash { return destination }
            n += 1
            destination = folder.appending(path: "\(name) \(n).\(ext)")
        }
        let partial = folder.appending(path: ".\(UUID().uuidString).partial")
        do {
            try fm.copyItem(at: photo.url, to: partial)
            guard try hash(of: partial) == sourceHash else {
                throw ImportError.verificationFailed(photo.url.lastPathComponent)
            }
            try fm.moveItem(at: partial, to: destination)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
        return destination
    }

    public static func dayFolder(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func hash(of url: URL) throws -> SHA256Digest {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize()
    }
}

/// The Inbox folder, set in Settings.
public struct InboxSetting: Sendable {
    let file: URL
    public static let defaultPath = NSHomeDirectory() + "/Pictures/EmptyRoom Inbox"

    public init(directory: URL) {
        file = directory.appending(path: "inbox-path.txt")
    }

    public var url: URL {
        let text = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(filePath: (text?.isEmpty == false ? text! : Self.defaultPath), directoryHint: .isDirectory)
    }

    public func set(_ url: URL) throws {
        try url.path.write(to: file, atomically: true, encoding: .utf8)
    }
}
