import XCTest

final class JumpToToolTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testJumpFocusesSliderAndArrowsNudge() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        sleep(2)

        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertTrue(app.menuBars.menuItems["Jump to Tool…"].exists)
        app.typeKey(.escape, modifierFlags: [])

        app.typeKey("k", modifierFlags: .command)
        let field = window.textFields["jump-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("vig")
        XCTAssertTrue(window.descendants(matching: .any)["jump-result-vignette/vignetteAmount"].waitForExistence(timeout: 5))
        attach(window, "jump-results")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(field.exists)

        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("vig")
        window.descendants(matching: .any)["jump-result-vignette/vignetteAmount"].click()

        let value = window.textFields["value-vignetteAmount"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        XCTAssertFalse(field.exists)
        sleep(1)
        let before = Double(value.value as? String ?? "") ?? 0
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertEqual(Double(value.value as? String ?? "") ?? 0, before + 1)
        attach(window, "jump-focused")
        app.terminate()
    }

    @MainActor
    func testJumpToColorMixerUnfoldsIt() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        sleep(2)

        app.typeKey("k", modifierFlags: .command)
        let field = window.textFields["jump-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("color mixer")
        window.descendants(matching: .any)["jump-result-colorMixer/"].click()

        XCTAssertTrue(window.buttons["Collapse Color Mixer"].waitForExistence(timeout: 5))
        attach(window, "jump-color-mixer")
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
