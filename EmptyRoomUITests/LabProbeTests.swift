import XCTest

/// The Debug Design Lab (issue #82): drives its layouts and ⌘K, and shoots each look. Run with
/// `Tools/mac-probe.sh <n> LabProbeTests`; the Lab is a prototype, so there is no accessibility audit.
final class LabProbeTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func lab(_ extra: [String] = []) throws -> (app: XCUIApplication, window: XCUIElement) {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-panel", "lab"] + extra)
        let window = app.windows["Design Lab"]
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        XCTAssertTrue(window.descendants(matching: .any)["lab-switcher"].waitForExistence(timeout: 10))
        return (app, window)
    }

    private func element(_ window: XCUIElement, _ id: String) -> XCUIElement { window.descendants(matching: .any)[id] }

    private func code(_ window: XCUIElement) -> String { element(window, "lab-code").value as? String ?? element(window, "lab-code").label }

    private func shot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testLayoutsAndSliders() throws {
        let (app, window) = try lab()
        sleep(3)

        window.radioButtons["L1 Rail + pinned"].click()
        window.radioButtons["S2 Bar"].click()
        XCTAssertTrue(code(window).hasPrefix("L1 · S2"), code(window))
        let panel = element(window, "lab-panel-light")
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "L1 keeps a section open")
        let rail = element(window, "lab-rail-light")
        XCTAssertLessThanOrEqual(rail.frame.maxX - panel.frame.minX, 290, "rail and section are at most 290 pt wide")
        sleep(2)
        shot(window, "lab-l1-s2")

        window.radioButtons["S1 Line"].click()
        sleep(1)
        shot(window, "lab-l1-s1")
        window.radioButtons["S0 Today"].click()
        sleep(1)
        shot(window, "lab-l1-s0")

        window.radioButtons["L2 Rail + flyout"].click()
        XCTAssertTrue(waitGone(panel), "L2 shows only the rail at rest after closing")
        sleep(1)
        shot(window, "lab-l2-rest")
        element(window, "lab-rail-effects").click()
        XCTAssertTrue(element(window, "lab-panel-effects").waitForExistence(timeout: 5))
        element(window, "lab-rail-effects").click()
        XCTAssertTrue(waitGone(element(window, "lab-panel-effects")), "clicking the icon again closes it")
        element(window, "lab-rail-color").click()
        XCTAssertTrue(element(window, "lab-panel-color").waitForExistence(timeout: 5))
        window.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitGone(element(window, "lab-panel-color")), "⎋ closes it")

        element(window, "lab-rail-history").click()
        XCTAssertTrue(element(window, "lab-panel-history").waitForExistence(timeout: 5))
        sleep(1)
        shot(window, "lab-l2-history")
        app.terminate()
    }

    @MainActor
    func testJumpAndRails() throws {
        let (app, window) = try lab()
        window.radioButtons["L2 Rail + flyout"].click()
        window.radioButtons["S2 Bar"].click()
        window.typeKey("k", modifierFlags: .command)
        let field = element(window, "lab-jump-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("vig")
        sleep(1)
        shot(window, "lab-jump")
        field.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(element(window, "lab-panel-effects").waitForExistence(timeout: 5), "⏎ opens the Vignette section")
        sleep(1)
        shot(window, "lab-jump-opened")

        // History and Snapshots in their own rail on the left, or in the right one.
        let left = element(window, "lab-rail-history")
        XCTAssertLessThan(left.frame.midX, window.frame.midX)
        toggle(window, "Panels in right rail").click()
        XCTAssertGreaterThan(element(window, "lab-rail-history").frame.midX, window.frame.midX)
        XCTAssertTrue(code(window).contains("1rail"))
        sleep(1)
        shot(window, "lab-one-rail")
        toggle(window, "Panels in right rail").click()
        app.terminate()
    }

    @MainActor
    func testFilmstrips() throws {
        let (app, window) = try lab()
        window.popUpButtons.firstMatch.click()
        app.menuItems["Filmstrip 56"].click()
        sleep(2)
        shot(window, "lab-filmstrip-56")
        window.popUpButtons.firstMatch.click()
        app.menuItems["Filmstrip hidden"].click()
        sleep(1)
        shot(window, "lab-filmstrip-hidden")
        XCTAssertTrue(code(window).contains("Fauto"))
        window.popUpButtons.firstMatch.click()
        app.menuItems["Filmstrip 96"].click()
        app.terminate()
    }

    /// `-labBench S0|S1|S2`: the app runs one 5 s drag, writes lab-bench-<style>.txt to the data
    /// directory and quits.
    @MainActor
    func testDragSpeed() throws {
        for style in ["S0", "S1", "S2"] {
            let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-panel", "lab", "-labBench", style])
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "the run quits when done")
        }
    }

    /// The drag at HDR 100: the photo is rendered as extended half-float and tone-mapped on draw.
    @MainActor
    func testDragSpeedHDR() throws {
        let (app, _) = try launchApp(
            fixture: "ILCE-7M2",
            arguments: ["-ApplePersistenceIgnoreState", "YES", "-panel", "lab", "-labBench", "S0", "-settings", #"{"hdr": 100}"#])
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "the run quits when done")
    }

    /// The same run on Detail sliders, which re-decode the raw and render a draft while dragged.
    @MainActor
    func testDetailDragSpeed() throws {
        for key in ["sharpening", "noiseLuminance"] {
            let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-panel", "lab", "-labBench", "S2", "-labBenchKey", key])
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "the run quits when done")
        }
    }

    /// The slider's pointer and trackpad input: relative drag never jumps, a sideways swipe changes it,
    /// an up-down swipe doesn't, double-click resets and a typed value is taken.
    @MainActor
    func testSliderInput() throws {
        let (app, window) = try lab()
        window.radioButtons["L1 Rail + pinned"].click()
        window.radioButtons["S2 Bar"].click()
        let row = element(window, "lab-slider-exposure")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        func value() -> String { row.value as? String ?? "" }
        XCTAssertEqual(value(), "0.00")

        // A press far from the center that doesn't move changes nothing.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).click()
        XCTAssertEqual(value(), "0.00", "a click on the bar never jumps the value")

        // Relative drag: from the middle of the bar, 40 pt to the left moves down from 0, not to an absolute position.
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.click(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -40, dy: 0)))
        let dragged = Double(value()) ?? 0
        XCTAssertLessThan(dragged, 0, "dragging left lowers it from where it was")
        XCTAssertGreaterThan(dragged, -2.5, "and by the distance dragged, not to where the pointer is")

        row.doubleClick()
        XCTAssertEqual(value(), "0.00", "double-click resets")

        row.scroll(byDeltaX: -60, deltaY: 0)
        let swiped = Double(value()) ?? 0
        XCTAssertNotEqual(swiped, 0, "a sideways swipe changes it")
        row.scroll(byDeltaX: 0, deltaY: 40)
        XCTAssertEqual(Double(value()) ?? 0, swiped, accuracy: 0.0001, "an up-down swipe leaves it alone")

        // Scrub: dragging on the number changes it.
        row.doubleClick()
        XCTAssertEqual(value(), "0.00")
        let number = row.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5))
        number.click(forDuration: 0.1, thenDragTo: number.withOffset(CGVector(dx: 30, dy: 0)))
        XCTAssertGreaterThan(Double(value()) ?? 0, 0, "dragging the number changes the value")

        // Typing a value works.
        number.click()
        row.typeText("1.5\r")
        XCTAssertEqual(value(), "1.50")

        shot(window, "lab-slider-input")
        app.terminate()
    }

    private func toggle(_ window: XCUIElement, _ title: String) -> XCUIElement {
        window.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", title, title)).firstMatch
    }

    private func waitGone(_ element: XCUIElement) -> Bool {
        XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)], timeout: 5) == .completed
    }
}
