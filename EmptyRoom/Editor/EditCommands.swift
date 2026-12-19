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
    @FocusedValue(\.cropModel) private var crop

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { session?.undo() }
                .keyboardShortcut("z")
                .disabled(!(session?.canUndo ?? false))
            Button("Redo") { session?.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(session?.canRedo ?? false))
        }
        CommandMenu("Crop") {
            Button(crop?.isActive == true ? "Close Crop Tool" : "Crop") {
                if let crop, let session { crop.toggle(session) }
            }
            .disabled(crop == nil || session == nil || session?.isReadOnly == true)
            Button("Rotate Left") { if let crop, let session { crop.quick(session, label: "Rotate Left") { $0.rotateLeft() } } }
                .keyboardShortcut("[")
                .disabled(crop == nil || session == nil || session?.isReadOnly == true)
            Button("Rotate Right") { if let crop, let session { crop.quick(session, label: "Rotate Right") { $0.rotateRight() } } }
                .keyboardShortcut("]")
                .disabled(crop == nil || session == nil || session?.isReadOnly == true)
            Button("Flip Horizontal") { if let crop, let session { crop.quick(session, label: "Flip Horizontal") { $0.flipHorizontally() } } }
                .disabled(crop == nil || session == nil || session?.isReadOnly == true)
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
