import EmptyRoomKit
import SwiftUI

extension FocusedValues {
    @Entry var editSession: EditSession?
    @Entry var panelsHidden: Binding<Bool>?
    @Entry var showExport: Binding<Bool>?
}

/// Edit > Undo / Redo (⌘Z, ⇧⌘Z) for the open photo's history.
struct EditCommands: Commands {
    @FocusedValue(\.editSession) private var session
    @FocusedValue(\.panelsHidden) private var panelsHidden

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { session?.undo() }
                .keyboardShortcut("z")
                .disabled(!(session?.canUndo ?? false))
            Button("Redo") { session?.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(session?.canRedo ?? false))
        }
        CommandGroup(before: .sidebar) {
            Button(panelsHidden?.wrappedValue == true ? "Show Panels" : "Hide Panels") {
                panelsHidden?.wrappedValue.toggle()
            }
            .keyboardShortcut(.tab, modifiers: [])
            .disabled(panelsHidden == nil)
        }
    }
}
