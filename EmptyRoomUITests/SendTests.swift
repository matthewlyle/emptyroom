import XCTest

final class SendTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func tempDir() throws -> URL {
        let dir = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-send-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func files(_ dir: URL) -> [String] {
        ((try? FileManager.default.subpathsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".ARW") }
    }

    @MainActor
    func testSendMovesTheSelectedPhotoToTheLibrary() throws {
        let library = try tempDir()
        let (app, folder) = try launchApp(fixture: "ILCE-7M2", arguments: ["-library", library.path],
                                          dataDirectory: try tempDir())
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 10))
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Send to Server"].click()
        let summary = app.staticTexts["send-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 20))
        XCTAssertTrue((summary.value as? String ?? "").hasPrefix("Sent 1 of 1"), "\(String(describing: summary.value))")
        sleep(1)
        let a = XCTAttachment(screenshot: (app.sheets.firstMatch.exists ? app.sheets.firstMatch : window).screenshot())
        a.name = "send-sheet"; a.lifetime = .keepAlways; add(a)
        XCTAssertEqual(files(folder), [])
        let sent = files(library)
        XCTAssertEqual(sent.count, 1)
        XCTAssertTrue(sent[0].range(of: #"^\d{4}/\d{4}-\d{2}-\d{2}/ILCE"#, options: .regularExpression) != nil, sent[0])
    }

    @MainActor
    func testUnmountedLibraryShowsAnErrorAndKeepsThePhoto() throws {
        let missing = "/Volumes/emptyroom-not-mounted-\(UUID().uuidString)"
        let (app, folder) = try launchApp(fixture: "ILCE-7M2", arguments: ["-library", missing],
                                          dataDirectory: try tempDir())
        XCTAssertTrue(app.windows["EmptyRoom"].descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 10))
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Send to Server"].click()
        let summary = app.staticTexts["send-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue((summary.value as? String ?? "").contains("mounted"), "\(String(describing: summary.value))")
        XCTAssertEqual(files(folder).count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing))
    }
}
