import XCTest

final class SidecarNoticeTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A format 1 sidecar with a parametric key opens with the dropped-settings notice at the top
    /// of the right panel, and the controls stay enabled.
    @MainActor
    func testDroppedSettingsNoticeSitsInTheRightPanel() throws {
        let (first, dir) = try launchApp(fixture: "ILCE-7M2")
        XCTAssertTrue(first.windows["EmptyRoom"].waitForExistence(timeout: 10))
        first.terminate()
        let raw = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: dir.path).first { !$0.hasSuffix(".emptyroom") })
        let step = #"{"id":"00000000-0000-0000-0000-000000000001","label":"Original","date":"2026-01-01T00:00:00Z","settings":{}}"#
        let json = #"{"format":1,"current":{"Exposure2012":0.5,"ParametricShadows":20},"history":[\#(step)],"cursor":0}"#
        try Data(json.utf8).write(to: dir.appending(path: raw + ".emptyroom"))

        let (app, _) = try launchApp(fixture: "ILCE-7M2", in: dir)
        let lab = app.windows["Design Lab"]  // a restored Design Lab window would cover the editor
        if lab.waitForExistence(timeout: 3) { lab.buttons[XCUIIdentifierCloseWindow].click() }
        let window = app.windows["EmptyRoom"]
        let notice = window.descendants(matching: .any)["sidecar-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        let panel = window.descendants(matching: .any)["adjustments-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertLessThan(notice.frame.maxY, panel.frame.minY + 1)
        XCTAssertGreaterThan(notice.frame.minX, window.frame.midX)
        XCTAssertTrue(window.textFields["value-exposure"].isEnabled)
        XCTAssertEqual(window.textFields["value-exposure"].value as? String, "0.50", "notice \(notice.frame) panel \(panel.frame) window \(window.frame)")
        sleep(2)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "dropped-notice"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
