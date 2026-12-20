import EmptyRoomKit
import SwiftUI

/// Lightroom's New Preset: a name and which groups of settings the preset holds. Crop is off by default.
struct SavePresetSheet: View {
    let settings: DevelopSettings
    let existingNames: [String]
    let onSave: (_ name: String, _ groups: Set<String>) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var groups = PresetGroups.defaultSelection

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private var reason: String? {
        if trimmed.isEmpty { return "Enter a name" }
        if groups.isEmpty { return "Choose at least one group" }
        if existingNames.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return "A user preset named “\(trimmed)” exists and will be replaced"
        }
        return nil
    }

    var body: some View {
        SheetScaffold(
            title: "Save Preset", primary: "Save",
            reason: trimmed.isEmpty || groups.isEmpty ? reason : nil,
            onPrimary: { onSave(trimmed, groups) }, onCancel: onCancel
        ) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                TextField("Preset name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("save-preset-name")
                HStack {
                    Text("Include").font(.caption).secondaryText()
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
                    .accessibilityIdentifier("save-preset-group-\(group.id)")
                }
                if reason != nil, !(trimmed.isEmpty || groups.isEmpty) {
                    Text(reason!).font(.caption).secondaryText()
                }
            }
        }
    }
}
