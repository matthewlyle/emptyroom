import XCTest

final class AdjustmentsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testSliderTypeNudgeAndReset() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        openRail(window, "light")
        sleep(2)
        attach(window, "adjustments-rest")

        let value = window.textFields["value-contrast"]
        let slider = window.sliders["slider-contrast"]
        XCTAssertTrue(value.exists)
        XCTAssertEqual(value.value as? String, "0")

        value.click()
        value.typeKey("a", modifierFlags: .command)
        value.typeText("40\r")
        XCTAssertEqual(value.value as? String, "40")

        slider.click()  // a click changes nothing: the drag is relative
        slider.typeKey(.upArrow, modifierFlags: [])
        XCTAssertEqual(value.value as? String, "41")
        slider.typeKey(.downArrow, modifierFlags: .shift)
        XCTAssertEqual(value.value as? String, "31")

        slider.doubleClick()
        XCTAssertEqual(value.value as? String, "0")

        // A drag is relative: from the track's centre to the number moves the value up, wherever it was.
        slider.click(forDuration: 0.3, thenDragTo: value)
        XCTAssertGreaterThan(Double(value.value as? String ?? "") ?? 0, 30)
        sleep(2)
        attach(window, "adjustments-dragged")
        app.terminate()
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
