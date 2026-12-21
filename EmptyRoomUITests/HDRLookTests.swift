import XCTest

/// The HDR slider (issue #113): the Light panel and the photo at HDR 0 and 100, Exposure +1.
final class HDRLookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testHDRSlider() throws {
        for hdr in [0, 100] {
            let (app, _) = try launchApp(
                fixture: "ILCE-7M2",
                arguments: ["-ApplePersistenceIgnoreState", "YES", "-collapsedSections", "whiteBalance,presence,toneCurve,colorMixer,colorGrading,detail,effects,lut,crop", "-settings", #"{"exposure": 1.0, "hdr": \#(hdr)}"#])
            let window = app.windows["EmptyRoom"]
            XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 15))
            sleep(3)
            let attachment = XCTAttachment(screenshot: window.screenshot())
            attachment.name = "hdr-\(hdr)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }
}
