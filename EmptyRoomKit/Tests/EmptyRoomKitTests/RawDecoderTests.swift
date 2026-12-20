import CoreImage
import Foundation
import Testing
@testable import EmptyRoomKit

struct RawDecoderTests {
    /// The RX100 III is no longer supported; an old cached sample of it is ignored.
    static let fixtures: [URL] = {
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return names.filter { $0.hasSuffix(".ARW") && !$0.contains("RX100") }.sorted().map { URL(filePath: dir).appending(path: $0) }
    }()

    @Test func fixturesArePresent() {
        #expect(Self.fixtures.contains { $0.lastPathComponent.hasPrefix("ILCE-7M2") }, "run Tools/fixtures.sh")
    }

    @Test(arguments: fixtures)
    func decodesFixture(url: URL) throws {
        let image = try RawDecoder.image(at: url)
        #expect(image.extent.width > 1000)
        #expect(image.extent.height > 1000)
    }
}
