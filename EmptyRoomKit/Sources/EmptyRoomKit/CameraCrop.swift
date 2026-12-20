import CoreGraphics
import Foundation
import ImageIO

/// The in-camera aspect crop (a 4:3 setting on a 3:2 sensor, say): the raw holds the whole sensor
/// but the camera records the smaller frame in the file's EXIF size, and Lightroom opens the photo
/// cropped to it. The crop is centred. The `SensorFrame` setting turns it off, which is how Crop
/// shows the whole sensor.
public struct CameraCrop: Equatable, Sendable {
    public static let key = "SensorFrame"

    /// The sensor and the camera frame in the raw's own axes, in pixels.
    let sensor: CGSize
    let frame: CGSize

    /// The crop recorded in the file, or nil when the camera used the whole sensor.
    public init?(at url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double,
              let h = props[kCGImagePropertyPixelHeight] as? Double,
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let ew = exif[kCGImagePropertyExifPixelXDimension] as? Double,
              let eh = exif[kCGImagePropertyExifPixelYDimension] as? Double,
              ew > 0, eh > 0, ew <= w, eh <= h, ew / w < 0.999 || eh / h < 0.999
        else { return nil }
        sensor = CGSize(width: w, height: h)
        frame = CGSize(width: ew, height: eh)
    }

    /// `settings` asks for the whole sensor.
    public static func showsSensor(_ settings: DevelopSettings) -> Bool { settings.number(key) == 1 }

    /// The centred camera frame inside `extent`, an image of the sensor (possibly turned a quarter).
    public func rect(in extent: CGRect) -> CGRect {
        let turned = (extent.width >= extent.height) != (sensor.width >= sensor.height)
        let fx = (turned ? frame.height / sensor.height : frame.width / sensor.width)
        let fy = (turned ? frame.width / sensor.width : frame.height / sensor.height)
        let w = (extent.width * fx).rounded(), h = (extent.height * fy).rounded()
        return CGRect(
            x: extent.minX + ((extent.width - w) / 2).rounded(), y: extent.minY + ((extent.height - h) / 2).rounded(),
            width: w, height: h)
    }

    /// The size the photo opens at for a sensor image of `size`.
    public func size(of size: CGSize, settings: DevelopSettings) -> CGSize {
        Self.showsSensor(settings) ? size : rect(in: CGRect(origin: .zero, size: size)).size
    }
}
