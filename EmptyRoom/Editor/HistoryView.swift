import EmptyRoomKit
import SwiftUI

/// The photo's history steps, newest first. Click a step to show that state; editing from there
/// drops the steps after it. Self-contained: a layout hosts it and positions it.
struct HistoryView: View {
    let session: EditSession

    var body: some View {
        let steps = Array(session.sidecar.history.enumerated())
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(steps.reversed(), id: \.element.id) { index, step in
                    Button {
                        session.jump(to: index)
                    } label: {
                        HStack {
                            Text(step.label).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(step.date, format: .dateTime.hour().minute())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(index == session.sidecar.cursor ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
                        .foregroundStyle(index > session.sidecar.cursor ? .secondary : .primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isReadOnly)
                    .accessibilityIdentifier("history-step-\(index)")
                    .accessibilityAddTraits(index == session.sidecar.cursor ? .isSelected : [])
                }
            }
            .padding(8)
        }
        .frame(width: 240)
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-panel")
    }
}
