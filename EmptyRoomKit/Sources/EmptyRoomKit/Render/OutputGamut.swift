import CoreGraphics
import CoreImage
import Foundation

/// The gamut a render is mapped into: the display's, or an export's color space.
public enum OutputGamut: String, Codable, CaseIterable, Sendable {
    case sRGB, displayP3

    public var title: String { self == .sRGB ? "sRGB" : "Display P3" }

    public var colorSpace: CGColorSpace {
        CGColorSpace(name: self == .sRGB ? CGColorSpace.sRGB : CGColorSpace.displayP3)!
    }

    /// Rows of the matrix from linear Display P3 (the working space) to this gamut's linear RGB.
    var fromWorking: [[Double]] {
        switch self {
        case .displayP3: [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        case .sRGB: [[1.2249401760, -0.2249401761, 0], [-0.0420569546, 1.0420569546, 0], [-0.0196375546, -0.0786360455, 1.0982736002]]
        }
    }

    /// Its inverse.
    var toWorking: [[Double]] {
        switch self {
        case .displayP3: [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        case .sRGB: [[0.8224619689, 0.1775380312, 0], [0.0331941988, 0.9668058013, 0], [0.0170826307, 0.0723974406, 0.9105199286]]
        }
    }

    /// Maps the working-space `image` into this gamut at constant OkLab lightness and hue
    /// (CSS Color 4), so no channel clips on the way to the output profile.
    func mapped(_ image: CIImage) -> CIImage {
        guard self != .displayP3 else { return image }
        func row(_ r: [Double]) -> CIVector { CIVector(x: r[0], y: r[1], z: r[2]) }
        let to = fromWorking, from = toWorking
        return MetalKernels.gamutMap.apply(
            extent: image.extent,
            arguments: [image, row(to[0]), row(to[1]), row(to[2]), row(from[0]), row(from[1]), row(from[2])]) ?? image
    }
}
