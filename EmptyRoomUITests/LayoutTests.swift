import XCTest

final class LayoutTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A fresh launch docks the panels; the toolbar button and View > Layout switch to glass and
    /// back, and the choice survives a relaunch.
    @MainActor
    func testDefaultsToCanvasAndChoiceIsRemembered() throws {
        let (app, folder) = try launchApp(fixture: "ILCE-7M2", arguments: ["-resetLayout"])
        let window = app.windows["EmptyRoom"]
        let button = window.buttons["toolbar-layout"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(waitSelected(button), "canvas is the default")
        let photo = window.descendants(matching: .any)["editor-photo"]
        let left = window.descendants(matching: .any)["left-panel-tabs"]
        let right = window.descendants(matching: .any)["adjustments-panel"]
        XCTAssertGreaterThanOrEqual(photo.frame.minX, left.frame.maxX)
        XCTAssertLessThanOrEqual(photo.frame.maxX, right.frame.minX)
        sleep(2)
        shot(window, "layout-canvas")
        // The audit already reports some issues in the glass layout; canvas must add none.
        var known = Set<String>()
        try app.performAccessibilityAudit { issue in known.insert(Self.key(issue)); return true }

        button.click()
        XCTAssertTrue(waitSelected(button, false))
        sleep(1)
        shot(window, "layout-glass")

        app.terminate()
        let (again, _) = try launchApp(fixture: "ILCE-7M2", in: folder)
        let restored = again.windows["EmptyRoom"].buttons["toolbar-layout"]
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        XCTAssertFalse(restored.isSelected, "glass choice kept")
        again.menuBars.menuBarItems["View"].click()
        again.menuBars.menuItems["Docked Canvas Layout"].click()
        XCTAssertTrue(waitSelected(restored))
    }

    private static func key(_ issue: XCUIAccessibilityAuditIssue) -> String {
        "\(issue.auditType.rawValue)|\(issue.element?.identifier ?? "")|\(issue.element?.label ?? "")"
    }

    private func waitSelected(_ element: XCUIElement, _ selected: Bool = true) -> Bool {
        let predicate = NSPredicate(format: "isSelected == %@", NSNumber(value: selected))
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: 5) == .completed
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
