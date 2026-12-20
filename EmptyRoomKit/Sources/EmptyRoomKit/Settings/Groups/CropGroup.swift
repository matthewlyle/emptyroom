import CoreGraphics
import CoreImage
import ImageIO

/// How the photo is turned and flipped before cropping: `quarterTurns` clockwise after an
/// optional horizontal mirror. Stored as the EXIF orientation number under `Orientation`.
public struct CropOrientation: Equatable, Sendable {
    public static let key = "Orientation"
    public var quarterTurns: Int
    public var mirrored: Bool

    public init(quarterTurns: Int = 0, mirrored: Bool = false) {
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.mirrored = mirrored
    }

    public init(_ settings: DevelopSettings) {
        self.init(exif: Int(settings.number(Self.key) ?? 1))
    }

    public init(exif: Int) {
        switch exif {
        case 2: self.init(quarterTurns: 0, mirrored: true)
        case 3: self.init(quarterTurns: 2)
        case 4: self.init(quarterTurns: 2, mirrored: true)
        case 5: self.init(quarterTurns: 3, mirrored: true)
        case 6: self.init(quarterTurns: 1)
        case 7: self.init(quarterTurns: 1, mirrored: true)
        case 8: self.init(quarterTurns: 3)
        default: self.init()
        }
    }

    public var exif: Int {
        switch (quarterTurns, mirrored) {
        case (0, false): 1
        case (0, true): 2
        case (1, false): 6
        case (1, true): 7
        case (2, false): 3
        case (2, true): 4
        case (3, false): 8
        default: 5
        }
    }

    public var isIdentity: Bool { exif == 1 }
    public var swapsAxes: Bool { quarterTurns % 2 == 1 }
    public var cgOrientation: CGImagePropertyOrientation { CGImagePropertyOrientation(rawValue: UInt32(exif)) ?? .up }

    public func orientedSize(_ size: CGSize) -> CGSize {
        swapsAxes ? CGSize(width: size.height, height: size.width) : size
    }

    public var rotatedRight: CropOrientation { CropOrientation(quarterTurns: quarterTurns + 1, mirrored: mirrored) }
    public var rotatedLeft: CropOrientation { CropOrientation(quarterTurns: quarterTurns - 1, mirrored: mirrored) }
    public var flippedHorizontally: CropOrientation { CropOrientation(quarterTurns: -quarterTurns, mirrored: !mirrored) }

    /// Writes the orientation into `settings`, removing the key at the default.
    public func write(to settings: inout DevelopSettings) {
        settings.values[Self.key] = isIdentity ? nil : .number(Double(exif))
    }
}

/// The crop window in the oriented photo, in pixels with the origin at the top left. The image
/// is straightened by turning it `angle` degrees clockwise about the window's centre; in the
/// unrotated photo the window is therefore turned counterclockwise by `angle`.
public struct CropFrame: Equatable, Sendable {
    public static let maxAngle = 45.0
    public static let minSide = 16.0

    public var imageSize: CGSize
    public var center: CGPoint
    public var size: CGSize
    public var angle: Double

    public init(imageSize: CGSize, center: CGPoint, size: CGSize, angle: Double = 0) {
        self.imageSize = imageSize
        self.center = center
        self.size = size
        self.angle = angle
    }

    public static func full(_ imageSize: CGSize) -> CropFrame {
        CropFrame(imageSize: imageSize, center: CGPoint(x: imageSize.width / 2, y: imageSize.height / 2), size: imageSize)
    }

    // MARK: Settings

    /// `HasCrop` marks the keys as set (Lightroom's own flag); the corners and angle follow.
    public static let keys = ["HasCrop", "CropLeft", "CropTop", "CropRight", "CropBottom", "CropAngle"]

    /// Lightroom stores the window as the two diagonal corners of a rectangle in the photo, and
    /// straightening turns the photo about its centre: the window is the box those corners land on.
    /// Without an angle that is the rectangle itself.
    /// The frame stored in `settings` for an oriented photo of `imageSize`; the whole photo when unset.
    public init(_ settings: DevelopSettings, imageSize: CGSize) {
        // Lightroom's angle turns the photo counterclockwise; `angle` here turns it clockwise.
        let angle = -min(max(settings.number("CropAngle") ?? 0, -Self.maxAngle), Self.maxAngle)
        let w = imageSize.width, h = imageSize.height
        func f(_ key: String, _ d: Double) -> Double { settings.number(key) ?? d }
        if angle == 0 {
            func c(_ key: String, _ d: Double) -> Double { min(max(f(key, d), 0), 1) }
            let l = c("CropLeft", 0), t = c("CropTop", 0)
            let r = max(c("CropRight", 1), l), b = max(c("CropBottom", 1), t)
            self.init(
                imageSize: imageSize,
                center: CGPoint(x: (l + r) / 2 * w, y: (t + b) / 2 * h),
                size: CGSize(width: (r - l) * w, height: (b - t) * h))
            return
        }
        let (l, t, r, b) = (f("CropLeft", 0), f("CropTop", 0), f("CropRight", 1), f("CropBottom", 1))
        let middle = Self.turn(CGPoint(x: (l + r) / 2 * w - w / 2, y: (t + b) / 2 * h - h / 2), clockwise: angle)
        let diagonal = Self.turn(CGPoint(x: (r - l) * w, y: (b - t) * h), clockwise: angle)
        self.init(
            imageSize: imageSize, center: CGPoint(x: w / 2 + middle.x, y: h / 2 + middle.y),
            size: CGSize(width: max(diagonal.x, 0), height: max(diagonal.y, 0)), angle: angle)
    }

