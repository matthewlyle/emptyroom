import XCTest

final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testOpensDarkWindowTitledEmptyRoom() {
        let app = launchApp(arguments: ["-fixture", "ILCE-7M3", "-panel", "adjustments", "-settings", #"{"Exposure2012": 0.5}"#])
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue((app.staticTexts["launch-fixture"].value as? String ?? "").contains("ILCE-7M3"))
        XCTAssertEqual(app.staticTexts["launch-panel"].value as? String, "panel: adjustments")
        XCTAssertEqual(app.staticTexts["launch-settings"].value as? String, "settings: 1 keys")
        attachScreenshot(of: window, named: "launch")
    }

    @MainActor
    func testFilmstripListsARWsAndArrowsMove() throws {
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        let app = launchApp(arguments: ["-folder", dir])
        XCTAssertTrue(app.windows["EmptyRoom"].waitForExistence(timeout: 10))
        let shown = app.staticTexts["open-photo"]
        XCTAssertTrue(app.descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 10))
        let first = shown.value as? String
        XCTAssertNotNil(first)
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertNotEqual(shown.value as? String, first)
        attachScreenshot(of: app.windows["EmptyRoom"], named: "filmstrip")
    }

    @MainActor
    func launchApp(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        for key in ["EMPTYROOM_DATA_DIR", "EMPTYROOM_FIXTURES_DIR"] {
            if let value = env[key] { app.launchEnvironment[key] = value }
        }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    func attachScreenshot(of window: XCUIElement, named name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
