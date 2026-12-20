import SwiftUI

/// Progress and result of Send to Server. Cancel stops after the photo in flight.
struct SendSheet: View {
    let model: SendModel

    var body: some View {
        SheetScaffold(
            title: "Send to Server", width: 420,
            primary: "Done", reason: model.isSending ? "Sending \(min(model.done + 1, model.total)) of \(model.total)…" : nil,
            showsCancel: model.isSending, onPrimary: model.dismiss,
            onCancel: { model.isSending ? model.cancel() : model.dismiss() }
        ) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if model.isSending {
                    ProgressView(value: Double(model.done), total: Double(max(model.total, 1)))
                        .accessibilityIdentifier("send-progress")
                }
                if let summary = model.summary {
                    Text(summary).font(.callout).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("send-summary")
                }
            }
        }
    }
}
