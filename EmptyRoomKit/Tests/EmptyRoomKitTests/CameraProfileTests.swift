import Testing
@testable import EmptyRoomKit

@Suite struct CameraProfileTests {
    @Test func rx100KeepsNeutralsAndWhite() throws {
        let profile = try #require(CameraProfile.forModel("DSC-RX100M3"))
        for row in profile.matrix { #expect(abs(row.reduce(0, +) - 1) < 1e-4) }
        #expect(profile.curve.first == 0)
        #expect(profile.curve.last == 1)
    }
}
