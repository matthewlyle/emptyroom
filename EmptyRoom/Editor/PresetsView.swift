import EmptyRoomKit
import SwiftUI

/// The bundled preset packs: collapsible, searchable. Hover previews on the photo, click applies.
struct PresetsView: View {
    let session: EditSession
    /// What the photo shows instead of the session's settings while a row is hovered; never in history.
    @Binding var preview: DevelopSettings?

    @State private var packs: [PresetPack] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var collapsed: Set<String> = []
    @State private var hovered: String?
    @FocusState private var searching: Bool

    private static let amount = AdjustmentParameter("PresetAmount", "Amount", range: 0...150, defaultValue: 100)

    private var shown: [PresetPack] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return packs }
        return packs.compactMap { pack in
            let hits = pack.presets.filter { $0.name.localizedCaseInsensitiveContains(q) }
            return hits.isEmpty ? nil : PresetPack(name: pack.name, presets: hits)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            TextField("Search presets", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
                .padding(.horizontal, 12)
                .accessibilityIdentifier("preset-search")
            Button("") { searching = true }
                .keyboardShortcut("f", modifiers: .command)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            if let applied = session.appliedPreset {
                VStack(alignment: .leading, spacing: 2) {
                    Text(applied.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .accessibilityIdentifier("applied-preset")
                    SliderRow(
                        parameter: Self.amount, value: applied.amount * 100, defaultValue: 100, isSet: applied.amount != 1,
                        onChange: { session.setPresetAmount($0 / 100) }, onReset: { session.setPresetAmount(1) })
                }
                .padding(.horizontal, 12)
            }
            list
        }
        .task {
            guard !loaded else { return }
            loaded = true
            guard let folder = PresetLibrary.bundledFolder() else { return }
            packs = await Task.detached { PresetLibrary.load(from: folder) }.value
        }
        .onDisappear { preview = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("presets-panel")
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(shown) { pack in
                    let open = !query.isEmpty || !collapsed.contains(pack.name)
                    Section {
                        if open { ForEach(pack.presets) { row($0) } }
                    } header: {
                        Button {
                            if collapsed.contains(pack.name) { collapsed.remove(pack.name) } else { collapsed.insert(pack.name) }
                        } label: {
                            HStack {
                                Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2).frame(width: 10)
                                Text(pack.name).font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(pack.presets.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(.regularMaterial)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("preset-pack-\(pack.name)")
                        .accessibilityValue(open ? "expanded" : "collapsed")
                    }
                }
                if loaded, shown.isEmpty {
                    Text(packs.isEmpty ? "No presets bundled" : "No matches")
                        .font(.caption).foregroundStyle(.secondary).padding(12)
                }
            }
            .padding(.horizontal, 8)
        }
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, _ in clearPreview() }
        .onHover { if !$0 { clearPreview() } }
    }

    private func row(_ entry: PresetEntry) -> some View {
        let applied = session.appliedPreset?.id == entry.id
        return Button {
            session.applyPreset(id: entry.id, name: entry.name, settings: entry.settings)
            preview = nil
        } label: {
            HStack {
                Text(entry.name).lineLimit(1)
                Spacer(minLength: 8)
                if applied { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovered == entry.id ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.isReadOnly)
        .onHover { inside in
            if inside {
                hovered = entry.id
                guard !session.isReadOnly else { return }
                preview = PresetBlend.apply(entry.settings, to: session.settings, amount: 1)
            } else if hovered == entry.id {
                clearPreview()
            }
        }
        .accessibilityIdentifier("preset-\(entry.id)")
        .accessibilityAddTraits(applied ? .isSelected : [])
    }

    private func clearPreview() {
        hovered = nil
        preview = nil
    }
}
