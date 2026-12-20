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
    @State private var stripPack: String?
    @AppStorage("presetStrip") private var stripOn = false
    @State private var thumbnails = PresetThumbnails()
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
            Toggle("Thumbnail strip", isOn: $stripOn)
                .toggleStyle(.switch).controlSize(.small)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("preset-strip-toggle")
            if stripOn, let pack = stripPackValue { strip(pack) }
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

    private var stripPackValue: PresetPack? {
        packs.first { $0.name == stripPack } ?? packs.first
    }

    /// What the strip renders against: the settings before an applied preset, so clicking one
    /// or moving Amount doesn't redo every thumbnail.
    private var stripBase: DevelopSettings { session.appliedPreset?.base ?? session.settings }

    private func strip(_ pack: PresetPack) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Pack", selection: Binding(get: { pack.name }, set: { stripPack = $0 })) {
                ForEach(packs) { Text($0.name).tag($0.name) }
            }
            .labelsHidden().controlSize(.small)
            .padding(.horizontal, 12)
            .accessibilityIdentifier("preset-strip-pack")
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(pack.presets) { entry in
                        StripCell(
                            entry: entry, photo: session.photo, base: stripBase, thumbnails: thumbnails,
                            applied: session.appliedPreset?.id == entry.id
                        ) {
                            guard !session.isReadOnly else { return }
                            session.applyPreset(id: entry.id, name: entry.name, settings: entry.settings)
                            preview = nil
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .frame(height: 92)
            .accessibilityIdentifier("preset-strip")
        }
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

/// One thumbnail in the strip. Only cells on screen exist (the strip is lazy), so only visible
/// ones render, and a cell scrolled away cancels its render. The render waits out a quiet
/// moment first, so a slider drag, which changes `base` every frame, starts none.
private struct StripCell: View {
    let entry: PresetEntry
    let photo: URL
    let base: DevelopSettings
    let thumbnails: PresetThumbnails
    let applied: Bool
    let action: () -> Void

    @State private var image: CGImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    }
                }
                .frame(width: 96, height: 64)
                .clipShape(.rect(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.accentColor, lineWidth: applied ? 2 : 0)
                }
                Text(entry.name).font(.caption2).lineLimit(1).frame(width: 96)
            }
        }
        .buttonStyle(.plain)
        .task(id: Key(photo: photo, base: base)) {
            image = thumbnails.cached(entry, photo: photo, base: base)
            guard image == nil else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let (entry, photo, base, thumbnails) = (entry, photo, base, thumbnails)
            let result = await Task.detached(priority: .utility) {
                thumbnails.thumbnail(entry, photo: photo, base: base)
            }.value
            if !Task.isCancelled { image = result }
        }
        .accessibilityLabel(entry.name)
        .accessibilityIdentifier("preset-strip-\(entry.id)")
        .accessibilityAddTraits(applied ? .isSelected : [])
    }

    private struct Key: Equatable {
        let photo: URL
        let base: DevelopSettings
    }
}
