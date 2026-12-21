import CoreGraphics
import Foundation
import Testing
@testable import EmptyRoomKit

/// Sharpening measured the ISO 12233 way: the slanted-edge spatial frequency response of a
/// tree trunk's left edge against the sky in the a7 II fixture (nearly vertical, a few degrees off).
struct SharpeningTests {
    struct Edge {
        var mtf50: Double
        var overshoot: Double
        var slope: Double
    }

    static let fixture = RawDecoderTests.fixtures.first { $0.lastPathComponent.hasPrefix("ILCE-7M2") }

    /// Region of the full-resolution render holding one slanted edge, dark on one side, bright on the other.
    static let region = (x: 20, y: 2195, width: 140, height: 100)

    static func measure(_ image: CGImage) -> Edge? {
        let ctx = CGContext(
            data: nil, width: region.width, height: region.height, bitsPerComponent: 8, bytesPerRow: region.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        // The gray conversion weighs the encoded channels; the same for every step, so steps compare.
        guard let crop = image.cropping(to: CGRect(x: region.x, y: region.y, width: region.width, height: region.height))
        else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: region.width, height: region.height))
        // The edge is closer to horizontal than vertical: work on the transposed image, where it is near-vertical.
        let (w, h) = (region.height, region.width)
        let buf = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h)
        func px(_ x: Int, _ y: Int) -> Double { Double(buf[x * region.width + y]) }

        // Edge position per row: the strongest gradient of a 5-pixel-smoothed profile, then a line fit that
        // narrows the rows it keeps to within 2 px (veins and specks).
        var rows = [(y: Double, x: Double)]()
        for y in 0..<h {
            var best = (g: 0.0, x: 0)
            for x in 3..<(w - 3) {
                let g = abs((px(x + 2, y) + px(x + 3, y)) - (px(x - 2, y) + px(x - 3, y)))
                if g > best.g { best = (g, x) }
            }
            rows.append((Double(y), Double(best.x)))
        }
        func fit(_ r: [(y: Double, x: Double)]) -> (slope: Double, offset: Double) {
            let n = Double(r.count)
            let my = r.reduce(0) { $0 + $1.y } / n, mx = r.reduce(0) { $0 + $1.x } / n
            let slope = r.reduce(0) { $0 + ($1.y - my) * ($1.x - mx) } / r.reduce(0) { $0 + ($1.y - my) * ($1.y - my) }
            return (slope, mx - slope * my)
        }
        var edgeLine = fit(rows)
        for tolerance in [8.0, 4, 2, 2] {
            let kept = rows.filter { abs($0.x - (edgeLine.offset + edgeLine.slope * $0.y)) < tolerance }
            guard kept.count > rows.count / 2 else { return nil }
            edgeLine = fit(kept)
        }
        let (slope, offset) = edgeLine

        // Edge spread function, oversampled 4x along the edge normal.
        let over = 4.0, span = 16
        var sum = [Double](repeating: 0, count: span * 8), count = sum
        let norm = (1 + slope * slope).squareRoot()
        for y in 0..<h {
            for x in 0..<w {
                let d = (Double(x) - offset - slope * Double(y)) / norm
                let bin = Int((d * over).rounded(.down)) + span * 4
                if bin >= 0 && bin < sum.count { sum[bin] += px(x, y); count[bin] += 1 }
            }
        }
        var esf = zip(sum, count).map { $1 > 0 ? $0 / $1 : Double.nan }
        for i in esf.indices where esf[i].isNaN {
            let lo = esf[..<i].last { !$0.isNaN }, hi = esf[i...].first { !$0.isNaN }
            esf[i] = lo.flatMap { l in hi.map { (l + $0) / 2 } } ?? lo ?? hi ?? 0
        }
        let first = esf.prefix(16).reduce(0, +) / 16, last = esf.suffix(16).reduce(0, +) / 16
        let leftHigh = first > last
        let line = zip(esf, esf.dropFirst()).map { leftHigh ? $0 - $1 : $1 - $0 }
        let peak = line.indices.max { line[$0] < line[$1] }!
        let half = 64  // Hann window around the peak, 16 px each side
        var lsf = [Double](repeating: 0, count: 2 * half)
        for i in 0..<(2 * half) {
            let j = peak - half + i
            guard j >= 0 && j < line.count else { continue }
            lsf[i] = line[j] * (0.5 - 0.5 * cos(2 * .pi * (Double(i) + 0.5) / Double(2 * half)))
        }
        func mtf(_ k: Int) -> Double {
            var re = 0.0, im = 0.0
            for (i, v) in lsf.enumerated() {
                let a = 2 * Double.pi * Double(k * i) / Double(lsf.count)
                re += v * cos(a); im += v * sin(a)
            }
            return (re * re + im * im).squareRoot()
        }
        let dc = mtf(0)
        // Frequency of bin k is k / (count / over) cycles per pixel.
        let binWidth = over / Double(lsf.count)
        var mtf50 = 0.0
        var previous = 1.0
        for k in 1..<(lsf.count / 2) {
            let m = mtf(k) / dc
            if m < 0.5 {
                mtf50 = (Double(k - 1) + (previous - 0.5) / (previous - m)) * binWidth
                break
            }
            previous = m
        }
        // Overshoot: how far the edge profile goes past its plateau on the bright side.
        let bright = leftHigh ? Array(esf.prefix(esf.count / 2 - 16)) : Array(esf.suffix(esf.count / 2 - 16))
        let dark = leftHigh ? Array(esf.suffix(esf.count / 2 - 16)) : Array(esf.prefix(esf.count / 2 - 16))
        let hi = bright.sorted()[bright.count / 2], lo = dark.sorted()[dark.count / 2]
        let top: Double = esf.max()!
        let overshoot: Double = (top - hi) / (hi - lo)
        return Edge(mtf50: mtf50, overshoot: max(overshoot, 0), slope: slope)
    }

    @Test func sharpeningRaisesMTF50() throws {
        let fixture = try #require(Self.fixture)
        var results = [(Double, Edge)]()
        for amount in stride(from: 0.0, through: 200, by: 40) {
            let settings = DevelopSettings(["sharpening": .number(amount)])
            let image = try #require(PhotoRenderer.shared.render(at: fixture, settings: settings, scale: 1))
            let edge = try #require(Self.measure(image))
            print(String(format: "sharpening %3.0f: MTF50 %.4f cycles/px, overshoot %.1f%%, slope %.4f", amount, edge.mtf50, edge.overshoot * 100, edge.slope))
            results.append((amount, edge))
        }
        for (a, b) in zip(results, results.dropFirst()) { #expect(b.1.mtf50 > a.1.mtf50, "MTF50 should rise from \(a.0) to \(b.0)") }
    }
}

