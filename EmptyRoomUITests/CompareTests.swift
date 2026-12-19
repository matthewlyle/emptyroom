import XCTest

/// Before/after (#19): `\` shows the original with a Before label, the toolbar button shows the split, and the
/// divider drags. Screenshots go to the Mac probe's export.
final class CompareTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testBeforeAfterAndSplit() throws {
        let (app, _) = try launchApp(
            fixture: "ILCE-7M2", arguments: ["-settings", #"{"Exposure2012": 0.8, "Contrast2012": 40, "Saturation": -60}"#])
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        sleep(3)
        shot(window, "after")

        // A tap on `\` toggles the original and labels it.
        window.typeKey("\\", modifierFlags: [])
        XCTAssertTrue(window.staticTexts["Before"].waitForExistence(timeout: 3))
        sleep(3)
        shot(window, "before")
        window.typeKey("\\", modifierFlags: [])
        XCTAssertFalse(window.staticTexts["Before"].waitForExistence(timeout: 1))

        let button = window.buttons["Before/After"]
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.click()
        let divider = window.descendants(matching: .any)["compare-divider"]
        XCTAssertTrue(divider.waitForExistence(timeout: 3))
        sleep(2)
        shot(window, "split-vertical")
        let before = divider.frame.midX
        divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(forDuration: 0.1, thenDragTo: divider.coordinate(withNormalizedOffset: CGVector(dx: -6, dy: 0.5)))
        sleep(1)
        XCTAssertLessThan(divider.frame.midX, before - 50)
        shot(window, "split-dragged")

        app.menuBars.menuItems["Before/After Split, Horizontal"].firstMatch.click()
        sleep(2)
        shot(window, "split-horizontal")
        app.terminate()
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
