import Foundation
import Testing
@testable import EmptyRoomKit

struct LaunchStateTests {
    @Test func parsesAllThreeArguments() {
        let state = LaunchState(arguments: ["app", "-fixture", "ILCE-7M2", "-settings", #"{"Exposure2012": 0.5, "Name": "x"}"#, "-panel", "adjustments"])
        #expect(state.fixture == "ILCE-7M2")
        #expect(state.panel == "adjustments")
        #expect(state.settings == ["Exposure2012": .number(0.5), "Name": .string("x")])
        #expect(state.settingsError == nil)
    }

    @Test func noArgumentsMeansDefaultState() {
        #expect(LaunchState(arguments: ["app"]) == LaunchState())
    }

    @Test func badSettingsAreReportedNotIgnored() {
        #expect(LaunchState(arguments: ["app", "-settings", "[1]"]).settingsError != nil)
    }

    @Test func fixtureResolvesByNameFragment() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "emptyroom-launch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for n in ["ILCE-7M2_a.ARW", "DSC-RX100M3_b.ARW"] { try Data().write(to: dir.appending(path: n)) }
        #expect(LaunchState(fixture: "rx100").fixtureURL(in: dir)?.lastPathComponent == "DSC-RX100M3_b.ARW")
        #expect(LaunchState(fixture: "nope").fixtureURL(in: dir) == nil)
    }
}
