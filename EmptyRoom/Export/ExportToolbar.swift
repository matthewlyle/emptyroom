import SwiftUI

/// The Export button, as the toolbar capsule's content, and, while a batch runs or has just finished, its progress and Cancel.
struct ExportToolbar: View {
    let model: ExportModel
    let canExport: Bool
    let onExport: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let p = model.progress {
                if p.finished {
                    Text(summary(p)).font(.caption)
                        .foregroundStyle(p.failures.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                        .accessibilityIdentifier("export-result")
                    Button("Dismiss") { model.dismissResult() }.buttonStyle(.plain)
                } else {
                    ProgressView(value: Double(p.done), total: Double(p.total))
                        .frame(width: 120)
                        .accessibilityLabel("Export progress")
                        .accessibilityValue("\(p.done) of \(p.total)")
                    Text("\(p.done) of \(p.total)").font(.caption).monospacedDigit().secondaryText()
                        .accessibilityIdentifier("export-progress")
                    Button("Cancel") { model.cancel() }.buttonStyle(.plain).accessibilityIdentifier("export-cancel")
                }
            }
            ToolbarButton(symbol: "square.and.arrow.up", label: "Export", shortcut: "⌘E", action: onExport)
                .disabled(!canExport)
                .accessibilityIdentifier("toolbar-export")
        }
        .font(.callout.weight(.medium))
    }

    private func summary(_ p: ExportModel.Progress) -> String {
        if !p.failures.isEmpty { return "Couldn't export \(p.failures.joined(separator: ", "))" }
        let n = p.done
        let noun = "photo\(n == 1 ? "" : "s")"
        return p.cancelled ? "Cancelled after \(n) \(noun)" : "Exported \(n) \(noun)"
    }
}
