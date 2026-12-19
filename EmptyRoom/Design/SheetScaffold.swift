import SwiftUI

/// The shared sheet layout (DESIGN.md §4.6): `title` top-leading, content, an optional reason line
/// while the primary is disabled, then Cancel (⎋) and the primary (⏎) bottom-trailing.
struct SheetScaffold<Content: View>: View {
    let title: String
    let primary: String
    var width: CGFloat = 420
    /// Why the primary is disabled; nil when the form is valid.
    var invalidReason: String?
    let onCancel: () -> Void
    let onPrimary: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content
            if let invalidReason {
                Text(invalidReason).font(.caption).secondaryText()
                    .accessibilityIdentifier("sheet-reason")
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button(primary, action: onPrimary)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(invalidReason != nil)
            }
            .font(.callout.weight(.medium))
        }
        .padding(20)
        .frame(width: width)
    }
}
