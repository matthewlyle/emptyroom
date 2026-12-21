import XCTest

extension XCTestCase {
    /// Launches the app on a throwaway copy of a fixture, so sidecars the app writes next to the raw
    /// never land in the shared fixtures folder. The copy is deleted when the test ends: the runner's
    /// sandbox temp folder is never cleaned, and each copy holds a full raw.
    @MainActor
    func launchApp(fixture: String, arguments: [String] = [], in existing: URL? = nil, dataDirectory: URL? = nil) throws -> (app: XCUIApplication, folder: URL) {
        let env = ProcessInfo.processInfo.environment
        let source = URL(filePath: env["EMPTYROOM_FIXTURES_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
        let names = try FileManager.default.contentsOfDirectory(atPath: source.path).sorted()
        let name = try XCTUnwrap(names.first { $0.localizedCaseInsensitiveContains(fixture) && !$0.hasSuffix(".emptyroom") })
        let dir = existing ?? URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-ui-\(UUID().uuidString)")
        if existing == nil {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
            try FileManager.default.copyItem(at: source.appending(path: name), to: dir.appending(path: name))
        }

        let app = XCUIApplication()
        if let dataDirectory { app.launchEnvironment["EMPTYROOM_DATA_DIR"] = dataDirectory.path }
        else if let value = env["EMPTYROOM_DATA_DIR"] { app.launchEnvironment["EMPTYROOM_DATA_DIR"] = value }
        app.launchEnvironment["EMPTYROOM_FIXTURES_DIR"] = dir.path
        // A restored Design Lab window would cover the editor.
        app.launchArguments = ["-fixture", fixture, "-ApplePersistenceIgnoreState", "YES"] + arguments
        app.launch()
        return (app, dir)
    }
}

/// Opens a rail's flyout (`rail-<id>`: `light`, `color`, `effects`, `detail`, `lut` on the right;
/// `presets`, `history`, `snapshots` on the left) and waits for its content, a no-op when it is open.
@MainActor
func openRail(_ window: XCUIElement, _ id: String) {
    let content = id == "history" ? "history-panel" : id == "snapshots" ? "snapshots-panel" : id == "presets" ? "presets-panel" : "adjustments-panel"
    let panel = window.descendants(matching: .any)[content]
    let button = window.buttons["rail-\(id)"]
    _ = button.waitForExistence(timeout: 10)
    if !panel.exists || !isOpen(button) { button.click() }
    _ = panel.waitForExistence(timeout: 10)
}

@MainActor
private func isOpen(_ button: XCUIElement) -> Bool { button.isSelected }
