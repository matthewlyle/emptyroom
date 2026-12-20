import XCTest

final class CopySettingsTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testCopySheetThenPasteOntoAnotherPhoto() throws {
        let (first, dir) = try launchApp(fixture: "ILCE-7M2")
        first.terminate()
        let env = ProcessInfo.processInfo.environment
        let source = URL(filePath: env["EMPTYROOM_FIXTURES_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
        let other = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: source.path).sorted()
            .first { $0.localizedCaseInsensitiveContains("RX100M3") && !$0.hasSuffix(".emptyroom") })
        try FileManager.default.copyItem(at: source.appending(path: other), to: dir.appending(path: other))

        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-settings", #"{"Contrast2012":30,"Sharpness":40}"#], in: dir)
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))

        app.typeKey("c", modifierFlags: [.command, .shift])
        let detail = window.sheets.firstMatch.checkBoxes["copy-settings-group-detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertEqual(window.sheets.firstMatch.checkBoxes["copy-settings-group-crop"].value as? Int, 0, "Crop starts unticked")
        detail.click()
        attach(window, "copy-settings-sheet")
        window.sheets.firstMatch.buttons["sheet-primary"].click()

        let photos = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'thumb-'"))
        let target = photos.matching(NSPredicate(format: "identifier CONTAINS[c] 'RX100M3'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.click()
        app.typeKey("v", modifierFlags: [.command, .shift])
        window.radioButtons["History"].click()
        XCTAssertTrue(window.buttons["history-step-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["history-step-1"].label.hasPrefix("Paste Settings"), window.buttons["history-step-1"].label)
        XCTAssertFalse(window.buttons["history-step-2"].exists)
        attach(window, "pasted")
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
