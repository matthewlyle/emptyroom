import CoreImage
import Foundation

/// Lightroom's tone curve: the parametric sliders plus point curves for RGB and each channel.
/// The curves are baked into one 1D texture that `erToneCurve` reads, so a drag only rebuilds a
/// 1024-texel strip.
public struct ToneCurveGroup: AdjustmentGroup {
    public static let rgb = "ToneCurvePV2012"
    public static let red = "ToneCurvePV2012Red"
    public static let green = "ToneCurvePV2012Green"
    public static let blue = "ToneCurvePV2012Blue"
    public static let pointKeys = [rgb, red, green, blue]

    public let id = "toneCurve"
    public let title = "Tone Curve"
    public var curveKeys: [String] { Self.pointKeys }
    public let parameters = [
        AdjustmentParameter("ParametricHighlights", "Highlights", range: -100...100),
        AdjustmentParameter("ParametricLights", "Lights", range: -100...100),
        AdjustmentParameter("ParametricDarks", "Darks", range: -100...100),
        AdjustmentParameter("ParametricShadows", "Shadows", range: -100...100),
        AdjustmentParameter("ParametricShadowSplit", "Shadow Split", range: 10...50, defaultValue: 25),
        AdjustmentParameter("ParametricMidtoneSplit", "Midtone Split", range: 25...75, defaultValue: 50),
        AdjustmentParameter("ParametricHighlightSplit", "Highlight Split", range: 50...90, defaultValue: 75),
    ]

    public init() {}

    public func apply(to image: CIImage, settings: DevelopSettings, context: RenderContext) -> CIImage {
        let parametric = ParametricCurve(
            shadows: value("ParametricShadows", in: settings), darks: value("ParametricDarks", in: settings),
            lights: value("ParametricLights", in: settings), highlights: value("ParametricHighlights", in: settings),
            shadowSplit: value("ParametricShadowSplit", in: settings),
            midtoneSplit: value("ParametricMidtoneSplit", in: settings),
            highlightSplit: value("ParametricHighlightSplit", in: settings))
        let curves = Self.pointKeys.map { PointCurve(settings.values[$0]) }
        guard let table = CurveTable.build(parametric: parametric, curves: curves) else { return image }
        let lut = CIImage(
            bitmapData: table.withUnsafeBytes { Data($0) }, bytesPerRow: CurveTable.size * 16,
            size: CGSize(width: CurveTable.size, height: 1), format: .RGBAf, colorSpace: nil)
        return MetalKernels.toneCurve.apply(
            extent: image.extent,
            roiCallback: { index, rect in index == 0 ? rect : lut.extent },
            arguments: [image, lut, Float(CurveTable.size)]) ?? image
    }
}

/// A curve's control points in Lightroom's units: x and y in 0…255, sorted by x, first and last at
/// x = 0 and x = 255. Stored in settings as an array of `[x, y]` pairs; absent means the identity.
public struct PointCurve: Equatable, Sendable {
    public static let identity = [CGPoint(x: 0, y: 0), CGPoint(x: 255, y: 255)]
    /// Closest two points may sit, so the curve stays a function of x.
    static let minGap: CGFloat = 2

    public var points: [CGPoint]

    public init(points: [CGPoint] = PointCurve.identity) { self.points = points }

    public init(_ value: JSONValue?) {
        guard case .array(let pairs)? = value else { self.init(); return }
        var pts: [CGPoint] = []
        for pair in pairs {
            guard case .array(let xy) = pair, xy.count == 2, case .number(let x) = xy[0], case .number(let y) = xy[1]
            else { self.init(); return }
            pts.append(CGPoint(x: min(max(x, 0), 255), y: min(max(y, 0), 255)))
        }
        pts.sort { $0.x < $1.x }
        guard pts.count >= 2, pts.first!.x == 0, pts.last!.x == 255 else { self.init(); return }
        self.init(points: pts)
    }

    /// The settings value, or nil when the curve is the identity.
    public var jsonValue: JSONValue? {
        points == Self.identity ? nil : .array(points.map { .array([.number(Double($0.x)), .number(Double($0.y))]) })
    }

    public var isIdentity: Bool { points == Self.identity }

    /// Adds a point at `p` and returns its index; nil when it would sit too close to a neighbor.
    @discardableResult
    public mutating func insert(_ p: CGPoint) -> Int? {
        let p = Self.clamp(p)
        guard let next = points.firstIndex(where: { $0.x >= p.x }), next > 0,
              p.x - points[next - 1].x >= Self.minGap, points[next].x - p.x >= Self.minGap
        else { return nil }
        points.insert(p, at: next)
        return next
    }

    /// Moves point `index` to `p`, keeping it between its neighbors; the end points move only in y.
    /// Returns its new position.
    @discardableResult
    public mutating func move(_ index: Int, to p: CGPoint) -> CGPoint {
        var p = Self.clamp(p)
        if index == 0 || index == points.count - 1 {
            p.x = points[index].x
        } else {
            p.x = min(max(p.x, points[index - 1].x + Self.minGap), points[index + 1].x - Self.minGap)
        }
        points[index] = p
        return p
    }

    /// Removes an interior point; the end points stay.
    public mutating func remove(_ index: Int) {
        guard index > 0, index < points.count - 1 else { return }
        points.remove(at: index)
    }

    /// Index of the point within `radius` (in curve units) of `p`, nearest first.
    public func hit(_ p: CGPoint, radius: CGFloat) -> Int? {
        points.indices
            .map { ($0, hypot(points[$0].x - p.x, points[$0].y - p.y)) }
            .filter { $0.1 <= radius }.min { $0.1 < $1.1 }?.0
    }

