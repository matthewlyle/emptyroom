import EmptyRoomKit
import SwiftUI

/// Lightroom's Copy Settings: which groups of this photo's settings to copy. Crop is off until ticked.
struct CopySettingsSheet: View {
    let settings: DevelopSettings
    let onCopy: (Set<String>) -> Void
    let onCancel: () -> Void

    @State private var groups: Set<String>

    init(settings: DevelopSettings, initial: Set<String>, onCopy: @escaping (Set<String>) -> Void, onCancel: @escaping () -> Void) {
        self.settings = settings
        self.onCopy = onCopy
        self.onCancel = onCancel
        _groups = State(initialValue: initial)
    }

    var body: some View {
        SheetScaffold(
            title: "Copy Settings", primary: "Copy",
            reason: groups.isEmpty ? "Choose at least one group" : nil,
            onPrimary: { onCopy(groups) }, onCancel: onCancel
        ) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack {
                    Text("Copy").font(.caption).secondaryText()
                    Spacer()
                    Button("All") { groups = Set(AdjustmentGroups.all.map(\.id)) }
                    Button("None") { groups = [] }
                }
                .buttonStyle(.link).font(.caption)
                ForEach(AdjustmentGroups.all, id: \.id) { group in
                    let count = PresetGroups.filter(settings, groups: [group.id]).values.count
                    Toggle(isOn: Binding(
                        get: { groups.contains(group.id) },
                        set: { if $0 { groups.insert(group.id) } else { groups.remove(group.id) } })
                    ) {
                        HStack {
                            Text(group.title)
                            Spacer()
                            Text(count == 0 ? "nothing set" : "\(count) set").font(.caption).secondaryText()
                        }
                    }
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("copy-settings-group-\(group.id)")
                }
            }
        }
    }
}
