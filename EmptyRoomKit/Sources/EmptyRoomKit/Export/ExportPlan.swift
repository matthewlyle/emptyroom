import Foundation

/// Where each exported photo goes, and which of those files already exist.
public struct ExportPlan: Sendable {
    public struct Item: Sendable {
        public var photo: URL
        public var destination: URL
        public var exists: Bool
    }

    public var items: [Item]

    public var conflicts: [Item] { items.filter(\.exists) }

    /// `<base>/<album>/<raw name stem>.jpg` for each photo. An empty album means `base` itself.
    /// Two photos with the same stem (`A.ARW`, `A.DNG`) get `-2`, `-3` so they never overwrite each other.
    public init(photos: [URL], base: URL, album: String) {
        let folder = album.isEmpty ? base : base.appending(path: album, directoryHint: .isDirectory)
        var used: [String: Int] = [:]
        items = photos.map { photo in
            let stem = photo.deletingPathExtension().lastPathComponent
            let n = used[stem.lowercased(), default: 0] + 1
            used[stem.lowercased()] = n
            let name = n == 1 ? stem : "\(stem)-\(n)"
            let url = folder.appending(path: name + ".jpg")
            return Item(photo: photo, destination: url, exists: FileManager.default.fileExists(atPath: url.path))
        }
    }

    /// The items to write under `policy`, with "keep both" destinations renamed to a free `name 2.jpg`.
    public func resolved(_ policy: ConflictPolicy) -> [Item] {
        items.compactMap { item in
            guard item.exists else { return item }
            switch policy {
            case .replace: return item
            case .skip: return nil
            case .keepBoth:
                var copy = item
                copy.destination = Self.freeName(for: item.destination)
                return copy
            }
        }
    }

    static func freeName(for url: URL) -> URL {
        let stem = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let candidate = url.deletingLastPathComponent().appending(path: "\(stem) \(n).\(url.pathExtension)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    /// Existing album folders under `base`, sorted.
    public static func albums(in base: URL) -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: base, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
