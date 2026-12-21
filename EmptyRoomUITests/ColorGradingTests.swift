import XCTest

final class ColorGradingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Shadows hue 220 / saturation 30 and highlights hue 40 / saturation 20 through the Color
    /// Grading panel. The wheel's drag is not exercised: the UI test runner can't synthesize drags here.
    @MainActor
    func testColorGradingShadowsAndHighlights() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        openRail(window, "color")
        window.buttons["disclose-colorGrading"].click()
        XCTAssertTrue(window.descendants(matching: .any)["color-wheel"].exists)

        set(window, "gradeShadowHue", "220")
        set(window, "gradeShadowSaturation", "30")
        window.radioButtons["Highlights"].click()
        set(window, "gradeHighlightHue", "40")
        set(window, "gradeHighlightSaturation", "20")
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
