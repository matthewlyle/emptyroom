import AppKit
import EmptyRoomKit
import SwiftUI

@main
struct EmptyRoomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private let launch = LaunchState(arguments: CommandLine.arguments)
    private let fixtureURL: URL?
    @State private var browser = BrowserModel()

    init() {
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        fixtureURL = launch.fixtureURL(in: URL(filePath: dir))
    }

    var body: some Scene {
        Window("EmptyRoom", id: "main") {
            ContentView(launch: launch, fixtureURL: fixtureURL, browser: browser)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            EditCommands()
            ExportCommands()
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") { browser.chooseFolder() }
                    .keyboardShortcut("o")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? DataDirectory().create()
    }
}
