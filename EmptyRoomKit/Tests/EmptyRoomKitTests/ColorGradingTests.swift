import CoreImage
import Testing
@testable import EmptyRoomKit

struct ColorGradingTests {
    /// Neutral patches `block` pixels wide, as linear working-space pixels.
    static let block = 32
    static func grays(_ levels: [Float]) -> CIImage {
        var px = [Float]()
        for l in levels { for _ in 0..<block { px += [l, l, l, 1] } }
        return CIImage(
            bitmapData: px.withUnsafeBytes { Data($0) }, bytesPerRow: levels.count * block * 16,
            size: CGSize(width: levels.count * block, height: 1), format: .RGBAf, colorSpace: nil)
    }

    static func render(_ group: any AdjustmentGroup, _ values: [String: Double], _ levels: [Float]) -> [[Float]] {
        let image = group.apply(
            to: grays(levels), settings: DevelopSettings(values.mapValues { .number($0) }), context: RenderContext(scale: 1))
        let width = levels.count * block
        var px = [Float](repeating: 0, count: width * 4)
        CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()]).render(
            image, toBitmap: &px, rowBytes: width * 16,
            bounds: CGRect(x: 0, y: 0, width: width, height: 1), format: .RGBAf, colorSpace: nil)
        return (0..<levels.count).map { let i = ($0 * block + block / 2) * 4; return Array(px[i..<i + 3]) }
    }

    @Test func shadowsGoBlueAndHighlightsWarm() {
        let out = Self.render(ColorGradingGroup(), [
            "gradeShadowHue": 220, "gradeShadowSaturation": 60,
            "gradeHighlightHue": 40, "gradeHighlightSaturation": 60,
        ], [0.01, 0.9])
        #expect(out[0][2] > out[0][0])
        #expect(out[1][0] > out[1][2])
    }

    @Test func untouchedGradingIsIdentity() {
        let levels: [Float] = [0.02, 0.2, 0.8]
        let out = Self.render(ColorGradingGroup(), ["gradeBlending": 80], levels)
        for (o, l) in zip(out, levels) { #expect(o.allSatisfy { abs($0 - l) < 1e-5 }) }
    }
}
