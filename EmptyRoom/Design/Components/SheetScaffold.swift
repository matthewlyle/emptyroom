import SwiftUI

/// DESIGN.md §4.6: title top-leading, content, then a reason line and Cancel (⎋) + primary (⏎)
/// bottom-trailing. The primary is disabled, never hidden, until `reason` is nil.
struct SheetScaffold<Content: View>: View {
    let title: String
    var width: CGFloat = 420
    let primary: String
    /// Why the primary is disabled; nil when it can run.
    var reason: String?
    var showsCancel = true
    let onPrimary: () -> Void
    let onCancel: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text(title).font(.headline)
            content
            VStack(alignment: .trailing, spacing: Spacing.s) {
                if let reason {
                    Text(reason).font(.caption).secondaryText()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("sheet-reason")
                }
                HStack(spacing: Spacing.s) {
                    Spacer()
                    if showsCancel {
                        Button("Cancel", action: onCancel)
                            .buttonStyle(.bordered)
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("sheet-cancel")
                    }
                    Button(primary, action: onPrimary)
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(reason != nil)
                        .accessibilityIdentifier("sheet-primary")
                }
                .font(.callout.weight(.medium))
            }
        }
        .padding(Spacing.xl)
        .frame(width: width)
    }
}

#Preview("Enabled") {
    SheetScaffold(title: "Import", primary: "Import", onPrimary: {}, onCancel: {}) { Text("Content") }
}

#Preview("Disabled") {
    SheetScaffold(title: "Import", primary: "Import", reason: "Choose at least one photo.", onPrimary: {}, onCancel: {}) {
        Text("Content")
    }
}
