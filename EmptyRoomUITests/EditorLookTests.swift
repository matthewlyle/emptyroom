import XCTest

/// Looks at the editor's panels over a bright and a dark photo: at rest, with changed values, with
/// a section header hovered, and with a section switched off. Screenshots only; run via the Mac probe.
final class EditorLookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testPanelsOverBrightAndDarkPhotos() throws {
        for (fixture, name, changed) in [
            ("DSC0009", "bright", #"{"Exposure2012": 0.5, "Contrast2012": -30}"#),
            ("ILCE-7M2", "dark", #"{"Exposure2012": -3.0, "Contrast2012": -30}"#),
        ] {
            for (state, settings) in [("rest", nil), ("changed", changed)] {
                var args: [String] = []
                if let settings { args = ["-settings", settings] }
                let (app, _) = try launchApp(fixture: fixture, arguments: args)
                let window = app.windows["EmptyRoom"]
                XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
                sleep(2)
                shot(window, "\(name)-\(state)")
                if state == "changed" {
                    window.buttons["Presence, expanded"].hover()
                    sleep(1)
                    shot(window, "\(name)-header-hover")
                    let toggle = window.descendants(matching: .any)["Presence on"]
                    window.buttons["Presence, expanded"].hover()
                    if toggle.exists { toggle.click() }
                    window.buttons["Light, expanded"].hover()
                    sleep(1)
                    shot(window, "\(name)-presence-off")
                }
                app.terminate()
            }
        }
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
