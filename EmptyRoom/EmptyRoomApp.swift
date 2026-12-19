import AppKit
import EmptyRoomKit
import SwiftUI

@main
struct EmptyRoomApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private let launch = LaunchState(arguments: CommandLine.arguments)
    private let fixtureURL: URL?

    init() {
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        fixtureURL = launch.fixtureURL(in: URL(filePath: dir))
    }

    var body: some Scene {
        Window("EmptyRoom", id: "main") {
            ContentView(launch: launch, fixtureURL: fixtureURL)
                .preferredColorScheme(.dark)
        }
        .commands { EditCommands() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? DataDirectory().create()
    }
}
