import XCTest

final class LayoutTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// With both flyouts closed the photo has the window to itself apart from the rails, an old
    /// stored `editorLayout` is ignored, and the layout toolbar button and View > Layout are gone.
    @MainActor
    func testPhotoFillsTheWindowAtRest() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES", "-editorLayout", "canvas"])
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.buttons["rail-light"].waitForExistence(timeout: 10))
        let photo = window.descendants(matching: .any)["editor-photo"]
        XCTAssertGreaterThanOrEqual(photo.frame.width, 1076)
        XCTAssertFalse(window.buttons["toolbar-layout"].exists)
        XCTAssertFalse(window.descendants(matching: .any)["adjustments-panel"].exists)
        sleep(2)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "rails-at-rest"
        attachment.lifetime = .keepAlways
        add(attachment)
        // The toolbar and filmstrip already report issues; the rails must add none.
        try app.performAccessibilityAudit { issue in !(issue.element?.identifier.hasPrefix("rail-") ?? false) }

        openRail(window, "light")
        openRail(window, "history")
        sleep(2)
        let open = XCTAttachment(screenshot: window.screenshot())
        open.name = "flyouts-open"
        open.lifetime = .keepAlways
        add(open)
        app.typeKey(.escape, modifierFlags: [])

        app.menuBars.menuBarItems["View"].click()
        XCTAssertFalse(app.menuBars.menuItems["Docked Canvas Layout"].exists)
        XCTAssertFalse(app.menuBars.menuItems["Glass Overlay Layout"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Every rail icon is a labelled button.
    @MainActor
    func testRailIconsAreLabelledButtons() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES"])
        let window = app.windows["EmptyRoom"]
        for (id, label) in [("light", "Light"), ("color", "Color"), ("effects", "Effects"), ("detail", "Detail"), ("lut", "LUT"),
                            ("presets", "Presets"), ("history", "History"), ("snapshots", "Snapshots")] {
            let icon = window.buttons["rail-\(id)"]
            XCTAssertTrue(icon.waitForExistence(timeout: 10), id)
            XCTAssertEqual(icon.label, label)
        }
    }
}
