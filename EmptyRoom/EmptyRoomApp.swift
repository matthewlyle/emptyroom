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
    @State private var sender = SendModel()
    #if DEBUG
    @Environment(\.openWindow) private var openWindow
    #endif

    init() {
        #if DEBUG
        // `-resetLayout` starts as a fresh install would, with no saved layout choice.
        if CommandLine.arguments.contains("-resetLayout") { UserDefaults.standard.removeObject(forKey: "editorLayout") }
        #endif
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"]
            ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures"
        fixtureURL = launch.fixtureURL(in: URL(filePath: dir))
    }

    var body: some Scene {
        Window("EmptyRoom", id: "main") {
            ContentView(launch: launch, fixtureURL: fixtureURL, browser: browser, importer: importer, sender: sender)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            EditCommands()
            ExportCommands()
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") { browser.chooseFolder() }
                    .keyboardShortcut("o")
                Button("Import…") { importer.present() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Send to Server") { sender.start(browser.selectedPhotos) }
                    .disabled(browser.selection.isEmpty || sender.isSending)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { importer.settingsPresented = true }
                    .keyboardShortcut(",")
            }
            #if DEBUG
            CommandMenu("Debug") {
                Button("Design Lab") { openWindow(id: "lab") }
            }
            #endif
        }
        #if DEBUG
        Window("Design Lab", id: "lab") {
            LabView(browser: browser, sender: sender, importer: importer, launch: launch)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        #endif
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// BEH-8: asks once when an export is running; otherwise quitting never prompts.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard ExportModel.shared.isRunning else { return .terminateNow }
            let alert = NSAlert()
            alert.messageText = "An export is still running"
            alert.informativeText = "Quitting now stops it; photos not yet exported are skipped."
            alert.addButton(withTitle: "Keep Exporting")
            alert.addButton(withTitle: "Quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            ExportModel.shared.cancel()
            return .terminateNow
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? DataDirectory().create()
    }
}
