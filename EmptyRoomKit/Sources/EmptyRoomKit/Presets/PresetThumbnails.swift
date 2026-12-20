import CoreGraphics
import Foundation

/// Small renders of one photo with each preset, for the Presets strip.
///
/// Renders on its own `PhotoRenderer`, so a slider drag never waits for the shared renderer's
/// lock. Cached per preset for one photo and one set of base settings: when either changes, the
/// cache starts over, so a stale thumbnail is never returned.
public final class PresetThumbnails: @unchecked Sendable {
    /// Longest side of a stored thumbnail, in pixels.
    public static let maxPixelSize = 240

    private let renderer: PhotoRenderer
    private let lock = NSLock()
    private var photo: URL?
    private var base = DevelopSettings.default
    private var images: [String: CGImage] = [:]
    private var renders = 0

    public init(renderer: PhotoRenderer = PhotoRenderer()) {
        self.renderer = renderer
    }

    /// How many thumbnails have been rendered, cache hits excluded.
    public var renderCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return renders
    }

    /// The cached thumbnail, without rendering.
    public func cached(_ preset: PresetEntry, photo: URL, base: DevelopSettings) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return current(photo, base) ? images[preset.id] : nil
    }

    /// `photo` with `preset` applied at 100% on top of `base`: from the cache, or rendered now.
    /// Blocking; call from a background task.
    public func thumbnail(_ preset: PresetEntry, photo: URL, base: DevelopSettings) -> CGImage? {
        if let hit = cached(preset, photo: photo, base: base) { return hit }
        let settings = PresetBlend.apply(preset.settings, to: base, amount: 1)
        guard let full = renderer.render(at: photo, settings: settings, scale: 0.125),
              let small = Self.downscaled(full)
        else { return nil }
        lock.lock()
        defer { lock.unlock() }
        renders += 1
        if !current(photo, base) {
            self.photo = photo
            self.base = base
            images = [:]
        }
        images[preset.id] = small
        return small
    }

    /// Whether the cache holds renders of exactly this photo and base. Caller holds `lock`.
    private func current(_ photo: URL, _ base: DevelopSettings) -> Bool {
        self.photo == photo && self.base == base
    }

    private static func downscaled(_ image: CGImage) -> CGImage? {
        let longest = Double(max(image.width, image.height))
        let k = min(1, Double(maxPixelSize) / longest)
        let (w, h) = (max(1, Int(Double(image.width) * k)), max(1, Int(Double(image.height) * k)))
        guard let space = image.colorSpace,
              let context = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }
}
