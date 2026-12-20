import EmptyRoomKit
import SwiftUI

/// The photo's history steps, newest first. Click a step to show that state; editing from there
/// drops the steps after it. Self-contained: the left panel hosts it.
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
                            Circle().fill(Color.accentColor).frame(width: 4, height: 4)
                                .opacity(index == session.sidecar.cursor ? 1 : 0)
                            Text(step.label).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(step.date, format: .dateTime.hour().minute())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(index == session.sidecar.cursor ? AnyShapeStyle(Color.accentColor)
                            : index > session.sidecar.cursor ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isReadOnly)
                    .accessibilityIdentifier("history-step-\(index)")
                    .accessibilityAddTraits(index == session.sidecar.cursor ? .isSelected : [])
                }
                // The shown step's notes (what an import left out) sit under the list, not in its 28 pt rows.
                if let notes = session.sidecar.history[session.sidecar.cursor].info {
                    Divider().padding(.vertical, 4)
                    ForEach(notes, id: \.self) { note in
                        Text(note).font(.caption).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .accessibilityIdentifier("history-notes")
                }
            }
            .padding(8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-panel")
    }
}
