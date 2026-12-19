import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// Renders a raw to a Display P3 bitmap. The view only displays what this returns.
public final class PhotoRenderer: @unchecked Sendable {
    public static let shared = PhotoRenderer()
    public static let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!

    /// Render scales the editor asks for, as fractions of full resolution. 1 is only used at 1:1.
    public static let scaleSteps: [Double] = [0.125, 0.25, 0.5, 1]

    private let context: CIContext

    public init() {
        context = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
            .cacheIntermediates: false,
        ])
    }

    /// The smallest step that still has at least one rendered pixel per displayed pixel.
    public static func scale(forZoom zoom: Double) -> Double {
        scaleSteps.first { $0 >= zoom } ?? 1
    }

    /// Full-resolution size with orientation applied. Cheap: nothing is rendered.
    public func fullSize(at url: URL) -> CGSize? {
        guard let image = CIRAWFilter(imageURL: url)?.outputImage else { return nil }
        return image.extent.size
    }

    /// The JPEG embedded in the raw, oriented, as a Display P3 bitmap. Fast; used until the render lands.
    public func embeddedPreview(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Renders the raw at `scale` (1 = full resolution) with `settings`.
    public func render(at url: URL, settings: DevelopSettings, scale: Double) -> CGImage? {
        guard let filter = CIRAWFilter(imageURL: url) else { return nil }
        filter.scaleFactor = Float(scale)
        if let ev = settings.number("Exposure2012") { filter.exposure = Float(ev) }
        guard let image = filter.outputImage else { return nil }
        return context.createCGImage(
            image, from: image.extent, format: .RGBA8, colorSpace: Self.displayColorSpace)
    }
}
