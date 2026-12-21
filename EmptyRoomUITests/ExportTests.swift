import XCTest

final class ExportTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testExportSheetWritesJPEGAndAsksAboutExistingFiles() throws {
        let albums = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-albums-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: albums.appending(path: "Existing"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: albums) }
        let (app, folder) = try launchApp(fixture: "ILCE-7M2", arguments: ["-albums", albums.path])
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        sleep(2)

        app.typeKey("e", modifierFlags: .command)
        let album = app.textFields["export-album"]
        XCTAssertTrue(album.waitForExistence(timeout: 5), app.debugDescription)
        let sheet = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        sheet.name = "export-sheet"
        sheet.lifetime = .keepAlways
        add(sheet)
        XCTAssertTrue(app.staticTexts["export-folder"].exists)
        XCTAssertTrue(app.sheets.firstMatch.popUpButtons["export-color-space"].exists)
        album.typeText("Trip")
        app.sheets.firstMatch.buttons["Export"].click()
        XCTAssertTrue(window.staticTexts["export-result"].waitForExistence(timeout: 60))
        XCTAssertEqual(window.staticTexts["export-result"].value as? String, "Exported 1 photo")
        attach(window, "export-toolbar")
        let name = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .first { $0.hasSuffix(".ARW") })
        let jpeg = albums.appending(path: "Trip/\((name as NSString).deletingPathExtension).jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: jpeg.path))

        // Exporting again asks what to do about the file that is there.
        window.buttons["Dismiss"].click()
        app.typeKey("e", modifierFlags: .command)
        XCTAssertTrue(app.sheets.firstMatch.textFields["export-album"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.sheets.firstMatch.textFields["export-album"].value as? String, "Trip", "last album is remembered")
        app.sheets.firstMatch.buttons["Export"].click()
        let keepBoth = app.sheets.firstMatch.buttons["Keep Both"].firstMatch
        XCTAssertTrue(keepBoth.waitForExistence(timeout: 5), app.debugDescription)
        attach(app.sheets.firstMatch, "export-conflict")
        keepBoth.click()
        XCTAssertTrue(window.staticTexts["export-result"].waitForExistence(timeout: 60))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: albums.appending(path: "Trip/\((name as NSString).deletingPathExtension) 2.jpg").path))
        app.terminate()
    }

    @MainActor
    func attach(_ element: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: element.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
