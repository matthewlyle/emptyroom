import EmptyRoomKit
import SwiftUI

extension FocusedValues {
    @Entry var editSession: EditSession?
}

/// Edit > Undo / Redo (⌘Z, ⇧⌘Z) for the open photo's history.
struct EditCommands: Commands {
    @FocusedValue(\.editSession) private var session

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { session?.undo() }
                .keyboardShortcut("z")
                .disabled(!(session?.canUndo ?? false))
            Button("Redo") { session?.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(session?.canRedo ?? false))
        }
    }
}
