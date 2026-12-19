import EmptyRoomKit
import Testing

struct EmptyRoomTests {
    @Test func appLinksEmptyRoomKit() {
        #expect(DataDirectory(environment: [:]).caches.lastPathComponent == "EmptyRoom")
    }
}
