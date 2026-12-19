import XCTest

final class HistoryTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testEditsSurviveRelaunchAndHistoryStepsShowTheirState() throws {
        var (app, folder) = try launchApp(fixture: "ILCE-7M3")
        var window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        sleep(2)

        type("0.35", into: "value-Exposure2012", window)
        type("15", into: "value-Contrast2012", window)
        XCTAssertTrue(window.buttons["history-step-2"].exists)
        XCTAssertEqual(window.buttons["history-step-2"].label.contains("Contrast +15"), true, window.buttons["history-step-2"].label)
        XCTAssertTrue(window.buttons["history-step-1"].label.contains("Exposure +0.35"), window.buttons["history-step-1"].label)

        // ⌘Z / ⌘⇧Z
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(window.textFields["value-Contrast2012"].value as? String, "0")
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(window.textFields["value-Contrast2012"].value as? String, "15")

        window.radioButtons["Snapshots"].click()
        window.textFields["snapshot-name"].click()
        window.textFields["snapshot-name"].typeText("Both\r")
        XCTAssertTrue(window.buttons["snapshot-Both"].waitForExistence(timeout: 3))
        sleep(1)
        app.terminate()

        // A second launch on the same folder opens the edited photo with the same history.
        app = try launchApp(fixture: "ILCE-7M3", in: folder).app
        window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        XCTAssertEqual(window.textFields["value-Exposure2012"].value as? String, "0.35")
        XCTAssertEqual(window.textFields["value-Contrast2012"].value as? String, "15")
        window.radioButtons["Snapshots"].click()
        XCTAssertTrue(window.buttons["snapshot-Both"].waitForExistence(timeout: 3))
        window.radioButtons["History"].click()
        window.buttons["history-step-1"].click()
        XCTAssertEqual(window.textFields["value-Exposure2012"].value as? String, "0.35")
        XCTAssertEqual(window.textFields["value-Contrast2012"].value as? String, "0")
        sleep(2)
        attach(window, "history-step1")
        app.terminate()
    }

    @MainActor
    func type(_ text: String, into id: String, _ window: XCUIElement) {
        let field = window.textFields[id]
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(text + "\r")
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
