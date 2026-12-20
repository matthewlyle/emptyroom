import CoreImage
import Foundation
import ImageIO

/// A correction for the raw engine's default look of one camera, so an unedited photo matches the
/// Lightroom "Adobe Standard" render: a 3×3 mix in linear light, then one tone curve on the
/// encoded values. Fitted to Lightroom's export of the kit's `default` case
/// (`Tools/lightroom-compare.sh`).
final class CameraProfile: @unchecked Sendable {
    /// Rows of the mix applied to linear Display P3.
    let matrix: [[Float]]
    /// Output of the tone curve at 17 evenly spaced encoded inputs from 0 to 1.
    let curve: [Float]

    init(matrix: [[Float]], curve: [Float]) {
        self.matrix = matrix
        self.curve = curve
    }

    static let rx100III = CameraProfile(
        matrix: [[0.8612, 0.1102, -0.0019], [0.0355, 0.8358, 0.0889], [0.0491, 0.0697, 0.8305]],
        curve: [0.0, 0.0636, 0.1144, 0.1761, 0.2382, 0.2962, 0.3522, 0.4039, 0.4623, 0.5189,
                0.5829, 0.6378, 0.6919, 0.7784, 0.8595, 0.9263, 1.0])

    /// The profile for the EXIF camera model of a raw, or nil when the engine's default is already right.
    static func forModel(_ model: String?) -> CameraProfile? {
        switch model {
        case "DSC-RX100M3": rx100III
        default: nil
        }
    }

    static func model(of url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        else { return nil }
        return (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespaces)
    }

    private static let cubeSize = 33

    /// The profile baked into a color cube over encoded Display P3.
    private lazy var cube: Data = {
        let n = Self.cubeSize
        var data = [Float](repeating: 1, count: n * n * n * 4)
        func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
        func encoded(_ l: Float) -> Float {
            let v = max(l, 0)
            return v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
        }
        func tone(_ v: Float) -> Float {
            let x = min(max(v, 0), 1) * Float(curve.count - 1)
            let i = min(Int(x), curve.count - 2)
            return curve[i] + (curve[i + 1] - curve[i]) * (x - Float(i))
        }
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let rgb = [r, g, b].map { linear(Float($0) / Float(n - 1)) }
            let o = ((b * n + g) * n + r) * 4
            for c in 0..<3 {
                let mixed = matrix[c][0] * rgb[0] + matrix[c][1] * rgb[1] + matrix[c][2] * rgb[2]
                data[o + c] = tone(encoded(mixed))
            }
        } } }
        return data.withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    func apply(to image: CIImage) -> CIImage {
        image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": Self.cubeSize,
            "inputCubeData": cube,
            "inputColorSpace": PhotoRenderer.displayColorSpace,
        ])
    }
}
