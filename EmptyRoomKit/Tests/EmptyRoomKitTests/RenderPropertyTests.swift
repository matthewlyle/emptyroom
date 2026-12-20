import CoreImage
import Foundation
import Testing
@testable import EmptyRoomKit

/// What each render operation must do, stated from physics and colorimetry (CIE 15:2018), not
/// from any reference app. A render PR keeps these green and adds the properties of its tool
/// (`.agents/workflow.md`, "Render properties"). Synthetic linear-light patches go through the
/// real adjustment groups and are read back in the working space, before the output transform.
struct RenderPropertyTests {
    static let workingSpace = PhotoRenderer.workingColorSpace
    static let context = CIContext(options: [.workingColorSpace: workingSpace, .cacheIntermediates: false])

    /// Linear-light gray from 0 to 16× diffuse white (0.18 is mid-gray; 16× is four stops over white).
    static let ramp: [Float] = (0...128).map { Float($0) / 8 } + [0.18]
    static let sortedRamp = ramp.sorted()

    /// One 1-pixel patch per color, linear extended Display P3.
    static func patches(_ colors: [SIMD3<Float>]) -> CIImage {
        var data = [Float]()
        for c in colors { data += [c.x, c.y, c.z, 1] }
        return CIImage(
            bitmapData: data.withUnsafeBytes { Data($0) }, bytesPerRow: data.count * 4,
            size: CGSize(width: colors.count, height: 1), format: .RGBAf, colorSpace: workingSpace)
    }

    static func read(_ image: CIImage, count: Int) -> [SIMD3<Float>] {
        var out = [Float](repeating: 0, count: count * 4)
        out.withUnsafeMutableBytes {
            context.render(image, toBitmap: $0.baseAddress!, rowBytes: count * 16,
                           bounds: CGRect(x: 0, y: 0, width: count, height: 1), format: .RGBAf, colorSpace: workingSpace)
        }
        return (0..<count).map { SIMD3(out[$0 * 4], out[$0 * 4 + 1], out[$0 * 4 + 2]) }
    }

    /// Every group, in render order, on `colors`.
    static func render(_ colors: [SIMD3<Float>], _ settings: DevelopSettings, groups: [any AdjustmentGroup]? = nil) -> [SIMD3<Float>] {
        var image = patches(colors)
        for group in groups ?? AdjustmentGroups.all {
            image = group.apply(to: image, settings: settings, context: RenderContext(scale: 1))
        }
        return read(image, count: colors.count)
    }

    static func gray(_ values: [Float]) -> [SIMD3<Float>] { values.map { SIMD3($0, $0, $0) } }

    /// CIELAB (D65) of linear Display P3.
    static func lab(_ c: SIMD3<Float>) -> SIMD3<Double> {
        let (r, g, b) = (Double(c.x), Double(c.y), Double(c.z))
        let x = (0.4865709 * r + 0.2656677 * g + 0.1982173 * b) / 0.95047
        let y = 0.2289746 * r + 0.6917385 * g + 0.0792869 * b
        let z = (0.0451134 * g + 1.0439444 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let (fx, fy, fz) = (f(x), f(y), f(z))
        return SIMD3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// The tone tools and the value each takes at its minimum and maximum.
    static let toneTools: [(key: String, min: Double, max: Double)] = {
        let light = LightGroup().parameters, curve = ToneCurveGroup().parameters.filter { $0.key.hasPrefix("Parametric") && !$0.key.hasSuffix("Split") }
        return (light + curve).map { ($0.key, $0.range.lowerBound, $0.range.upperBound) }
    }()

    // MARK: Exposure

    @Test func exposurePlusOneDoublesLinearValues() {
        let out = Self.render(Self.gray(Self.ramp), DevelopSettings(["Exposure2012": .number(1)]))
        for (x, y) in zip(Self.ramp, out) where x > 0 {
            #expect(abs(Double(y.x) / Double(2 * x) - 1) < 0.005, "x=\(x) -> \(y.x)")
        }
    }

    @Test(arguments: [-5.0, -2, -1, 1, 2, 5])
    func exposureScalesByTwoToTheStops(ev: Double) {
        let out = Self.render(Self.gray([0.18]), DevelopSettings(["Exposure2012": .number(ev)]))
        #expect(abs(Double(out[0].x) / (0.18 * pow(2, ev)) - 1) < 0.005)
    }

    // MARK: Neutrals

    @Test(arguments: toneTools.flatMap { t in [(t.key, t.min), (t.key, t.max)] })
    func toneToolKeepsGrayNeutral(key: String, value: Double) {
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings([key: .number(value)]))
        for (x, y) in zip(Self.sortedRamp, out) {
            let l = Self.lab(y)
            #expect(abs(l.y) < 0.5 && abs(l.z) < 0.5, "\(key)=\(value) x=\(x): a*=\(l.y) b*=\(l.z)")
        }
    }

    @Test(arguments: [-5.0, 5])
    func exposureKeepsGrayNeutral(ev: Double) {
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings(["Exposure2012": .number(ev)]))
        for y in out { let l = Self.lab(y); #expect(abs(l.y) < 0.5 && abs(l.z) < 0.5) }
    }

    // MARK: Monotonic

    /// Known failures: the parametric tone curve's bumps fold the curve back on itself at these
    /// extremes. Goes away when #101 removes the parametric curve, along with these entries.
    static let nonMonotonic: Set<String> = [
        "ParametricHighlights=-100.0", "ParametricLights=-100.0", "ParametricLights=100.0", "ParametricDarks=100.0",
    ]

    @Test(arguments: toneTools.flatMap { t in [(t.key, t.min), (t.key, t.max)] })
    func toneToolIsMonotonicOverRamp(key: String, value: Double) {
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings([key: .number(value)]))
        func check() {
            for (n, pair) in zip(out, out.dropFirst()).enumerated() {
                #expect(pair.1.y >= pair.0.y - 1e-5, "\(key)=\(value) at \(Self.sortedRamp[n]): \(pair.0.y) -> \(pair.1.y)")
            }
        }
        if Self.nonMonotonic.contains("\(key)=\(value)") { withKnownIssue("#101", check) } else { check() }
    }
}
