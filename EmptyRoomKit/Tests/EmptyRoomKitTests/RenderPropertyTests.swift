import CoreImage
import Foundation
import simd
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
        LightGroup().parameters.map { ($0.key, $0.range.lowerBound, $0.range.upperBound) }
    }()

    // MARK: Exposure

    @Test func exposurePlusOneDoublesLinearValues() {
        let out = Self.render(Self.gray(Self.ramp), DevelopSettings(["exposure": .number(1)]))
        for (x, y) in zip(Self.ramp, out) where x > 0 {
            #expect(abs(Double(y.x) / Double(2 * x) - 1) < 0.005, "x=\(x) -> \(y.x)")
        }
    }

    @Test(arguments: [-5.0, -2, -1, 1, 2, 5])
    func exposureScalesByTwoToTheStops(ev: Double) {
        let out = Self.render(Self.gray([0.18]), DevelopSettings(["exposure": .number(ev)]))
        #expect(abs(Double(out[0].x) / (0.18 * pow(2, ev)) - 1) < 0.005)
    }

    // MARK: Highlights

    /// Light the decoder keeps above white (up to 16× here) comes back under 1.0 at Highlights −100,
    /// and the tool leaves everything below its knee alone.
    @Test func highlightsMinusHundredPullsHeadroomBelowWhite() {
        let out = Self.render(Self.gray(Self.ramp), DevelopSettings(["highlights": .number(-100)]))
        for (x, y) in zip(Self.ramp, out) {
            #expect(y.x < 1, "x=\(x) -> \(y.x)")
            if x <= 0.18 { #expect(abs(Double(y.x) / Double(x) - 1) < 0.005 || x == 0, "x=\(x) -> \(y.x)") }
        }
    }

    // MARK: Contrast

    @Test(arguments: [-100.0, -50, 50, 100])
    func contrastLeavesMidGrayUnchanged(value: Double) {
        let out = Self.render(Self.gray([0.18]), DevelopSettings(["contrast": .number(value)]))
        #expect(abs(Double(out[0].x) / 0.18 - 1) < 0.005, "contrast=\(value): \(out[0].x)")
    }

    @Test func luminanceWeightsComeFromDisplayP3Primaries() {
        let w = WorkingSpace.luminanceWeights
        #expect(abs(w.x - 0.2289746) < 1e-4 && abs(w.y - 0.6917385) < 1e-4 && abs(w.z - 0.0792869) < 1e-4)
        #expect(abs(w.x + w.y + w.z - 1) < 1e-9)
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
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings(["exposure": .number(ev)]))
        for y in out { let l = Self.lab(y); #expect(abs(l.y) < 0.5 && abs(l.z) < 0.5) }
    }

    // MARK: Monotonic

    @Test(arguments: toneTools.flatMap { t in [(t.key, t.min), (t.key, t.max)] })
    func toneToolIsMonotonicOverRamp(key: String, value: Double) {
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings([key: .number(value)]))
        for (n, pair) in zip(out, out.dropFirst()).enumerated() {
            #expect(pair.1.y >= pair.0.y - 1e-5, "\(key)=\(value) at \(Self.sortedRamp[n]): \(pair.0.y) -> \(pair.1.y)")
        }
    }

    // MARK: Color tools

    /// Every color tool that must leave a gray ramp gray and in order: each mixer band's hue,
    /// saturation, luminance and gray amount (with and without black & white), each grading
    /// region's luminance, and grain.
    static let colorToolSettings: [(name: String, settings: [String: JSONValue])] = {
        var cases: [(String, [String: JSONValue])] = []
        for p in ColorMixerGroup().parameters {
            for v in [p.range.lowerBound, p.range.upperBound] {
                cases.append(("\(p.key)=\(v)", [p.key: .number(v)]))
                cases.append(("\(p.key)=\(v) bw", [p.key: .number(v), ColorMixerGroup.grayscale: .bool(true)]))
            }
        }
        for r in ColorGradingGroup.Region.allCases {
            for v in [-100.0, 100] { cases.append(("\(r.luminanceKey)=\(v)", [r.luminanceKey: .number(v)])) }
        }
        for v in [-100.0, 100] { cases.append(("grainAmount=\(v)", ["grainAmount": .number(v)])) }
        return cases
    }()

    @Test(arguments: colorToolSettings.map(\.name))
    func colorToolKeepsGrayNeutral(name: String) {
        let values = Self.colorToolSettings.first { $0.name == name }!.settings
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings(values))
        for (x, y) in zip(Self.sortedRamp, out) {
            let l = Self.lab(y)
            #expect(abs(l.y) < 0.5 && abs(l.z) < 0.5, "\(name) x=\(x): a*=\(l.y) b*=\(l.z)")
        }
    }

    @Test(arguments: colorToolSettings.map(\.name).filter { !$0.hasPrefix("grain") })
    func colorToolIsMonotonicOverRamp(name: String) {
        let values = Self.colorToolSettings.first { $0.name == name }!.settings
        let out = Self.render(Self.gray(Self.sortedRamp), DevelopSettings(values))
        for (n, pair) in zip(out, out.dropFirst()).enumerated() {
            #expect(pair.1.y >= pair.0.y - 1e-5, "\(name) at \(Self.sortedRamp[n]): \(pair.0.y) -> \(pair.1.y)")
        }
    }

    // MARK: Oklab color tools

    static func oklab(_ c: SIMD3<Float>) -> SIMD3<Double> { WorkingSpace.oklab(SIMD3(Double(c.x), Double(c.y), Double(c.z))) }

    /// In-gamut colors across the hue wheel at several lightness and chroma levels (OkLCh, linear P3).
    static let wheel: [SIMD3<Float>] = {
        var out = [SIMD3<Float>]()
        for l in [0.4, 0.6, 0.8] { for c in [0.03, 0.08, 0.14] { for h in stride(from: 0.0, to: 360, by: 7.5) {
            let rgb = WorkingSpace.fromOklab(SIMD3(l, c * cos(h * .pi / 180), c * sin(h * .pi / 180)))
            if rgb.min() >= 0, rgb.max() <= 1 { out.append(SIMD3(Float(rgb.x), Float(rgb.y), Float(rgb.z))) }
        } } }
        return out
    }()

    @Test(arguments: ColorMixerGroup.bands, [-100.0, 100])
    func mixerHueShiftKeepsOklabLightness(band: String, amount: Double) {
        let out = Self.render(Self.wheel, DevelopSettings([ColorMixerGroup.Channel.hue.key(band): .number(amount)]))
        var moved = 0
        for (x, y) in zip(Self.wheel, out) {
            #expect(abs(Self.oklab(x).x - Self.oklab(y).x) < 0.005, "\(band) \(amount): \(x)")
            if simd_length(x - y) > 0.02 { moved += 1 }
        }
        #expect(moved > 0, "\(band) hue shift did nothing")
    }

    @Test(arguments: [("saturationBlue", true), ("saturationYellow", true), ("saturation", false)])
    func fullDesaturationGivesGrayOfTheSameOklabLightness(key: String, isBand: Bool) {
        // The mixer's amount at −100 on every band; the presence slider at −100.
        let settings: [String: JSONValue] = isBand
            ? Dictionary(uniqueKeysWithValues: ColorMixerGroup.bands.map { (ColorMixerGroup.Channel.saturation.key($0), .number(-100)) })
            : ["saturation": .number(-100)]
        let out = Self.render(Self.wheel, DevelopSettings(settings))
        for (x, y) in zip(Self.wheel, out) {
            let (a, b) = (Self.oklab(x), Self.oklab(y))
            #expect(abs(a.x - b.x) < 0.002, "\(key) L \(a.x) -> \(b.x)")
            #expect(hypot(b.y, b.z) < 0.002, "\(key) chroma \(hypot(b.y, b.z))")
        }
    }

    @Test func vibranceRaisesLowChromaMoreThanHigh() {
        func chroma(_ c: Double) -> SIMD3<Float> {
            let rgb = WorkingSpace.fromOklab(SIMD3(0.6, c * cos(0.5), c * sin(0.5)))
            return SIMD3(Float(rgb.x), Float(rgb.y), Float(rgb.z))
        }
        let colors = [chroma(0.03), chroma(0.15)]
        let out = Self.render(colors, DevelopSettings(["vibrance": .number(100)]))
        let before = colors.map { hypot(Self.oklab($0).y, Self.oklab($0).z) }
        let after = out.map { hypot(Self.oklab($0).y, Self.oklab($0).z) }
        #expect(after[0] > before[0] * 1.3, "low chroma \(before[0]) -> \(after[0])")
        #expect(after[0] / before[0] > after[1] / before[1] * 1.3, "low \(after[0] / before[0])x, high \(after[1] / before[1])x")
        #expect(after[0] - before[0] > after[1] - before[1], "low +\(after[0] - before[0]), high +\(after[1] - before[1])")
    }

    @Test func gradingWeightsSumToOne() {
        // The same tint on shadows, midtones and highlights is the tint applied everywhere.
        let ramp = Self.gray([0.005, 0.02, 0.08, 0.18, 0.4, 0.8, 2])
        for (hue, sat, lum) in [(220.0, 60.0, 100.0), (40.0, 100.0, -100)] {
            var split = [String: JSONValue](), global = [String: JSONValue]()
            for r in ColorGradingGroup.Region.allCases {
                let vals: [String: JSONValue] = [r.hueKey: .number(hue), r.saturationKey: .number(sat), r.luminanceKey: .number(lum)]
                if r == .global { global = vals } else { split.merge(vals) { $1 } }
            }
            for balance in [-100.0, 0, 100] {
                split["gradeBalance"] = .number(balance)
                let a = Self.render(ramp, DevelopSettings(split), groups: [ColorGradingGroup()])
                let b = Self.render(ramp, DevelopSettings(global), groups: [ColorGradingGroup()])
                for (x, y) in zip(a, b) { #expect(simd_length(x - y) < 1e-4, "balance \(balance): \(x) vs \(y)") }
            }
        }
    }

    // MARK: Point curves

    /// Point curves are drawn over the display-encoded histogram and stored that way in presets and
    /// sidecars, so a point at display x must map display x to its y whatever axis the kernel edits on.
    static let importedCurve = PointCurve(points: [
        CGPoint(x: 0, y: 8), CGPoint(x: 64, y: 44), CGPoint(x: 128, y: 150), CGPoint(x: 192, y: 214), CGPoint(x: 255, y: 250),
    ])

    @Test func pointCurveActsOnDisplayEncodedValues() {
        let curve = Self.importedCurve.evaluator()
        let ramp = (0...64).map { Float($0) / 64 } + [0.18]
        let out = Self.render(Self.gray(ramp), DevelopSettings([ToneCurveGroup.rgb: Self.importedCurve.jsonValue!]),
                              groups: [ToneCurveGroup()])
        for (x, y) in zip(ramp, out) {
            let expected = Float(WorkingSpace.displayDecode(curve(WorkingSpace.displayEncode(Double(x)))))
            let (a, b) = (Self.lab(SIMD3(repeating: expected)), Self.lab(y))
            #expect(ColorDifference.deltaE2000((a.x, a.y, a.z), (b.x, b.y, b.z)) < 1, "x=\(x): \(y.x) vs \(expected)")
        }
        // The control point (128, 150): display 128/255 in, 150/255 out.
        let atPoint = Self.render(Self.gray([Float(WorkingSpace.displayDecode(128.0 / 255))]),
                                  DevelopSettings([ToneCurveGroup.rgb: Self.importedCurve.jsonValue!]), groups: [ToneCurveGroup()])
        #expect(abs(WorkingSpace.displayEncode(Double(atPoint[0].x)) - 150.0 / 255) < 0.004)
    }

    // MARK: ΔE2000

    /// Sharma, Wu and Dalal (2005), Table 1: pairs (L1 a1 b1, L2 a2 b2) and their ΔE00.
    static let sharma: [(Double, Double, Double, Double, Double, Double, Double)] = [
        (50.0000, 2.6772, -79.7751, 50.0000, 0.0000, -82.7485, 2.0425),
        (50.0000, 3.1571, -77.2803, 50.0000, 0.0000, -82.7485, 2.8615),
        (50.0000, 2.8361, -74.0200, 50.0000, 0.0000, -82.7485, 3.4412),
        (50.0000, -1.3802, -84.2814, 50.0000, 0.0000, -82.7485, 1.0000),
        (50.0000, -1.1848, -84.8006, 50.0000, 0.0000, -82.7485, 1.0000),
        (50.0000, -0.9009, -85.5211, 50.0000, 0.0000, -82.7485, 1.0000),
        (50.0000, 0.0000, 0.0000, 50.0000, -1.0000, 2.0000, 2.3669),
        (50.0000, -1.0000, 2.0000, 50.0000, 0.0000, 0.0000, 2.3669),
        (50.0000, 2.4900, -0.0010, 50.0000, -2.4900, 0.0009, 7.1792),
        (50.0000, 2.4900, -0.0010, 50.0000, -2.4900, 0.0010, 7.1792),
        (50.0000, 2.4900, -0.0010, 50.0000, -2.4900, 0.0011, 7.2195),
        (50.0000, 2.4900, -0.0010, 50.0000, -2.4900, 0.0012, 7.2195),
        (50.0000, -0.0010, 2.4900, 50.0000, 0.0009, -2.4900, 4.8045),
        (50.0000, -0.0010, 2.4900, 50.0000, 0.0010, -2.4900, 4.8045),
        (50.0000, -0.0010, 2.4900, 50.0000, 0.0011, -2.4900, 4.7461),
        (50.0000, 2.5000, 0.0000, 50.0000, 0.0000, -2.5000, 4.3065),
        (50.0000, 2.5000, 0.0000, 73.0000, 25.0000, -18.0000, 27.1492),
        (50.0000, 2.5000, 0.0000, 61.0000, -5.0000, 29.0000, 22.8977),
        (50.0000, 2.5000, 0.0000, 56.0000, -27.0000, -3.0000, 31.9030),
        (50.0000, 2.5000, 0.0000, 58.0000, 24.0000, 15.0000, 19.4535),
        (50.0000, 2.5000, 0.0000, 50.0000, 3.1736, 0.5854, 1.0000),
        (50.0000, 2.5000, 0.0000, 50.0000, 3.2972, 0.0000, 1.0000),
        (50.0000, 2.5000, 0.0000, 50.0000, 1.8634, 0.5757, 1.0000),
        (50.0000, 2.5000, 0.0000, 50.0000, 3.2592, 0.3350, 1.0000),
        (60.2574, -34.0099, 36.2677, 60.4626, -34.1751, 39.4387, 1.2644),
        (63.0109, -31.0961, -5.8663, 62.8187, -29.7946, -4.0864, 1.2630),
        (61.2901, 3.7196, -5.3901, 61.4292, 2.2480, -4.9620, 1.8731),
        (35.0831, -44.1164, 3.7933, 35.0232, -40.0716, 1.5901, 1.8645),
        (22.7233, 20.0904, -46.6940, 23.0331, 14.9730, -42.5619, 2.0373),
        (36.4612, 47.8580, 18.3852, 36.2715, 50.5065, 21.2231, 1.4146),
        (90.8027, -2.0831, 1.4410, 91.1528, -1.6435, 0.0447, 1.4441),
        (90.9257, -0.5406, -0.9208, 88.6381, -0.8985, -0.7239, 1.5381),
        (6.7747, -0.2908, -2.4247, 5.8714, -0.0985, -2.2286, 0.6377),
        (2.0776, 0.0795, -1.1350, 0.9033, -0.0636, -0.5514, 0.9082),
    ]

    @Test func deltaE2000ReproducesSharmaTestData() {
        #expect(Self.sharma.count == 34)
        for (n, r) in Self.sharma.enumerated() {
            let got = ColorDifference.deltaE2000((r.0, r.1, r.2), (r.3, r.4, r.5))
            #expect(abs(got - r.6) < 0.00005, "pair \(n + 1): \(got) vs \(r.6)")
            let back = ColorDifference.deltaE2000((r.3, r.4, r.5), (r.0, r.1, r.2))
            #expect(abs(back - r.6) < 0.00005, "pair \(n + 1) reversed: \(back) vs \(r.6)")
        }
    }
}
