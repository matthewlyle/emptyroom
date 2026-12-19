import Foundation
import ImageIO

public struct Photo: Identifiable, Hashable, Sendable {
    public let url: URL
    public let captureDate: Date
    public var id: URL { url }
}

/// The Sony raws in one folder.
public enum PhotoFolder {
    /// Every `.ARW` directly in `folder`, oldest capture first (ties by file name).
    public static func scan(_ folder: URL) -> [Photo] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
        )) ?? []
        let raws = urls.filter { $0.pathExtension.lowercased() == "arw" }
        let dates = concurrentMap(raws) { captureDate(of: $0) }
        return zip(raws, dates).map { Photo(url: $0, captureDate: $1) }
            .sorted { ($0.captureDate, $0.url.lastPathComponent) < ($1.captureDate, $1.url.lastPathComponent) }
    }

    /// `transform` over `items` on all cores, results in input order.
    static func concurrentMap<T: Sendable, U: Sendable>(_ items: [T], _ transform: @Sendable (T) -> U) -> [U] {
        let results = UnsafeMutableBufferPointer<U?>.allocate(capacity: items.count)
        results.initialize(repeating: nil)
        defer { results.deallocate() }
        nonisolated(unsafe) let out = results
        DispatchQueue.concurrentPerform(iterations: items.count) { out[$0] = transform(items[$0]) }
        return results.map { $0! }
    }

    /// Thumbnails for every url, loaded in parallel; nil where one can't be read.
    public static func thumbnails(of urls: [URL], maxPixelSize: Int = 240) -> [CGImage?] {
        concurrentMap(urls) { thumbnail(of: $0, maxPixelSize: maxPixelSize) }
    }

    private static let exifDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    static func captureDate(of url: URL) -> Date {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            if let date = exifDate.date(from: text) { return date }
        }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    /// A thumbnail from the JPEG embedded in the raw, never a raw decode.
    public static func thumbnail(of url: URL, maxPixelSize: Int = 240) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary)
    }

    /// Yields whenever entries are added to or removed from `folder`.
    public static func changes(in folder: URL) -> AsyncStream<Void> {
        AsyncStream { continuation in
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else { continuation.finish(); return }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .global())
            source.setEventHandler { continuation.yield() }
            source.setCancelHandler { close(fd) }
            continuation.onTermination = { _ in source.cancel() }
            source.resume()
        }
    }
}

/// Remembers the last opened folder as a security-scoped bookmark.
public struct FolderBookmark: Sendable {
    let file: URL

    public init(directory: URL) {
        file = directory.appending(path: "last-folder.bookmark")
    }

    public func save(_ folder: URL) throws {
        let data = try folder.bookmarkData(options: .withSecurityScope)
        try data.write(to: file)
    }

    /// The saved folder with access started, or nil when none is saved or it's gone.
    public func resolve() -> URL? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        if stale { try? save(url) }
        return url
    }
}
