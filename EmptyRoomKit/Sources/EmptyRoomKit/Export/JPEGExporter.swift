import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportError: Error, Equatable {
    case renderFailed(URL)
    case writeFailed(URL)
}

/// Renders a raw at full resolution with the preview's pipeline and writes a JPEG in the chosen color space (sRGB or Display P3, mapped by chroma, not clipped) that
/// carries the raw's capture date, camera, lens and GPS.
public enum JPEGExporter {
    public static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Pixel size of an export of `full` for `edge`; never enlarges.
    public static func targetSize(full: CGSize, edge: LongEdge) -> CGSize {
        guard case .pixels(let longest) = edge, longest > 0 else { return full }
        let current = max(full.width, full.height)
        guard CGFloat(longest) < current else { return full }
        let k = CGFloat(longest) / current
        return CGSize(width: max(1, (full.width * k).rounded()), height: max(1, (full.height * k).rounded()))
    }

    /// Exports `photo` to `destination`, creating its folder. Writes a temporary file first, so a
    /// failed or cancelled export never leaves half a JPEG (or damages the file it replaces).
    public static func export(
        photo: URL, settings: DevelopSettings, options: ExportOptions, to destination: URL,
        renderer: PhotoRenderer = PhotoRenderer()
    ) throws {
        guard let rendered = renderer.render(at: photo, settings: settings, scale: 1, output: options.colorSpace) else {
            throw ExportError.renderFailed(photo)
        }
        let size = targetSize(full: CGSize(width: rendered.width, height: rendered.height), edge: options.longEdge)
        let image = try convert(rendered, to: size, space: options.colorSpace.colorSpace)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).jpg.partial")
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let sink = CGImageDestinationCreateWithURL(temp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ExportError.writeFailed(destination)
        }
        var properties: [CFString: Any] = metadata(of: photo)
        properties[kCGImageDestinationLossyCompressionQuality] = Double(min(max(options.quality, 1), 100)) / 100
        CGImageDestinationAddImage(sink, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(sink) else { throw ExportError.writeFailed(destination) }
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: destination)
        }
    }

    /// Draws `image` into an sRGB bitmap of `size` (a colour-managed conversion, resampled when smaller).
    static func convert(_ image: CGImage, to size: CGSize, space: CGColorSpace = colorSpace) throws -> CGImage {
        let width = Int(size.width), height = Int(size.height)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return result
    }

    /// The raw's EXIF, TIFF (camera) and GPS dictionaries. The rendered pixels are already
    /// upright, so orientation and the raw's own pixel dimensions are dropped.
    static func metadata(of photo: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [:] }
        var result: [CFString: Any] = [:]
        if var exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            for key in [kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension,
                        kCGImagePropertyExifColorSpace, kCGImagePropertyExifMakerNote] { exif[key] = nil }
            result[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = nil
            result[kCGImagePropertyTIFFDictionary] = tiff
        }
        if let gps = all[kCGImagePropertyGPSDictionary] { result[kCGImagePropertyGPSDictionary] = gps }
        return result
    }
}
