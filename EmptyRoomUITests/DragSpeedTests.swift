import XCTest

/// Drag speed of the editor's real slider (issue #129): the app runs one 5 s drag of the row with
/// `-dragBench <setting>`, writes drag-bench-<setting>.txt to the data directory and quits.
/// Run with `Tools/mac-probe.sh <n> DragSpeedTests`.
final class DragSpeedTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testDragSpeed() throws {
        let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-dragBench", "exposure"])
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "the run quits when done")
    }

    /// The same run on Detail sliders, which re-decode the raw and render a draft while dragged.
    @MainActor
    func testDetailDragSpeed() throws {
        for key in ["sharpening", "noiseLuminance"] {
            let (app, _) = try launchApp(fixture: "ILCE-7M2", arguments: ["-dragBench", key])
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "the run quits when done")
        }
    }
}
