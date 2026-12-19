import AppKit
import EmptyRoomKit
import SwiftUI

@main
struct EmptyRoomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private let launch = LaunchState(arguments: CommandLine.arguments)
    private let fixtureURL: URL?
    @State private var browser = BrowserModel()
    @State private var importer = ImportModel()

    init() {
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        fixtureURL = launch.fixtureURL(in: URL(filePath: dir))
    }

    var body: some Scene {
        Window("EmptyRoom", id: "main") {
            ContentView(launch: launch, fixtureURL: fixtureURL, browser: browser, importer: importer)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            EditCommands()
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") { browser.chooseFolder() }
                    .keyboardShortcut("o")
                Button("Import…") { importer.present() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { importer.settingsPresented = true }
                    .keyboardShortcut(",")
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
