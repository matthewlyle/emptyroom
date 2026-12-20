import EmptyRoomKit
import SwiftUI

extension FocusedValues {
    @Entry var editSession: EditSession?
    @Entry var panelsHidden: Binding<Bool>?
    @Entry var compareModel: CompareModel?
    @Entry var showExport: Binding<Bool>?
}

/// Edit > Undo / Redo (⌘Z, ⇧⌘Z) for the open photo's history.
struct EditCommands: Commands {
    @FocusedValue(\.editSession) private var session
    @FocusedValue(\.settingsTransfer) private var transfer
    @FocusedValue(\.panelsHidden) private var panelsHidden
    @FocusedValue(\.editorLayout) private var layout
    @FocusedValue(\.cropModel) private var crop
    @FocusedValue(\.compareModel) private var compare

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { if let session { transfer?.undo(session) ?? session.undo() } }
                .keyboardShortcut("z")
                .disabled(!(session?.canUndo ?? false))
            Button("Redo") { if let session { transfer?.redo(session) ?? session.redo() } }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(session?.canRedo ?? false))
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Settings…") { transfer?.showingCopySheet = true }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(session == nil || transfer == nil)
            Button("Copy Settings") { if let session { transfer?.copyWithLastGroups(session) } }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(session == nil || transfer == nil)
            Button("Paste Settings") { if let session { transfer?.paste(into: session) } }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(session == nil || session?.isReadOnly == true || transfer?.copied == nil)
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
            Button("Before/After Split, Vertical") { compare?.showSplit(.vertical) }
                .disabled(compare == nil)
            Button("Before/After Split, Horizontal") { compare?.showSplit(.horizontal) }
                .disabled(compare == nil)
            Button("Hide Before/After Split") { compare?.split = nil }
                .disabled(compare?.split == nil)
            Divider()
            Button(panelsHidden?.wrappedValue == true ? "Show Panels" : "Hide Panels") {
                panelsHidden?.wrappedValue.toggle()
            }
            .keyboardShortcut(.tab, modifiers: [])
            .disabled(panelsHidden == nil)
            Picker("Layout", selection: layout ?? .constant(.canvas)) {
                ForEach(EditorLayout.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .disabled(layout == nil)
        }
    }
}
