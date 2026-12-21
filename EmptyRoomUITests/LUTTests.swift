import XCTest

final class LUTTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testChooseLUTSetsOpacityAndHistory() throws {
        let data = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-lut-\(UUID().uuidString)")
        let luts = data.appending(path: "LUTs")
        try FileManager.default.createDirectory(at: luts, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: data) }
        let cube = (0..<2).flatMap { b in (0..<2).flatMap { g in (0..<2).map { r in "\(1 - Double(r)) \(Double(g)) \(Double(b))" } } }
        try (["LUT_3D_SIZE 2"] + cube).joined(separator: "\n").write(to: luts.appending(path: "Invert Red.cube"), atomically: true, encoding: .utf8)

        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-ApplePersistenceIgnoreState", "YES"], dataDirectory: data)
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        let row = window.buttons["lut-Invert Red.cube"]
        if !row.exists { window.buttons["section-lut"].click() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        window.descendants(matching: .any)["adjustments-panel"].scroll(byDeltaX: 0, deltaY: -1500)
        sleep(1)
        row.hover()
        sleep(1)
        attach(window, "lut-hover")
        row.click()
        let input = window.popUpButtons["lut-input"]
        if input.waitForExistence(timeout: 3) {
            input.click()
            sleep(1)
            attach(window, "lut-input-menu")
            app.menuItems["Sony S-Log3 / S-Gamut3.Cine"].click()
            sleep(1)
            XCTAssertEqual(input.value as? String, "Sony S-Log3 / S-Gamut3.Cine")
        }
        attach(window, "lut-chosen")
        let opacity = window.textFields["value-lutOpacity"]
        XCTAssertTrue(opacity.waitForExistence(timeout: 3))
        XCTAssertEqual(opacity.value as? String, "100")
        opacity.click()
        opacity.typeKey("a", modifierFlags: .command)
        opacity.typeText("60\r")
        sleep(1)
        attach(window, "lut-60")
        window.radioButtons["History"].click()
        XCTAssertEqual(window.buttons["history-step-1"].label.contains("LUT: Invert Red"), true, window.buttons["history-step-1"].label)
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
