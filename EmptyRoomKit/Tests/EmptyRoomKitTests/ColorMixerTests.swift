import CoreImage
import Testing
@testable import EmptyRoomKit

struct ColorMixerTests {
    static let width = 720

    /// A full hue ramp at 0.5° per pixel, full saturation and value, as linear working-space pixels.
    static func hueRamp() -> CIImage {
        func linear(_ c: Double) -> Float { Float(c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)) }
        var px = [Float]()
        for i in 0..<width {
            let h = Double(i) / 2 / 60
            let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
            let (r, g, b): (Double, Double, Double) = switch Int(h) {
            case 0: (1, x, 0); case 1: (x, 1, 0); case 2: (0, 1, x); case 3: (0, x, 1); case 4: (x, 0, 1); default: (1, 0, x)
            }
            px += [linear(r), linear(g), linear(b), 1]
        }
        return CIImage(
            bitmapData: px.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
            size: CGSize(width: width, height: 1), format: .RGBAf, colorSpace: nil)
    }

    static func render(_ image: CIImage) -> [[Float]] {
        var px = [Float](repeating: 0, count: width * 4)
        CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
            .render(image, toBitmap: &px, rowBytes: width * 16, bounds: CGRect(x: 0, y: 0, width: width, height: 1), format: .RGBAf, colorSpace: nil)
        return (0..<width).map { Array(px[$0 * 4..<$0 * 4 + 3]) }
    }

    static func apply(_ values: [String: Double]) -> [[Float]] {
        let settings = DevelopSettings(values.mapValues { .number($0) })
        return render(ColorMixerGroup().apply(to: hueRamp(), settings: settings, context: RenderContext(scale: 1)))
    }

    @Test func untouchedBandsStayPut() {
        let ramp = Self.hueRamp()
        let before = Self.render(ramp)
        let after = Self.apply(["saturationOrange": -100, "hueRed": 100])
        func hue(_ c: [Float]) -> Double {
            WorkingSpace.oklchHue(WorkingSpace.oklab(SIMD3(Double(c[0]), Double(c[1]), Double(c[2]))))
        }
        // Hues 115°…325° (OkLCh) are outside Red and Orange's reach: unchanged.
        for i in 0..<Self.width where (115...325).contains(hue(before[i])) {
            #expect(zip(before[i], after[i]).allSatisfy { abs($0 - $1) < 1e-4 }, "pixel \(i)")
        }
        // The orange center loses all saturation.
        let orange = (0..<Self.width).min { abs(hue(before[$0]) - 65) < abs(hue(before[$1]) - 65) }!
        #expect(abs(after[orange][0] - after[orange][2]) < 0.01)
    }

    @Test func noBandingAtBandEdges() {
        // A hue shift of a whole band moves colors by at most 30° across 0.5°-wide steps: neighbors
        // may never jump (a hard band edge would show as a step far above the ramp's own slope).
        for values in [["hueYellow": 100.0, "hueGreen": -100], ["luminanceAqua": 100, "saturationBlue": -100, "huePurple": 100]] {
            let out = Self.apply(values)
            var worst: Float = 0
            for i in 1..<Self.width {
                worst = max(worst, zip(out[i], out[i - 1]).map { abs($0 - $1) }.max()!)
            }
            #expect(worst < 0.1, "largest neighbor step \(worst)")
        }
    }

    @Test func grayMixerWeightsBands() {
        let plain = Self.apply([ColorMixerGroup.grayscale: 0])  // identity
        #expect(plain.count == Self.width)
        func gray(_ mix: [String: Double]) -> [[Float]] {
            var v = mix.mapValues { JSONValue.number($0) }
            v[ColorMixerGroup.grayscale] = .bool(true)
            return Self.render(ColorMixerGroup().apply(to: Self.hueRamp(), settings: DevelopSettings(v), context: RenderContext(scale: 1)))
        }
        let flat = gray([:]), bright = gray(["grayBlue": 100]), dark = gray(["grayBlue": -100])
        #expect(flat[480].allSatisfy { abs($0 - flat[480][0]) < 1e-4 })  // r = g = b
        #expect(bright[480][0] > flat[480][0] * 1.5)
        #expect(dark[480][0] < flat[480][0] * 0.7)
        #expect(abs(bright[0][0] - flat[0][0]) < 1e-3)  // red untouched by the blue weight
    }

    static func lightness(_ rgb: [Float]) -> Double {
        let w = WorkingSpace.luminanceWeights
        let y = max(0, w.x * Double(rgb[0]) + w.y * Double(rgb[1]) + w.z * Double(rgb[2]))
        return y > 216.0 / 24389 ? 116 * cbrt(y) - 16 : 24389.0 / 27 * y
    }

    static func gray(_ values: [String: Double], _ image: CIImage) -> [[Float]] {
        var v = values.mapValues { JSONValue.number($0) }
        v[ColorMixerGroup.grayscale] = .bool(true)
        return render(ColorMixerGroup().apply(to: image, settings: DevelopSettings(v), context: RenderContext(scale: 1)))
    }

    @Test func grayKeepsColorLightness() {
        // The hue ramp holds all six primaries and secondaries at full saturation.
        let color = Self.render(Self.hueRamp()), bw = Self.gray([:], Self.hueRamp())
        for i in stride(from: 0, to: Self.width, by: 60) {
            let d = abs(Self.lightness(color[i]) - Self.lightness(bw[i]))
            #expect(d < 0.5, "hue \(Double(i) / 2)°: ΔL* \(d)")
        }
    }

    @Test func grayBandMovesOnlyItself() {
        let flat = Self.gray([:], Self.hueRamp()), bright = Self.gray(["grayBlue": 100], Self.hueRamp())
        #expect(Self.lightness(bright[480]) - Self.lightness(flat[480]) > 5)
        // Blue's weight reaches only the hues between Aqua's and Purple's centers; every pixel whose
        // nearest band is another one must not move.
        let color = Self.render(Self.hueRamp())
        var checked = 0
        for i in 0..<Self.width {
            guard let b = ColorMixerGroup.band(
                red: WorkingSpace.displayEncode(Double(color[i][0])), green: WorkingSpace.displayEncode(Double(color[i][1])),
                blue: WorkingSpace.displayEncode(Double(color[i][2]))),
                  !["Aqua", "Blue", "Purple"].contains(b) else { continue }
            checked += 1
            let d = abs(Self.lightness(bright[i]) - Self.lightness(flat[i]))
            #expect(d < 0.5, "pixel \(i) (\(b)): ΔL* \(d)")
        }
        #expect(checked > 300)
    }

    @Test func bandUnderColor() {
        #expect(ColorMixerGroup.band(red: 0.9, green: 0.5, blue: 0.1) == "Orange")
        #expect(ColorMixerGroup.band(red: 0.9, green: 0.8, blue: 0.1) == "Yellow")
        #expect(ColorMixerGroup.band(red: 0.2, green: 0.3, blue: 0.9) == "Blue")
        #expect(ColorMixerGroup.band(red: 0.9, green: 0.1, blue: 0.2) == "Red")
        #expect(ColorMixerGroup.band(red: 0.5, green: 0.5, blue: 0.5) == nil)
    }
}
