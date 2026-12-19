import XCTest

final class AdjustmentsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testSliderTypeNudgeAndReset() {
        let app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        for key in ["EMPTYROOM_DATA_DIR", "EMPTYROOM_FIXTURES_DIR"] {
            if let value = env[key] { app.launchEnvironment[key] = value }
        }
        app.launchArguments = ["-fixture", "ILCE-7M3"]
        app.launch()
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10), app.debugDescription)
        sleep(2)
        attach(window, "adjustments-rest")

        let value = window.textFields["value-Contrast2012"]
        let slider = window.sliders["slider-Contrast2012"]
        XCTAssertTrue(value.exists)
        XCTAssertEqual(value.value as? String, "0")

        value.click()
        value.typeKey("a", modifierFlags: .command)
        value.typeText("40\r")
        XCTAssertEqual(value.value as? String, "40")

        slider.click()
        slider.typeKey(.upArrow, modifierFlags: [])
        XCTAssertEqual(value.value as? String, "1")
        slider.typeKey(.downArrow, modifierFlags: .shift)
        XCTAssertEqual(value.value as? String, "-9")

        slider.doubleClick()
        XCTAssertEqual(value.value as? String, "0")

        slider.adjust(toNormalizedSliderPosition: 0.9)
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
