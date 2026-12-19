import Foundation

/// A mounted card or camera: a volume with a `DCIM` folder.
public struct Card: Identifiable, Hashable, Sendable {
    public let root: URL
    public let name: String
    public var id: URL { root }
    public var dcim: URL { root.appending(path: "DCIM", directoryHint: .isDirectory) }

    public init(root: URL, name: String? = nil) {
        self.root = root
        self.name = name ?? root.lastPathComponent
    }

    /// Every mounted volume that has a `DCIM` folder.
    public static func mounted() -> [Card] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            let card = Card(root: url, name: (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? nil)
            return card.hasDCIM ? card : nil
        }
    }

    public var hasDCIM: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: dcim.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// The raws under `DCIM` (any depth, e.g. `DCIM/100MSDCF`), oldest capture first. Read-only.
    public func photos() -> [CardPhoto] {
        guard let walker = FileManager.default.enumerator(
            at: dcim, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return [] }
        let raws = walker.compactMap { $0 as? URL }.filter { $0.pathExtension.lowercased() == "arw" }
        let dates = PhotoFolder.concurrentMap(raws) { PhotoFolder.captureDate(of: $0) }
        return zip(raws, dates).map { url, date in
            CardPhoto(url: url, captureDate: date,
                      size: Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
        }.sorted { ($0.captureDate, $0.url.lastPathComponent) < ($1.captureDate, $1.url.lastPathComponent) }
    }
}

public struct CardPhoto: Identifiable, Hashable, Sendable {
    public let url: URL
    public let captureDate: Date
    public let size: Int64
    public var id: URL { url }

    /// What makes a photo "the same one" across imports: file name, size and capture time.
    public var key: String {
        "\(url.lastPathComponent)|\(size)|\(Int(captureDate.timeIntervalSince1970))"
    }
}
