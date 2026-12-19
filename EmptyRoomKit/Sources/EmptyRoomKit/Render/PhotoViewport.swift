import CoreGraphics

/// Zoom and pan of a photo in a view, in pixels with the origin at the bottom left.
/// `zoom` is view pixels per full-resolution photo pixel; 1 is 1:1.
public struct PhotoViewport: Equatable, Sendable {
    public var imageSize: CGSize
    public var viewSize: CGSize
    public private(set) var zoom: Double
    /// The photo point shown at the centre of the view.
    public private(set) var center: CGPoint

    public static let maxZoom = 8.0

    public init(imageSize: CGSize, viewSize: CGSize) {
        self.imageSize = imageSize
        self.viewSize = viewSize
        zoom = 1
        center = CGPoint(x: imageSize.width / 2, y: imageSize.height / 2)
        fit()
    }

    public var fitZoom: Double {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        return min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
    }

    public var isFit: Bool { abs(zoom - fitZoom) < 1e-6 }

    public mutating func fit() {
        zoom = fitZoom
        center = CGPoint(x: imageSize.width / 2, y: imageSize.height / 2)
    }

    public mutating func resize(to size: CGSize) {
        let wasFit = isFit
        viewSize = size
        if wasFit { fit() } else { zoom = clampedZoom(zoom); clamp() }
    }

    /// Photo point under a view point.
    public func photoPoint(at p: CGPoint) -> CGPoint {
        CGPoint(x: center.x + (p.x - viewSize.width / 2) / zoom, y: center.y + (p.y - viewSize.height / 2) / zoom)
    }

    /// Fit ↔ 1:1 at a view point (the point stays under the pointer when going to 1:1).
    public mutating func toggleFitAndActualSize(at p: CGPoint) {
        if isFit && fitZoom < 1 {
            setZoom(1, keeping: p)
        } else {
            fit()
        }
    }

    /// Multiplies the zoom, keeping the photo point under `p` fixed.
    public mutating func zoom(by factor: Double, at p: CGPoint) {
        setZoom(zoom * factor, keeping: p)
    }

    /// Pans by a view-pixel delta (content follows the pointer).
    public mutating func pan(by delta: CGSize) {
        center.x -= delta.width / zoom
        center.y -= delta.height / zoom
        clamp()
    }

    private func clampedZoom(_ z: Double) -> Double { min(max(z, fitZoom), max(Self.maxZoom, fitZoom)) }

    private mutating func setZoom(_ z: Double, keeping p: CGPoint) {
        let anchor = photoPoint(at: p)
        zoom = clampedZoom(z)
        center = CGPoint(x: anchor.x - (p.x - viewSize.width / 2) / zoom, y: anchor.y - (p.y - viewSize.height / 2) / zoom)
        clamp()
    }

    private mutating func clamp() {
        func axis(_ c: Double, image: Double, view: Double) -> Double {
            let half = view / 2 / zoom
            return half * 2 >= image ? image / 2 : min(max(c, half), image - half)
        }
        center = CGPoint(
            x: axis(center.x, image: imageSize.width, view: viewSize.width),
            y: axis(center.y, image: imageSize.height, view: viewSize.height))
    }
}
