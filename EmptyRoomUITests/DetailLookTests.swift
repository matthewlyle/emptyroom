import XCTest

/// Looks at the Detail section: every label (the five Detail sliders) must fit on one line. Run via the Mac probe.
final class DetailLookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testDetailLabelsDoNotWrap() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-panel", "lab"])
        let window = app.windows["Design Lab"]
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        let rail = window.descendants(matching: .any)["lab-rail-detail"]
        XCTAssertTrue(rail.waitForExistence(timeout: 10))
        rail.click()
        XCTAssertTrue(window.sliders["Moiré"].waitForExistence(timeout: 5))
        sleep(2)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "detail"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
