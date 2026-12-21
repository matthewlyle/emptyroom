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
        app.launchArguments = ["-fixture", fixture] + arguments
        app.launch()
        return (app, dir)
    }
}