    public var isFull: Bool {
        angle == 0 && size == imageSize && center == CGPoint(x: imageSize.width / 2, y: imageSize.height / 2)
    }

    /// Stores the frame as Lightroom's `CropLeft/Top/Right/Bottom/Angle` (see `init(_:imageSize:)`), or
    /// removes the keys when it is the whole photo. `force` writes them even then: the whole photo
    /// is a crop when the photo opens cropped by the camera.
    public func write(to settings: inout DevelopSettings, force: Bool = false) {
        for key in Self.keys { settings.values[key] = nil }
        guard force || !isFull, imageSize.width > 0, imageSize.height > 0 else { return }
        let w = imageSize.width, h = imageSize.height
        let middle = Self.turn(CGPoint(x: center.x - w / 2, y: center.y - h / 2), clockwise: -angle)
        let diagonal = Self.turn(CGPoint(x: size.width, y: size.height), clockwise: -angle)
        settings.values["HasCrop"] = .bool(true)
        settings.values["CropLeft"] = .number((w / 2 + middle.x - diagonal.x / 2) / w)
        settings.values["CropTop"] = .number((h / 2 + middle.y - diagonal.y / 2) / h)
        settings.values["CropRight"] = .number((w / 2 + middle.x + diagonal.x / 2) / w)
        settings.values["CropBottom"] = .number((h / 2 + middle.y + diagonal.y / 2) / h)
        if angle != 0 { settings.values["CropAngle"] = .number(-angle) }
    }

    /// This frame in a larger photo whose top left lies `origin` pixels from the frame's own.
    public func placed(in imageSize: CGSize, at origin: CGPoint) -> CropFrame {
        CropFrame(
            imageSize: imageSize, center: CGPoint(x: center.x + origin.x, y: center.y + origin.y), size: size,
            angle: angle)
    }

    /// Pixel size of the cropped result.
    public var outputSize: CGSize { CGSize(width: size.width.rounded(), height: size.height.rounded()) }

    // MARK: Geometry

    static func turn(_ p: CGPoint, clockwise degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180, c = cos(a), s = sin(a)
        return CGPoint(x: p.x * c - p.y * s, y: p.x * s + p.y * c)
    }

