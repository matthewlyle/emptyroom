import Foundation
import Testing
@testable import EmptyRoomKit

struct WhiteBalancePickTests {
    static let a7: URL? = RawDecoderTests.fixtures.first { $0.lastPathComponent.hasPrefix("ILCE-7M2") }

    /// Picks at several points of the a7 II fixture and renders at full resolution with the result:
    /// each picked point is neutral (|a*|, |b*| < 1), whatever its color was before.
    @Test(arguments: [(0.5, 0.5), (0.3, 0.6), (0.7, 0.4), (0.2, 0.2)])
    func pickedPointRendersNeutral(fx: Double, fy: Double) throws {
        let url = try #require(Self.a7, "run Tools/fixtures.sh")
        let renderer = PhotoRenderer.shared
        let size = try #require(renderer.fullSize(at: url))
        let frame = CameraCrop(at: url)?.size(of: size, settings: .default) ?? size
        let point = CGPoint(x: frame.width * fx, y: frame.height * fy)
        let picked = try #require(renderer.pickWhiteBalance(at: url, settings: .default, photoPoint: point))

        let settings = DevelopSettings([
            WhiteBalanceGroup.mode: .string(WhiteBalanceGroup.custom),
            WhiteBalanceGroup.temperature: .number(picked.temperature),
            WhiteBalanceGroup.tint: .number(picked.tint),
        ])
        let image = try #require(renderer.render(at: url, settings: settings, scale: 1))
        let lab = try #require(ColorChecker.lab(
            of: GoldenTests.pixels(image), width: image.width, height: image.height,
            x: point.x, y: Double(image.height) - point.y, half: 8))
        #expect(abs(lab.1) < 1 && abs(lab.2) < 1, "a* \(lab.1), b* \(lab.2) at \(picked)")
    }
}
