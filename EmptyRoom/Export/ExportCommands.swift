import SwiftUI

/// File > Export… (⌘E): disabled with no photo open.
struct ExportCommands: Commands {
    @FocusedValue(\.showExport) private var showExport

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Export…") { showExport?.wrappedValue = true }
                .keyboardShortcut("e")
                .disabled(showExport == nil)
        }
    }
}