    static func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), 255), y: min(max(p.y, 0), 255))
    }

    /// The curve at `x` in 0…1, as 0…1: a monotone cubic through the points, so it never overshoots
    /// between them.
    public func evaluator() -> (Double) -> Double {
        let xs = points.map { Double($0.x) / 255 }, ys = points.map { Double($0.y) / 255 }
        let n = xs.count
        var d = [Double](repeating: 0, count: n)  // slopes
        var secant = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) { secant[i] = (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) }
        d[0] = secant[0]
        d[n - 1] = secant[n - 2]
        for i in 1..<max(n - 1, 1) {
            d[i] = secant[i - 1] * secant[i] <= 0 ? 0 : (secant[i - 1] + secant[i]) / 2
        }
        for i in 0..<(n - 1) {
            if secant[i] == 0 { d[i] = 0; d[i + 1] = 0; continue }
            let a = d[i] / secant[i], b = d[i + 1] / secant[i]
            let s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); d[i] = t * a * secant[i]; d[i + 1] = t * b * secant[i] }
        }
        return { x in
            if x <= xs[0] { return ys[0] }
            if x >= xs[n - 1] { return ys[n - 1] }
            var i = 0
            while xs[i + 1] < x { i += 1 }
            let h = xs[i + 1] - xs[i], t = (x - xs[i]) / h
            let t2 = t * t, t3 = t2 * t
            return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * d[i]
                + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * d[i + 1]
        }
    }
}

/// The four parametric sliders (−100…100) and the three region splits (percent of the range).
public struct ParametricCurve: Equatable, Sendable {
    public var shadows = 0.0, darks = 0.0, lights = 0.0, highlights = 0.0
    public var shadowSplit = 25.0, midtoneSplit = 50.0, highlightSplit = 75.0

    public init(
        shadows: Double = 0, darks: Double = 0, lights: Double = 0, highlights: Double = 0,
        shadowSplit: Double = 25, midtoneSplit: Double = 50, highlightSplit: Double = 75
    ) {
        (self.shadows, self.darks, self.lights, self.highlights) = (shadows, darks, lights, highlights)
        (self.shadowSplit, self.midtoneSplit, self.highlightSplit) = (shadowSplit, midtoneSplit, highlightSplit)
    }

    public var isIdentity: Bool { shadows == 0 && darks == 0 && lights == 0 && highlights == 0 }

    /// Shift, as a fraction of the range, a slider at 100 makes at black, the middle of each region
    /// (shadows, darks, lights, highlights) and white, before the slider's own curve. Black follows
    /// the shadows slider and white the highlights slider. Fitted to Lightroom's curve measured on
    /// the a7 II fixture at ±25, ±50 and ±100.
    static let amplitudes = [0.047, 0.252, 0.318, 0.347, 0.375, 0.120]
    /// A slider's response is a bit steeper than linear towards its end: `a · (1 + k · a²)`, with
    /// `a` in −1…1, `k` for raising and for lowering.
    static let raiseSteepness = 0.53, lowerSteepness = 0.32

    /// The change in y (0…1) at `x` in 0…1. Each region is a smooth bump peaking at its center and
    /// fading to nothing at its neighbors' centers; black and white move a little with the
    /// shadows and highlights sliders.
    func delta(at x: Double) -> Double {
        let s1 = shadowSplit / 100
        let s2 = max(midtoneSplit / 100, s1 + 0.05)
        let s3 = max(highlightSplit / 100, s2 + 0.05)
        let centers = [0, s1 / 2, (s1 + s2) / 2, (s2 + s3) / 2, (s3 + 1) / 2, 1]
        let amounts = [shadows, shadows, darks, lights, highlights, highlights]
        var total = 0.0
        for k in 0...5 {
            let (lo, mid, hi) = (centers[max(k - 1, 0)], centers[k], centers[min(k + 1, 5)])
            guard x >= lo, x <= hi else { continue }
            let t = x <= mid ? (mid > lo ? (x - lo) / (mid - lo) : 1) : (hi - x) / (hi - mid)
            let a = amounts[k] / 100
            let response = a * (1 + (a > 0 ? Self.raiseSteepness : Self.lowerSteepness) * a * a)
            total += response * Self.amplitudes[k] * t * t * (3 - 2 * t)
        }
        return total
    }
}

/// The 1D texture the tone curve kernel reads: RGBA float texels, one curve per channel.
enum CurveTable {
    static let size = 1024

    /// `curves` is RGB master, then red, green, blue. Nil when everything is the identity.
    static func build(parametric: ParametricCurve, curves: [PointCurve]) -> [Float]? {
        if parametric.isIdentity && curves.allSatisfy(\.isIdentity) { return nil }
        let master = curves[0].isIdentity ? nil : curves[0].evaluator()
        let channels = curves[1...].map { $0.isIdentity ? nil : $0.evaluator() }
        var table = [Float](repeating: 1, count: size * 4)
        for i in 0..<size {
            let x = Double(i) / Double(size - 1)
            var y = x
            if !parametric.isIdentity { y = min(max(x + parametric.delta(at: x), 0), 1) }
            if let master { y = master(y) }
            for c in 0..<3 {
                let out = channels[c].map { $0(y) } ?? y
                table[i * 4 + c] = Float(min(max(out, 0), 1))
            }
        }
        return table
    }
}
