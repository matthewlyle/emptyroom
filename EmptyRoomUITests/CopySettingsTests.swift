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
        untick(detail)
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

    /// Three photos in one throwaway folder: A (edited at launch), B and C.
    @MainActor
    private func threePhotoFolder() throws -> (folder: URL, a: String, b: String, c: String) {
        let (first, dir) = try launchApp(fixture: "ILCE-7M2")
        first.terminate()
        let env = ProcessInfo.processInfo.environment
        let source = URL(filePath: env["EMPTYROOM_FIXTURES_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
        let names = try FileManager.default.contentsOfDirectory(atPath: source.path).sorted().filter { !$0.hasSuffix(".emptyroom") }
        let a = try XCTUnwrap(names.first { $0.contains("ILCE-7M2") })
        let b = try XCTUnwrap(names.first { $0.contains("RX100M3") })
        let c = "ILCE-7M2__DSC1067.ARW"
        try FileManager.default.copyItem(at: source.appending(path: b), to: dir.appending(path: b))
        try FileManager.default.copyItem(at: source.appending(path: a), to: dir.appending(path: c))
        return (dir, a, b, c)
    }

    /// The last choice of groups outlives launches and tests, so each test sets the state it needs.
    private func untick(_ box: XCUIElement) {
        if (box.value as? Int) == 1 { box.click() }
        XCTAssertEqual(box.value as? Int, 0)
    }

    /// The sidecar of a photo as (history labels, current settings).
    private func sidecar(_ folder: URL, _ photo: String) -> (labels: [String], current: [String: Any])? {
        guard let data = try? Data(contentsOf: folder.appending(path: photo + ".emptyroom")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let history = json["history"] as? [[String: Any]] else { return nil }
        return (history.compactMap { $0["label"] as? String }, json["current"] as? [String: Any] ?? [:])
    }

    @MainActor
    func testPasteAndPresetReachEverySelectedPhotoAndUndoRevertsAll() throws {
        let (dir, a, b, c) = try threePhotoFolder()
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-settings", #"{"Contrast2012":30,"Sharpness":40}"#], in: dir)
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))

        // Copy with the sheet, Detail unticked.
        app.typeKey("c", modifierFlags: [.command, .shift])
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.checkBoxes["copy-settings-group-detail"].waitForExistence(timeout: 5))
        untick(sheet.checkBoxes["copy-settings-group-detail"])
        sheet.buttons["sheet-primary"].click()
        XCTAssertFalse(sheet.exists)

        func thumb(_ name: String) -> XCUIElement { window.descendants(matching: .any)["thumb-\(name)"] }
        thumb(b).click()
        XCUIElement.perform(withKeyModifiers: .command) { thumb(c).click() }
        app.typeKey("v", modifierFlags: [.command, .shift])
        sleep(2)
        attach(window, "pasted-on-two")
        for photo in [b, c] {
            let s = try XCTUnwrap(sidecar(dir, photo), "\(photo) has no sidecar")
            XCTAssertEqual(s.labels.filter { $0 == "Paste Settings" }.count, 1, "\(photo): \(s.labels)")
            XCTAssertEqual(s.current["Contrast2012"] as? Double, 30)
            XCTAssertNil(s.current["Sharpness"], "\(photo) Detail was unticked: \(s.labels) \(s.current)")
        }

        app.typeKey("z", modifierFlags: .command)
        sleep(2)
        for photo in [b, c] {
            XCTAssertNil(sidecar(dir, photo)?.current["Contrast2012"], "\(photo) must be back to unedited")
        }

        // A preset click with both selected lands on both.
        window.radioButtons["Presets"].click()
        let row = window.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preset-SMAL/'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no bundled presets")
        row.click()
        XCTAssertTrue(window.staticTexts["applied-preset"].waitForExistence(timeout: 3))
        sleep(2)
        for photo in [b, c] {
            XCTAssertEqual(sidecar(dir, photo)?.labels.last?.hasPrefix("Preset:"), true, "\(photo): \(String(describing: sidecar(dir, photo)?.labels))")
        }
        _ = a
    }

    @MainActor
    func testLastChoiceIsRememberedAndOptionCommandCCopiesWithoutSheet() throws {
        let (dir, _, b, _) = try threePhotoFolder()
        let args = ["-settings", #"{"Contrast2012":30,"Sharpness":40}"#]
        var (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: args, in: dir)
        var window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        app.typeKey("c", modifierFlags: [.command, .shift])
        var sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.checkBoxes["copy-settings-group-detail"].waitForExistence(timeout: 5))
        // Tick, copy, reopen, untick, copy: the final state must not be what it started as.
        if (sheet.checkBoxes["copy-settings-group-detail"].value as? Int) == 0 { sheet.checkBoxes["copy-settings-group-detail"].click() }
        sheet.buttons["sheet-primary"].click()
        app.typeKey("c", modifierFlags: [.command, .shift])
        XCTAssertEqual(sheet.checkBoxes["copy-settings-group-detail"].value as? Int, 1, "ticked choice remembered")
        untick(sheet.checkBoxes["copy-settings-group-detail"])
        sheet.buttons["sheet-primary"].click()
        sleep(1)
        app.terminate()

        (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: args, in: dir)
        window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        app.typeKey("c", modifierFlags: [.command, .shift])
        sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.checkBoxes["copy-settings-group-detail"].waitForExistence(timeout: 5))
        XCTAssertEqual(sheet.checkBoxes["copy-settings-group-detail"].value as? Int, 0, "last choice remembered across launches")
        XCTAssertEqual(sheet.checkBoxes["copy-settings-group-light"].value as? Int, 1)
        sheet.buttons["sheet-cancel"].click()

        // ⌥⌘C copies with that choice and opens no sheet; the paste carries Light but not Detail.
        app.typeKey("c", modifierFlags: [.command, .option])
        XCTAssertFalse(window.sheets.firstMatch.exists, "⌥⌘C must not open the sheet")
        window.descendants(matching: .any)["thumb-\(b)"].click()
        app.typeKey("v", modifierFlags: [.command, .shift])
        sleep(2)
        let s = try XCTUnwrap(sidecar(dir, b))
        XCTAssertEqual(s.current["Contrast2012"] as? Double, 30)
        XCTAssertNil(s.current["Sharpness"])
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
