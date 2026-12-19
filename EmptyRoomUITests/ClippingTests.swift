import XCTest

final class ClippingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Exposure +3 on the a7 II fixture: the histogram shows, J turns both overlays on and off,
    /// and each triangle toggles its own overlay.
    @MainActor
    func testJAndTrianglesToggleOverlays() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-settings", #"{"Exposure2012": 3.0}"#])
        let window = app.windows["EmptyRoom"]
        let panel = window.descendants(matching: .any)["histogram-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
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
        XCTAssertFalse(panel.exists)
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
