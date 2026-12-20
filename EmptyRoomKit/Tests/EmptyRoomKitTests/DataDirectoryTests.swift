import Foundation
import Testing
@testable import EmptyRoomKit

struct DataDirectoryTests {
    @Test func debugBuildsHonourOverride() {
        let dir = DataDirectory(environment: ["EMPTYROOM_DATA_DIR": "/tmp/emptyroom-test"])
        #expect(dir.caches.path == "/tmp/emptyroom-test/Caches")
        #expect(dir.settings.path == "/tmp/emptyroom-test/Settings")
        #expect(dir.presets.path == "/tmp/emptyroom-test/Presets")
    }

    @Test func defaultsToUserLibrary() {
        let dir = DataDirectory(environment: [:])
        #expect(dir.caches.path.hasSuffix("/Library/Caches/EmptyRoom"))
        #expect(dir.settings.path.hasSuffix("/Library/Application Support/EmptyRoom"))
    }
}
