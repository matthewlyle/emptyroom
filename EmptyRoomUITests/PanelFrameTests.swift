import XCTest

/// The histogram and Adjustments panels keep their frames while sliders are touched (#47).
final class PanelFrameTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testPanelsKeepFramesWhileSlidersMove() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2")
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let adjustments = window.descendants(matching: .any)["adjustments-panel"]
        let histogram = window.descendants(matching: .any)["histogram-panel"]
        XCTAssertTrue(adjustments.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(histogram.waitForExistence(timeout: 10))
        sleep(2)
        // Open White Balance and Light only: short enough that the panel could hug its content.
        for (id, open) in [("whiteBalance", true), ("light", true), ("presence", false), ("lut", false), ("effects", false)] {
            let header = window.buttons["section-\(id)"]
            if header.label.hasSuffix("collapsed") == open { header.click() }
        }
        sleep(1)
        let before = XCTAttachment(screenshot: window.screenshot()); before.name = "before"; before.lifetime = .keepAlways; add(before)
        let adjustmentsFrame = adjustments.frame, histogramFrame = histogram.frame

        let rowKeys = ["Temperature", "Exposure2012", "Contrast2012"]
        let rowFrames = rowKeys.map { (window.sliders["slider-\($0)"].frame, window.textFields["value-\($0)"].frame) }

        for key in ["Temperature", "Tint", "Exposure2012", "Contrast2012", "Highlights2012", "Shadows2012", "Whites2012",
                    "Blacks2012", "Texture", "Clarity2012", "Dehaze", "Vibrance", "Saturation"] {
            let slider = window.sliders["slider-\(key)"]
            guard slider.exists else { continue }
            for position in [0.1, 0.9] {
                let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                let to = slider.coordinate(withNormalizedOffset: CGVector(dx: position, dy: 0.5))
                from.press(forDuration: 0.1, thenDragTo: to)
                XCTAssertEqual(adjustments.frame, adjustmentsFrame, "adjustments moved after \(key) → \(position)")
                XCTAssertEqual(histogram.frame, histogramFrame, "histogram moved after \(key) → \(position)")
                for (k, frames) in zip(rowKeys, rowFrames) where window.sliders["slider-\(k)"].exists {
                    XCTAssertEqual(window.sliders["slider-\(k)"].frame, frames.0, "track of \(k) moved after \(key) → \(position)")
                    XCTAssertEqual(window.textFields["value-\(k)"].frame, frames.1, "value of \(k) moved after \(key) → \(position)")
                }
            }
        }

        // Focusing a row's value field (click, Tab) must not reflow the rows either.
        let checkRows = { (what: String) in
            for (k, frames) in zip(rowKeys, rowFrames) where window.sliders["slider-\(k)"].exists {
                XCTAssertEqual(window.sliders["slider-\(k)"].frame, frames.0, "track of \(k) moved after \(what)")
                XCTAssertEqual(window.textFields["value-\(k)"].frame, frames.1, "value of \(k) moved after \(what)")
            }
            XCTAssertEqual(adjustments.frame, adjustmentsFrame, "adjustments moved after \(what)")
        }
        window.sliders["slider-Exposure2012"].click()
        sleep(1); checkRows("click on Exposure track")
        window.textFields["value-Exposure2012"].click()
        sleep(1); checkRows("click on Exposure value")
        for _ in 0..<4 { window.typeKey(.tab, modifierFlags: []); sleep(1); checkRows("Tab") }

        let mode = window.segmentedControls["white-balance-mode"]
        for label in ["As Shot", "Custom", "As Shot"] where mode.buttons[label].exists {
            mode.buttons[label].click()
            sleep(1)
            XCTAssertEqual(adjustments.frame, adjustmentsFrame, "adjustments moved on \(label)")
            XCTAssertEqual(histogram.frame, histogramFrame, "histogram moved on \(label)")
        }
        let after = XCTAttachment(screenshot: window.screenshot()); after.name = "after"; after.lifetime = .keepAlways; add(after)
        app.terminate()
    }
}