    /// The window's corners in the unrotated photo, clockwise from the top left.
    public var corners: [CGPoint] {
        [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { sx, sy in
            let r = Self.turn(CGPoint(x: sx * size.width / 2, y: sy * size.height / 2), clockwise: -angle)
            return CGPoint(x: center.x + r.x, y: center.y + r.y)
        }
    }

    public var fits: Bool {
        let e = 1e-6
        return size.width >= Self.minSide - e && size.height >= Self.minSide - e
            && corners.allSatisfy { $0.x >= -e && $0.y >= -e && $0.x <= imageSize.width + e && $0.y <= imageSize.height + e }
    }

    /// The valid frame closest to `make(1)` on the way from `self` (`t` = 0): a drag stops at the photo's edge.
    private func limited(_ make: (Double) -> CropFrame) -> CropFrame {
        let target = make(1)
        if target.fits { return target }
        var lo = 0.0, hi = 1.0
        for _ in 0..<32 {
            let mid = (lo + hi) / 2
            if make(mid).fits { lo = mid } else { hi = mid }
        }
        return make(lo)
    }

    public func moved(by screenDelta: CGSize) -> CropFrame {
        limited { t in
            var f = self
            f.center = CGPoint(x: center.x + screenDelta.width * t, y: center.y + screenDelta.height * t)
            return f
        }
    }

    /// Drags a handle: `handle` is -1, 0 or 1 per axis (the side being dragged); `screenDelta` the
    /// pointer movement in photo pixels. `ratio` (width / height) locks the aspect.
    public func resized(handle: (x: Int, y: Int), by screenDelta: CGSize, ratio: Double? = nil) -> CropFrame {
        let local = Self.turn(CGPoint(x: screenDelta.width, y: screenDelta.height), clockwise: angle)
        var dw = Double(handle.x) * local.x, dh = Double(handle.y) * local.y
        if let ratio {
            if handle.x != 0, handle.y != 0 {
                if abs(dw) / size.width >= abs(dh) / size.height { dh = dw / ratio } else { dw = dh * ratio }
            } else if handle.x != 0 { dh = dw / ratio } else { dw = dh * ratio }
        }
        // An edge handle with a locked ratio grows the other axis about the centre.
        let shiftX = handle.x != 0 ? Double(handle.x) * dw / 2 : 0
        let shiftY = handle.y != 0 ? Double(handle.y) * dh / 2 : 0
        let shift = Self.turn(CGPoint(x: shiftX, y: shiftY), clockwise: -angle)
        return limited { t in
            var f = self
            f.size = CGSize(width: size.width + dw * t, height: size.height + dh * t)
            f.center = CGPoint(x: center.x + shift.x * t, y: center.y + shift.y * t)
            return f
        }
    }

    /// Straightens to `degrees`, shrinking about the centre if the window would leave the photo.
    public func straightened(to degrees: Double) -> CropFrame {
        var target = self
        target.angle = min(max(degrees, -Self.maxAngle), Self.maxAngle)
        if target.fits { return target }
        var lo = 0.0, hi = 1.0
        for _ in 0..<32 {
            let mid = (lo + hi) / 2
            var f = target
            f.size = CGSize(width: size.width * mid, height: size.height * mid)
            if f.fits { lo = mid } else { hi = mid }
        }
        target.size = CGSize(width: size.width * lo, height: size.height * lo)
        return target
    }

    /// The largest window of `ratio` (width / height) at the current angle, centred on the photo.
    public func fitted(ratio: Double) -> CropFrame {
        var lo = 0.0, hi = max(imageSize.width, imageSize.height) * 2
        var f = self
        f.center = CGPoint(x: imageSize.width / 2, y: imageSize.height / 2)
        func make(_ k: Double) -> CropFrame {
            var g = f
            g.size = ratio >= 1 ? CGSize(width: k * ratio, height: k) : CGSize(width: k, height: k / ratio)
            return g
        }
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if make(mid).fits { lo = mid } else { hi = mid }
        }
        return make(lo)
    }

    /// The angle that levels a horizon drawn from `a` to `b` (photo pixels, y down).
    public static func levelAngle(from a: CGPoint, to b: CGPoint) -> Double {
        var theta = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        if theta > 90 { theta -= 180 } else if theta <= -90 { theta += 180 }
        return min(max(-theta, -maxAngle), maxAngle)
    }

    // MARK: Orientation changes

    public var rotatedRight: CropFrame {
        CropFrame(
            imageSize: CGSize(width: imageSize.height, height: imageSize.width),
            center: CGPoint(x: imageSize.height - center.y, y: center.x),
            size: CGSize(width: size.height, height: size.width), angle: angle)
    }

    public var rotatedLeft: CropFrame {
        CropFrame(
            imageSize: CGSize(width: imageSize.height, height: imageSize.width),
            center: CGPoint(x: center.y, y: imageSize.width - center.x),
            size: CGSize(width: size.height, height: size.width), angle: angle)
    }

    public var flippedHorizontally: CropFrame {
        CropFrame(
            imageSize: imageSize, center: CGPoint(x: imageSize.width - center.x, y: center.y), size: size,
            angle: -angle)
    }
}

/// Crop, straighten, rotate and flip. Runs first, so every later stage (vignette, grain, local
/// contrast) works on the cropped photo. Not a panel of sliders: the editor's Crop tool owns it.
public struct CropGroup: AdjustmentGroup {
    public let id = "crop"
    public let title = "Crop"
    public let parameters: [AdjustmentParameter] = []
    public var showsInPanel: Bool { false }

    public init() {}

    /// The photo's size after orientation and crop.
    public static func outputSize(of size: CGSize, settings: DevelopSettings) -> CGSize {
        CropFrame(settings, imageSize: CropOrientation(settings).orientedSize(size)).outputSize
    }

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let orientation = CropOrientation(settings)
        var out = image
        if !orientation.isIdentity { out = out.oriented(orientation.cgOrientation) }
        out = out.transformed(by: CGAffineTransform(translationX: -out.extent.minX, y: -out.extent.minY))
        let size = out.extent.size
        let frame = CropFrame(settings, imageSize: size)
        if frame.isFull { return out }
        // Core Image's y axis points up.
        let c = CGPoint(x: frame.center.x, y: size.height - frame.center.y)
        if frame.angle != 0 {
            out = out.transformed(by: CGAffineTransform(translationX: -c.x, y: -c.y)
                .concatenating(CGAffineTransform(rotationAngle: -frame.angle * .pi / 180))
                .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
        }
        let rect = CGRect(
            x: c.x - frame.size.width / 2, y: c.y - frame.size.height / 2,
            width: frame.size.width, height: frame.size.height).integral
        return out.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }
}
