import XCTest

final class EditorTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testShowsEachFixtureAndZooms() {
        for fixture in ["ILCE-7M3", "DSC-RX100M3"] {
            let app = XCUIApplication()
            let env = ProcessInfo.processInfo.environment
            for key in ["EMPTYROOM_DATA_DIR", "EMPTYROOM_FIXTURES_DIR"] {
                if let value = env[key] { app.launchEnvironment[key] = value }
            }
            app.launchArguments = ["-fixture", fixture]
            app.launch()
            let window = app.windows["EmptyRoom"]
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            XCTAssertTrue(window.images["editor-photo"].waitForExistence(timeout: 10))
            sleep(3) // let the render land
            attach(window, "\(fixture)-fit")
            window.typeKey("z", modifierFlags: [])
            sleep(3)
            attach(window, "\(fixture)-1to1")
            window.typeKey("+", modifierFlags: .command)
            window.typeKey("-", modifierFlags: .command)
            app.terminate()
        }
    }

    @MainActor
    func attach(_ window: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
