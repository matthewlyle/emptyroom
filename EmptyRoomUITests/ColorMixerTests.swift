import XCTest

final class ColorMixerTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Orange saturation −50, Red hue +30, then Black & White, through the Color Mixer panel. The
    /// targeted tool's drag is covered by `ColorMixerGroup.band` unit tests: the UI test runner
    /// can't synthesize mouse drags here.
    @MainActor
    func testColorMixerSlidersAndBlackAndWhite() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        for section in ["White Balance", "Light", "Presence", "Tone Curve"] {
            let expanded = window.buttons["\(section), expanded"]  // collapsed state persists between runs
            if expanded.exists { expanded.click() }
        }
        let collapsed = window.buttons["Color Mixer, collapsed"]
        if collapsed.exists { collapsed.click() }
        XCTAssertTrue(window.buttons["Color Mixer, expanded"].waitForExistence(timeout: 5))

        window.radioButtons["Saturation"].click()
        set(window, "SaturationAdjustmentOrange", "-50")
        window.radioButtons["Hue"].click()
        set(window, "HueAdjustmentRed", "30")
        sleep(1)
        shot(window, "mixer-hsl")

        window.checkBoxes["color-mixer-bw"].click()
        window.radioButtons["Gray"].click()
        set(window, "GrayMixerBlue", "-60")
        sleep(1)
        shot(window, "mixer-bw")
        XCTAssertTrue(window.checkBoxes["targeted-tool"].exists || window.buttons["targeted-tool"].exists
                      || window.descendants(matching: .any)["targeted-tool"].exists)
        app.terminate()
    }

    private func set(_ window: XCUIElement, _ key: String, _ value: String) {
        let field = window.textFields["value-\(key)"]
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("\(value)\r")
        XCTAssertEqual(field.value as? String, value)
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
