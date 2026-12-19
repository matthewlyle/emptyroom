import XCTest

final class PanelsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testTabHidesAndShowsPanelsAndSectionsCollapse() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M3")
        let window = app.windows["EmptyRoom"]
        let panel = window.descendants(matching: .any)["adjustments-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertTrue(window.descendants(matching: .any)["left-panel-tabs"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].exists)
        sleep(2)
        shot(window, "panels-shown")

        // View > Hide Panels is bound to Tab; XCUI's synthetic Tab key never reaches the app, so use the menu.
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Hide Panels"].click()
        XCTAssertTrue(NSPredicate(format: "exists == false").evaluate(with: panel) || waitGone(panel))
        XCTAssertFalse(window.descendants(matching: .any)["filmstrip"].exists)
        shot(window, "panels-hidden")

        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Show Panels"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 5))

        // Collapsing Light hides its sliders.
        let contrast = window.sliders["slider-Contrast2012"]
        XCTAssertTrue(contrast.exists)
        window.buttons["Light, expanded"].click()
        XCTAssertTrue(waitGone(contrast))
        window.buttons["Light, collapsed"].click()
        XCTAssertTrue(contrast.waitForExistence(timeout: 5))
    }

    @MainActor
    func testReduceTransparencyAndIncreaseContrastShots() throws {
        for (flag, name) in [("-reduceTransparency", "reduce-transparency"), ("-increaseContrast", "increase-contrast")] {
            let (app, _) = try launchApp(fixture: "ILCE-7M3", arguments: [flag])
            let window = app.windows["EmptyRoom"]
            XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
            sleep(2)
            shot(window, name)
            app.terminate()
        }
    }

    @MainActor
    private func waitGone(_ element: XCUIElement) -> Bool {
        let e = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [e], timeout: 5) == .completed
    }

    @MainActor
    private func shot(_ window: XCUIElement, _ name: String) {
        let a = XCTAttachment(screenshot: window.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
