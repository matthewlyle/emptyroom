import AppKit
import EmptyRoomKit
import Observation
import SwiftUI

/// The open folder and the selection in it. `selectedPhoto` is what the editor shows.
@MainActor @Observable
final class BrowserModel {
    private(set) var folder: URL?
    private(set) var photos: [Photo] = []
    var selection: Set<URL> = []
    /// The photo last clicked or moved to; nil when nothing is open.
    private(set) var selectedPhoto: URL?

    @ObservationIgnored private let bookmark: FolderBookmark
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var scanning: Task<Void, Never>?
    @ObservationIgnored private var prefetching: Task<Void, Never>?
    @ObservationIgnored private var anchor: URL?
    @ObservationIgnored private let thumbnails = NSCache<NSURL, CGImage>()

    init(dataDirectory: DataDirectory = DataDirectory()) {
        bookmark = FolderBookmark(directory: dataDirectory.settings)
    }

    func restoreLastFolder() {
        guard folder == nil, let url = bookmark.resolve() else { return }
        open(url)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Open"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? bookmark.save(url)
        open(url)
    }

    func open(_ url: URL) {
        watcher?.cancel()
        scanning?.cancel()
        folder = url
        photos = []
        thumbnails.removeAllObjects()
        select(nil)
        scanning = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { PhotoFolder.scan(url) }.value
            guard let self, !Task.isCancelled else { return }
            photos = found
            select(found.first?.url)
            prefetch(found)
        }
        watcher = Task { [weak self] in
            for await _ in PhotoFolder.changes(in: url) {
                try? await Task.sleep(for: .milliseconds(200))
                await self?.rescan()
            }
        }
    }

    private func rescan() async {
        guard let folder else { return }
        let found = await Task.detached(priority: .userInitiated) { PhotoFolder.scan(folder) }.value
        guard folder == self.folder, !Task.isCancelled else { return }
        photos = found
        prefetch(found)
        let present = Set(photos.map(\.url))
        selection.formIntersection(present)
        if let current = selectedPhoto, !present.contains(current) {
            select(selection.first ?? photos.first?.url)
        } else if selectedPhoto == nil {
            select(photos.first?.url)
        }
    }

    /// The selected photos in filmstrip order.
    var selectedPhotos: [Photo] { photos.filter { selection.contains($0.url) } }

    func select(_ url: URL?) {
        selectedPhoto = url
        anchor = url
        selection = url.map { [$0] } ?? []
    }

    func toggle(_ url: URL) {
        if selection.contains(url) {
            selection.remove(url)
            if selectedPhoto == url { selectedPhoto = selection.first }
        } else {
            selection.insert(url)
            selectedPhoto = url
        }
        anchor = url
    }

    func extend(to url: URL) {
        guard let from = anchor.flatMap({ a in photos.firstIndex { $0.url == a } }),
              let to = photos.firstIndex(where: { $0.url == url }) else { return select(url) }
        selection = Set(photos[min(from, to)...max(from, to)].map(\.url))
        selectedPhoto = url
    }

    func move(_ offset: Int, extending: Bool = false) {
        guard !photos.isEmpty else { return }
        let current = selectedPhoto.flatMap { u in photos.firstIndex { $0.url == u } } ?? (offset > 0 ? -1 : photos.count)
        let target = photos[min(max(current + offset, 0), photos.count - 1)].url
        extending ? extend(to: target) : select(target)
    }

    /// Fills the cache in parallel, in filmstrip order, so scrolling never waits on a decode.
    private func prefetch(_ photos: [Photo]) {
        prefetching?.cancel()
        let urls = photos.map(\.url).filter { thumbnails.object(forKey: $0 as NSURL) == nil }
        prefetching = Task { [weak self] in
            for batch in stride(from: 0, to: urls.count, by: 32).map({ Array(urls[$0..<min($0 + 32, urls.count)]) }) {
                let images = await Task.detached(priority: .utility) { PhotoFolder.thumbnails(of: batch) }.value
                guard let self, !Task.isCancelled else { return }
                for (url, image) in zip(batch, images) {
                    if let image { thumbnails.setObject(image, forKey: url as NSURL) }
                }
            }
        }
    }

    func thumbnail(for url: URL) async -> CGImage? {
        if let hit = thumbnails.object(forKey: url as NSURL) { return hit }
        let image = await Task.detached(priority: .userInitiated) { PhotoFolder.thumbnail(of: url) }.value
        if let image { thumbnails.setObject(image, forKey: url as NSURL) }
        return image
    }
}
