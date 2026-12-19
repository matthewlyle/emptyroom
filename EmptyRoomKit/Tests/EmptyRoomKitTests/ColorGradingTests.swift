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
            "SplitToningShadowHue": 220, "SplitToningShadowSaturation": 60,
            "SplitToningHighlightHue": 40, "SplitToningHighlightSaturation": 60,
        ], [0.01, 0.9])
        #expect(out[0][2] > out[0][0])
        #expect(out[1][0] > out[1][2])
    }

    @Test func untouchedGradingAndCalibrationAreIdentity() {
        let levels: [Float] = [0.02, 0.2, 0.8]
        for group: any AdjustmentGroup in [ColorGradingGroup(), CalibrationGroup()] {
            let out = Self.render(group, ["ColorGradeBlending": 80], levels)
            for (o, l) in zip(out, levels) { #expect(o.allSatisfy { abs($0 - l) < 1e-5 }) }
        }
    }

    @Test func calibrationKeepsNeutralsNeutralExceptShadowTint() {
        let out = Self.render(CalibrationGroup(), ["RedHue": 100, "BlueSaturation": -80, "GreenHue": -50], [0.5])
        #expect(out[0].allSatisfy { abs($0 - 0.5) < 1e-4 })
        let tinted = Self.render(CalibrationGroup(), ["ShadowTint": 100], [0.01, 0.9])
        #expect(tinted[0][0] > tinted[0][1])
        #expect(abs(tinted[1][1] - 0.9) < 1e-4)
    }

    @Test func calibrationSaturationScalesPrimary() {
        let m = CalibrationGroup.matrix(hue: [0, 0, 0], saturation: [-100, 0, 0])
        // Pure red keeps less of its lead over green than the identity matrix, and white is preserved.
        #expect(m[0][0] - m[1][0] < 0.9)
        for row in m { #expect(abs(row.reduce(0, +) - 1) < 1e-9) }
    }
}
