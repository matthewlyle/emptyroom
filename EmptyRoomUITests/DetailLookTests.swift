import XCTest

/// Looks at the Detail section: every label must fit on one line. Run via the Mac probe.
final class DetailLookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testDetailLabelsDoNotWrap() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        for section in ["White Balance", "Light", "Presence", "Tone Curve"] {
            let expanded = window.buttons["\(section), expanded"]  // collapsed state persists between runs
            if expanded.exists { expanded.click() }
        }
        XCTAssertTrue(window.sliders["Lum. Contr."].waitForExistence(timeout: 5))
        sleep(2)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "detail"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
