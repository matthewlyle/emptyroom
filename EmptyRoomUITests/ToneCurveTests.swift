import XCTest

final class ToneCurveTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Adds and removes curve points on the RGB and Red curves.
    /// Dragging points is covered by `PointCurve` unit tests: the UI test runner can't synthesize
    /// mouse drags here.
    @MainActor
    func testCurvePointsAddAndRemove() throws {
        let (app, _) = try launchApp(fixture: "DSC0009")
        let window = app.windows["EmptyRoom"]
        openRail(window, "light")
        let plot = window.descendants(matching: .any)["tone-curve-plot"]
        XCTAssertTrue(plot.waitForExistence(timeout: 5))
        XCTAssertTrue(plot.label.hasSuffix(", 2 points"), plot.label)
        sleep(2)
        shot(window, "curve-rest")

        func at(_ x: Double, _ y: Double) -> XCUICoordinate {
            plot.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 1 - y))
        }
        at(0.25, 0.15).click()
        at(0.75, 0.85).click()
        XCTAssertTrue(plot.label.hasSuffix(", 4 points"), plot.label)
        sleep(1)
        shot(window, "curve-s")

        window.radioButtons["Red"].click()
        at(0.5, 0.65).click()
        XCTAssertEqual(plot.label, "Red curve, 3 points")
        sleep(1)
        shot(window, "curve-red")

        at(0.5, 0.65).doubleClick()
        XCTAssertEqual(plot.label, "Red curve, 2 points")
        window.radioButtons["RGB"].click()
        XCTAssertEqual(plot.label, "RGB curve, 4 points")

        app.terminate()
    }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
