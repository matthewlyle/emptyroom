import XCTest

final class CropTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// R opens the tool, 4:5 and a 2° straighten set the window, Return applies it as one `Crop`
    /// step, ⌘] rotates, Esc cancels, ⌘Z undoes. Dragging handles is covered by `CropFrame` unit
    /// tests: the UI test runner can't synthesize mouse drags here.
    @MainActor
    func testCropStraightenRotateAndCancel() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        let overlay = window.descendants(matching: .any)["crop-overlay"]
        sleep(2)

        app.typeKey("r", modifierFlags: [])
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        window.descendants(matching: .any)["crop-aspect"].click()
        window.menuItems["4:5"].click()
        XCTAssertEqual(window.descendants(matching: .any)["crop-aspect"].value as? String, "4:5")
        let angle = window.textFields["value-CropAngle"]
        angle.click()
        angle.typeKey("a", modifierFlags: .command)
        angle.typeText("2\r")
        XCTAssertEqual(angle.value as? String, "2.0")
        sleep(1)
        shot(window, "crop-4x5-2deg")
        window.buttons["crop-apply"].click()
        XCTAssertFalse(overlay.waitForExistence(timeout: 1))
        XCTAssertTrue(window.buttons["history-step-1"].label.contains("Crop"), window.buttons["history-step-1"].label)
        sleep(1)
        shot(window, "crop-applied")

        app.typeKey("]", modifierFlags: .command)
        XCTAssertTrue(window.buttons["history-step-2"].waitForExistence(timeout: 3))
        XCTAssertTrue(window.buttons["history-step-2"].label.contains("Rotate Right"), window.buttons["history-step-2"].label)
        sleep(1)
        shot(window, "crop-rotated")

        app.typeKey("r", modifierFlags: [])
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(overlay.waitForExistence(timeout: 1))
        XCTAssertFalse(window.buttons["history-step-3"].exists)

        app.typeKey("z", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        sleep(1)
        shot(window, "crop-undone")
        app.terminate()
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
