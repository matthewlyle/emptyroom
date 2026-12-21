import XCTest

final class ClippingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Exposure +3 on the a7 II fixture: the histogram shows, J turns both overlays on and off,
    /// and each triangle toggles its own overlay.
    @MainActor
    func testJAndTrianglesToggleOverlays() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-settings", #"{"exposure": 3.0}"#])
        let window = app.windows["EmptyRoom"]
        let panel = window.descendants(matching: .any)["histogram-panel"]
        openRail(window, "light")
        // showHistogram persists in the app's defaults: a run that died while it was off leaves it off.
        XCTAssertTrue(window.buttons["toolbar-histogram"].waitForExistence(timeout: 10))
        if !panel.waitForExistence(timeout: 3) { window.buttons["toolbar-histogram"].click() }
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let highlights = window.buttons["clip-highlights"], shadows = window.buttons["clip-shadows"]
        XCTAssertEqual(highlights.value as? String, "Overlay off")
        sleep(3)
        shot(window, "histogram-overlays-off")

        app.typeKey("j", modifierFlags: [])
        XCTAssertEqual(highlights.value as? String, "Overlay on")
        XCTAssertEqual(shadows.value as? String, "Overlay on")
        sleep(1)
        shot(window, "histogram-overlays-on")

        shadows.click()
        XCTAssertEqual(shadows.value as? String, "Overlay off")
        XCTAssertEqual(highlights.value as? String, "Overlay on")
        sleep(1)
        shot(window, "histogram-highlights-only")

        app.typeKey("j", modifierFlags: [])
        XCTAssertEqual(highlights.value as? String, "Overlay off")

        window.buttons["toolbar-histogram"].click()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        // The toggle persists in the app's defaults: leave it on for later runs.
        window.buttons["toolbar-histogram"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
