import XCTest

final class PresetsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testApplyPresetAsOneStepWithAmount() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        window.radioButtons["Presets"].click()
        // Collapsing a pack hides its rows and brings the next pack into view.
        let smal = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preset-SMAL/'")).firstMatch
        XCTAssertTrue(smal.waitForExistence(timeout: 20), "no bundled presets")
        window.buttons["preset-pack-SMAL"].click()
        XCTAssertFalse(smal.exists)
        let rows = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preset-VSCO Film/'"))
        let found = rows.firstMatch.waitForExistence(timeout: 20)
        if !found { attach(window, "presets-missing"); print(app.debugDescription) }
        XCTAssertTrue(found, "no bundled presets")
        let row = rows.firstMatch
        row.hover()
        // Move across rows so the signposted render times of hover previews can be read from the log.
        for i in 1..<6 { rows.element(boundBy: i).hover(); usleep(600_000) }
        row.hover()
        XCTAssertFalse(window.staticTexts["applied-preset"].exists, "hover must not apply")
        sleep(1)
        attach(window, "preset-hover")
        row.click()
        XCTAssertTrue(window.staticTexts["applied-preset"].waitForExistence(timeout: 3))
        let amount = window.textFields["value-PresetAmount"]
        XCTAssertEqual(amount.value as? String, "100")
        amount.click()
        amount.typeKey("a", modifierFlags: .command)
        amount.typeText("50\r")
        sleep(1)
        attach(window, "preset-applied-50")
        window.radioButtons["History"].click()
        XCTAssertTrue(window.buttons["history-step-1"].label.contains("Preset:"), window.buttons["history-step-1"].label)
        XCTAssertFalse(window.buttons["history-step-2"].exists, "Amount must update the step, not add one")
    }

    @MainActor
    func testStripThumbnailClickAppliesPreset() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        window.radioButtons["Presets"].click()
        let toggle = window.descendants(matching: .any)["preset-strip-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        if (toggle.value as? Int) != 1 { toggle.click() }
        let cells = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preset-strip-' AND NOT identifier IN {'preset-strip-toggle','preset-strip-pack'}"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 20), "no strip thumbnails")
        sleep(4)
        attach(window, "preset-strip")
        cells.element(boundBy: 1).click()
        XCTAssertTrue(window.staticTexts["applied-preset"].waitForExistence(timeout: 3))
        sleep(1)
        attach(window, "preset-strip-applied")
    }

    @MainActor
    func testSaveRenameDeleteUserPreset() throws {
        let data = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-data-\(UUID().uuidString)")
        let (app, _) = try launchApp(fixture: "ILCE-7M2", dataDirectory: data)
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        window.radioButtons["Presets"].click()
        XCTAssertTrue(window.buttons["preset-pack-SMAL"].waitForExistence(timeout: 20))
        window.buttons["preset-pack-SMAL"].click()
        let first = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preset-VSCO Film/'")).element(boundBy: 5)
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        first.click()
        XCTAssertTrue(window.staticTexts["applied-preset"].waitForExistence(timeout: 3))

        window.menuButtons["preset-add"].click()
        window.menuItems["Save Preset…"].click()
        let name = app.textFields["save-preset-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["sheet-primary"].isEnabled, "needs a name")
        XCTAssertEqual(app.checkBoxes["save-preset-group-crop"].value as? Int, 0, "crop off by default")
        XCTAssertEqual(app.checkBoxes["save-preset-group-light"].value as? Int, 1)
        name.click()
        name.typeText("Mine")
        attach(app.windows.firstMatch, "save-preset-sheet")
        app.buttons["sheet-primary"].click()
        let row = window.descendants(matching: .any)["preset-User Presets/Mine.xmp"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["preset-pack-User Presets"].exists)
        attach(window, "user-presets")
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.appending(path: "Presets/Mine.xmp").path))

        row.rightClick()
        XCTAssertTrue(app.menuItems["Reveal in Finder"].waitForExistence(timeout: 3))
        attach(window, "user-preset-menu")
        app.menus.containing(.menuItem, identifier: "Reveal in Finder").firstMatch.menuItems["Delete"].click()
        XCTAssertFalse(row.waitForExistence(timeout: 1))
        window.descendants(matching: .any)["preset-undo-delete"].firstMatch.click()
        XCTAssertTrue(row.waitForExistence(timeout: 3), "undo brings it back")
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
