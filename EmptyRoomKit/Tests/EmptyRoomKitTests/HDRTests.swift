import CoreGraphics
import Foundation
import Testing
@testable import EmptyRoomKit

struct HDRTests {
    static func clippedShare(_ image: CGImage) -> Double {
        let px = GoldenTests.pixels(image)
        var clipped = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i] == 255 || px[i + 1] == 255 || px[i + 2] == 255 { clipped += 1 }
        return Double(clipped) / Double(px.count / 4)
    }

    @Test(arguments: RawDecoderTests.fixtures)
    func headroomRendersAboveWhite(fixture: URL) throws {
        let hdr = DevelopSettings(["hdr": .number(100), "exposure": .number(1)])
        let extended = try #require(PhotoRenderer.shared.renderExtended(at: fixture, settings: hdr, scale: 0.125, draft: false)).image
        // Half-float extended linear: read the largest channel value.
        let data = try #require(extended.dataProvider?.data) as Data
        let peak = data.withUnsafeBytes { raw in
            raw.bindMemory(to: Float16.self).enumerated().filter { $0.offset % 4 != 3 }.map { Float($0.element) }.max() ?? 0
        }
        #expect(peak > 1.05)
    }

    @Test(arguments: RawDecoderTests.fixtures)
    func sdrRenderToneMapsInsteadOfClipping(fixture: URL) throws {
        let clipped = DevelopSettings(["exposure": .number(1)])
        let mapped = DevelopSettings(["exposure": .number(1), "hdr": .number(100)])
        let a = try #require(PhotoRenderer.shared.render(at: fixture, settings: clipped, scale: 0.125))
        let b = try #require(PhotoRenderer.shared.render(at: fixture, settings: mapped, scale: 0.125))
        #expect(Self.clippedShare(b) < Self.clippedShare(a))
    }
}
