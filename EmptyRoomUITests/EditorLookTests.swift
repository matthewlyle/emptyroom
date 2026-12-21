import XCTest

/// Looks at the editor's panels over a bright and a dark photo: at rest, with changed values, with
/// a section header hovered, and with a section switched off. Screenshots only; run via the Mac probe.
final class EditorLookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testPanelsOverBrightAndDarkPhotos() throws {
        for (fixture, name, changed) in [
            ("DSC0009", "bright", #"{"exposure": 0.5, "contrast": -30}"#),
            ("ILCE-7M2", "dark", #"{"exposure": -3.0, "contrast": -30}"#),
        ] {
            for (state, settings) in [("rest", nil), ("changed", changed)] {
                var args: [String] = []
                if let settings { args = ["-settings", settings] }
                let (app, _) = try launchApp(fixture: fixture, arguments: args)
                let window = app.windows["EmptyRoom"]
                openRail(window, "light")
                sleep(2)
                shot(window, "\(name)-\(state)")
                if state == "changed" {
                    openRail(window, "effects")
                    window.staticTexts["section-presence"].hover()
                    sleep(1)
                    shot(window, "\(name)-header-hover")
                    let toggle = window.descendants(matching: .any)["Presence on"]
                    window.staticTexts["section-presence"].hover()
                    if toggle.exists { toggle.click() }
                    openRail(window, "light")
                    window.staticTexts["section-light"].hover()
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
