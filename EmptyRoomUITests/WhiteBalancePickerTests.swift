import XCTest

final class WhiteBalancePickerTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The picker button toggles and Esc cancels; a click on the photo sets Temperature and Tint
    /// as one history step and ⌘Z restores the old ones.
    @MainActor
    func testPickerSetsWhiteBalanceAsOneStep() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES"])
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        let expanded = window.buttons["White Balance, collapsed"]
        if expanded.exists { expanded.click() }
        sleep(2)

        let picker = window.checkBoxes["white-balance-picker"].exists ? window.checkBoxes["white-balance-picker"] : window.buttons["white-balance-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, "White balance picker")
        let before = (window.textFields["value-temperature"].value as? String, window.textFields["value-tint"].value as? String)
        shot(window, "before")

        // Esc cancels: a later click on the photo only pans, nothing is recorded.
        picker.click()
        XCTAssertEqual(picker.value as? Int, 1)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(picker.value as? Int, 0)
        // A second press cancels too.
        picker.click(); picker.click()
        XCTAssertEqual(picker.value as? Int, 0)
        XCTAssertFalse(window.buttons["history-step-1"].exists)

        picker.click()
        window.descendants(matching: .any)["editor-photo"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertEqual(picker.value as? Int, 0)
        XCTAssertTrue(window.buttons["history-step-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(window.buttons["history-step-1"].label.contains("White Balance: Picked"), window.buttons["history-step-1"].label)
        XCTAssertFalse(window.buttons["history-step-2"].exists)
        XCTAssertNotEqual(window.textFields["value-temperature"].value as? String, before.0)
        sleep(2)
        shot(window, "after")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(window.textFields["value-temperature"].value as? String, before.0)
        XCTAssertEqual(window.textFields["value-tint"].value as? String, before.1)
        app.terminate()
    }

    @MainActor
    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