struct DetailTests {
    @Test func format1DetailKeysMigrateToTheNearestSlider() {
        let old = DevelopSettings([
            "Sharpness": .number(60), "SharpenDetail": .number(30), "LuminanceSmoothing": .number(20),
            "ColorNoiseReduction": .number(10), "SharpenRadius": .number(2), "SharpenEdgeMasking": .number(40),
        ])
        let (migrated, dropped) = SidecarMigration.migrate(old)
        #expect(migrated.values.keys.sorted() == ["detail", "noiseColor", "noiseLuminance", "sharpening"])
        #expect(migrated.number("detail") == 30)
        #expect(dropped)  // Radius and Masking have no equivalent
    }

    @Test func untouchedDetailRendersWithTheDecodersOwnValues() throws {
        let fixture = try #require(SharpeningTests.fixture)
        let defaults = try #require(PhotoRenderer.shared.detailDefaults(at: fixture))
        for key in DetailGroup.keys { #expect(defaults[key] != nil) }
        let explicit = DevelopSettings(Dictionary(uniqueKeysWithValues: DetailGroup.keys.map { ($0, JSONValue.number(defaults[$0]!)) }))
        let a = try #require(PhotoRenderer.shared.render(at: fixture, settings: .default, scale: 0.25))
        let b = try #require(PhotoRenderer.shared.render(at: fixture, settings: explicit, scale: 0.25))
        #expect(GoldenTests.pixels(a) == GoldenTests.pixels(b))
    }
}
