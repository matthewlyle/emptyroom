import XCTest

final class PanelsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Nothing but the rails sits beside the photo until a tool is opened; Tab hides rails and
    /// flyouts and brings them back with the same flyout open.
    @MainActor
    func testTabHidesAndShowsRailsAndFlyouts() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES"])
        let window = app.windows["EmptyRoom"]
        let panel = window.descendants(matching: .any)["adjustments-panel"]
        XCTAssertTrue(window.buttons["rail-light"].waitForExistence(timeout: 10))
        XCTAssertFalse(panel.exists, "no flyout open at launch")
        XCTAssertTrue(window.buttons["rail-history"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].exists)
        sleep(2)
        shot(window, "rails-only")

        openRail(window, "light")
        sleep(1)
        shot(window, "panels-shown")

        // View > Hide Panels is bound to Tab; XCUI's synthetic Tab key never reaches the app, so use the menu.
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Hide Panels"].click()
        XCTAssertTrue(waitGone(panel))
        XCTAssertFalse(window.buttons["rail-light"].exists)
        XCTAssertFalse(window.descendants(matching: .any)["filmstrip"].exists)
        shot(window, "panels-hidden")

        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Show Panels"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "same flyout open again")
        XCTAssertTrue(window.buttons["rail-light"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 5))
    }

    /// Icons open and close their flyout; one per rail; ⎋ and a click on the photo close them.
    @MainActor
    func testRailsOpenSwapAndClose() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES"])
        let window = app.windows["EmptyRoom"]
        let panel = window.descendants(matching: .any)["adjustments-panel"]
        let history = window.descendants(matching: .any)["history-panel"]
        XCTAssertTrue(window.buttons["rail-light"].waitForExistence(timeout: 10))

        window.buttons["rail-light"].click()
        XCTAssertTrue(window.sliders["slider-contrast"].waitForExistence(timeout: 5))
        window.buttons["rail-effects"].click()
        XCTAssertTrue(window.sliders["slider-vignetteAmount"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitGone(window.sliders["slider-contrast"]), "one flyout per rail")
        window.buttons["rail-effects"].click()
        XCTAssertTrue(waitGone(panel))

        window.buttons["rail-light"].click()
        window.buttons["rail-history"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(history.waitForExistence(timeout: 5), "one flyout on each rail")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitGone(panel))
        XCTAssertTrue(waitGone(history))

        window.buttons["rail-light"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        window.descendants(matching: .any)["editor-photo"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertTrue(waitGone(panel))
    }

    @MainActor
    func testReduceTransparencyAndIncreaseContrastShots() throws {
        for (flag, name) in [("-reduceTransparency", "reduce-transparency"), ("-increaseContrast", "increase-contrast")] {
            let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES", flag])
            let window = app.windows["EmptyRoom"]
            openRail(window, "light")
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
