import XCTest

final class ImportTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A folder shaped like a card (`DCIM/100MSDCF`) with two raws, and an empty Inbox.
    private func makeCard() throws -> (card: URL, inbox: URL) {
        let source = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-card-\(UUID().uuidString)")
        let shots = root.appending(path: "CARD/DCIM/100MSDCF")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for name in ["ILCE-7M2__DSC1066.ARW", "ILCE-7M2__DSC1067.ARW"] {
            try FileManager.default.copyItem(
                at: source.appending(path: "ILCE-7M2__DSC1066.ARW"), to: shots.appending(path: name))
        }
        let inbox = root.appending(path: "Inbox")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return (root.appending(path: "CARD"), inbox)
    }

    private func inboxFiles(_ inbox: URL) -> [String] {
        ((try? FileManager.default.subpathsOfDirectory(atPath: inbox.path)) ?? []).filter { $0.hasSuffix(".ARW") }.sorted()
    }

    @MainActor
    func testImportCopiesSelectedPhotosThenMarksThemImported() throws {
        let (card, inbox) = try makeCard()
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-card", card.path, "-inbox", inbox.path, "-panel", "import"],
                                  dataDirectory: inbox.deletingLastPathComponent().appending(path: "data"))
        let window = app.windows["EmptyRoom"]
        let cell = app.descendants(matching: .any)["import-cell-ILCE-7M2__DSC1066.ARW"]
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        sleep(1)
        shot(app.sheets.firstMatch.exists ? app.sheets.firstMatch : window, "import-sheet")

        // Everything starts unchecked and Import is disabled; check only the first photo.
        let primary = app.buttons["sheet-primary"]
        XCTAssertFalse(primary.isEnabled)
        cell.click()
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label == 'Import 1'"), evaluatedWith: primary)], timeout: 5) == .completed,
                      "label is \(primary.label)")
        primary.click()
        XCTAssertTrue(waitGone(cell))
        XCTAssertEqual(inboxFiles(inbox).map { ($0 as NSString).lastPathComponent }, ["ILCE-7M2__DSC1066.ARW"])
        XCTAssertTrue(inboxFiles(inbox)[0].range(of: #"^\d{4}-\d{2}-\d{2}/"#, options: .regularExpression) != nil)
        // The imported day opens in the filmstrip.
        XCTAssertTrue(window.descendants(matching: .any)["filmstrip"].waitForExistence(timeout: 10))

        // Reopen: the first is marked and not selectable, the second is still importable.
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Import…"].click()
        let again = app.descendants(matching: .any)["import-cell-ILCE-7M2__DSC1066.ARW"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        XCTAssertTrue(again.label.hasSuffix("already imported"))
        sleep(1)
        shot(app.sheets.firstMatch.exists ? app.sheets.firstMatch : window, "import-sheet-after")
        app.buttons["sheet-cancel"].click()
    }

    @MainActor
    private func waitGone(_ element: XCUIElement) -> Bool {
        let e = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [e], timeout: 5) == .completed
    }

    @MainActor
    private func shot(_ window: XCUIElement, _ name: String) {
        let a = XCTAttachment(screenshot: window.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
