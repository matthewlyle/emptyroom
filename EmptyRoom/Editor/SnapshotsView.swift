import EmptyRoomKit
import SwiftUI

/// Named states of the photo: save the current one, click one to apply it (which is a history
/// step). Self-contained: a layout hosts it and positions it.
struct SnapshotsView: View {
    let session: EditSession
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Snapshot name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                    .accessibilityIdentifier("snapshot-name")
                Button("Add", action: add)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || session.isReadOnly)
                    .accessibilityIdentifier("snapshot-add")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(session.sidecar.snapshots) { snapshot in
                        Button {
                            session.applySnapshot(snapshot.id)
                        } label: {
                            HStack {
                                Text(snapshot.name).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(snapshot.date, format: .dateTime.hour().minute())
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.isReadOnly)
                        .contextMenu {
                            Button("Delete", role: .destructive) { session.removeSnapshot(snapshot.id) }
                        }
                        .accessibilityIdentifier("snapshot-\(snapshot.name)")
                    }
                }
            }
            .frame(maxHeight: 200)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 240)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("snapshots-panel")
    }

    private func add() {
        session.addSnapshot(name: name)
        name = ""
    }
}
