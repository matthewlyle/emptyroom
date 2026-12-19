import XCTest

final class ColorGradingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Shadows hue 220 / saturation 30 and highlights hue 40 / saturation 20 through the Color
    /// Grading panel. The wheel's drag is not exercised: the UI test runner can't synthesize drags here.
    @MainActor
    func testColorGradingShadowsAndHighlights() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        for section in ["White Balance", "Light", "Presence", "Tone Curve", "Color Mixer"] {
            let expanded = window.buttons["\(section), expanded"]  // collapsed state persists between runs
            if expanded.exists { expanded.click() }
        }
        let collapsed = window.buttons["Color Grading, collapsed"]
        if collapsed.exists { collapsed.click() }
        XCTAssertTrue(window.buttons["Color Grading, expanded"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.descendants(matching: .any)["color-wheel"].exists)

        set(window, "SplitToningShadowHue", "220")
        set(window, "SplitToningShadowSaturation", "30")
        window.radioButtons["Highlights"].click()
        set(window, "SplitToningHighlightHue", "40")
        set(window, "SplitToningHighlightSaturation", "20")
        sleep(1)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "color-grading"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    private func set(_ window: XCUIElement, _ key: String, _ value: String) {
        let field = window.textFields["value-\(key)"]
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("\(value)\r")
        XCTAssertEqual(field.value as? String, value)
    }
}
