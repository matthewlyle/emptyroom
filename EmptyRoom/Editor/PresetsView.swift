import EmptyRoomKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The bundled preset packs: collapsible, searchable. Hover previews on the photo, click applies.
struct PresetsView: View {
    let session: EditSession
    /// What the photo shows instead of the session's settings while a row is hovered; never in history.
    @Binding var preview: DevelopSettings?

    @State private var bundled: [PresetPack] = []
    @State private var user: [PresetEntry] = []
    @State private var saving = false
    @State private var importPlan: UserPresets.ImportPlan?
    @State private var renaming: PresetEntry?
    @State private var newName = ""
    @State private var deleted: UserPresets.Deleted?
    @State private var problem: String?
    @State private var dropTargeted = false
    @State private var loaded = false
    @State private var query = ""
    @State private var collapsed: Set<String> = []
    @State private var hovered: String?
    @State private var stripPack: String?
    @AppStorage("presetStrip") private var stripOn = false
    @State private var thumbnails = PresetThumbnails()
    @FocusState private var searching: Bool

    private let store = UserPresets(folder: DataDirectory().presets)

    private var packs: [PresetPack] {
        (user.isEmpty ? [] : [PresetPack(name: UserPresets.packName, presets: user)]) + bundled
    }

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
            HStack(spacing: 6) {
                TextField("Search presets", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searching)
                    .accessibilityIdentifier("preset-search")
                Menu {
                    Button("Save Preset…") { saving = true }
                        .disabled(session.isReadOnly)
                    Button("Import Presets…") { chooseFiles() }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Save or import presets")
                .accessibilityLabel("Add preset")
                .accessibilityIdentifier("preset-add")
            }
            .padding(.horizontal, 12)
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
        .overlay(alignment: .bottom) { undoBar }
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2).padding(4).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            beginImport(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .task {
            guard !loaded else { return }
            user = store.load()
            if let folder = PresetLibrary.bundledFolder() {
                bundled = await Task.detached { PresetLibrary.load(from: folder) }.value
            }
            loaded = true
        }
        .sheet(isPresented: $saving) {
            SavePresetSheet(settings: session.settings, existingNames: user.map(\.name), onSave: save, onCancel: { saving = false })
        }
        .alert(duplicateTitle, isPresented: Binding(get: { importPlan?.duplicates.isEmpty == false }, set: { if !$0 { importPlan = nil } })) {
            Button("Replace") { finishImport(.replace) }
            Button("Keep Both") { finishImport(.keepBoth) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Replace the existing presets, or keep both? Presets with a new name are imported either way.")
        }
        .alert("Rename Preset", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { rename() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Presets", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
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
                    Text(packs.isEmpty ? "No presets yet" : "No matches")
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
        .contextMenu {
            if entry.id.hasPrefix(UserPresets.packName + "/") {
                Button("Rename…") { newName = entry.name; renaming = entry }
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.url(for: entry)]) }
                Divider()
                Button("Delete", role: .destructive) { delete(entry) }
            }
        }
        .accessibilityIdentifier("preset-\(entry.id)")
        .accessibilityAddTraits(applied ? .isSelected : [])
    }

    // MARK: User presets

    private var duplicateTitle: String {
        let names = importPlan?.duplicates.map(\.preset.name) ?? []
        return names.count == 1 ? "“\(names[0])” already exists" : "\(names.count) presets already exist"
    }

    @ViewBuilder private var undoBar: some View {
        if let deleted {
            HStack {
                Text("Deleted “\(deleted.name)”").font(.caption).lineLimit(1)
                Spacer()
                Button("Undo") { undoDelete() }.buttonStyle(.link).font(.caption)
                    .accessibilityIdentifier("preset-undo-delete")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: .rect(cornerRadius: 10))
            .padding(8)
            .task(id: deleted) {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { self.deleted = nil }
            }
        }
    }

    private func save(name: String, groups: Set<String>) {
        saving = false
        do {
            try store.save(name: name, settings: session.settings, groups: groups)
            user = store.load()
            query = ""
            collapsed.remove(UserPresets.packName)
        } catch { problem = "Couldn’t save the preset: \(error.localizedDescription)" }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Import Presets"
        panel.message = "Choose Lightroom .xmp or .lrtemplate presets, or folders of them."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = ["xmp", "lrtemplate"].compactMap { UTType(filenameExtension: $0) } + [.folder]
        if panel.runModal() == .OK { beginImport(panel.urls) }
    }

    private func beginImport(_ urls: [URL]) {
        let plan = store.plan(importing: urls)
        if plan.fresh.isEmpty, plan.duplicates.isEmpty {
            problem = "No Lightroom presets found in what you chose."
            return
        }
        if plan.duplicates.isEmpty { importPlan = plan; finishImport(.keepBoth) } else { importPlan = plan }
    }

    private func finishImport(_ resolution: UserPresets.Resolution) {
        guard let plan = importPlan else { return }
        importPlan = nil
        do {
            try store.commit(plan, duplicates: resolution)
            user = store.load()
            query = ""
            collapsed.remove(UserPresets.packName)
        } catch { problem = "Couldn’t import: \(error.localizedDescription)" }
        if !plan.failed.isEmpty, problem == nil {
            problem = "\(plan.failed.count) file(s) weren’t readable presets and were skipped."
        }
    }

    private func rename() {
        guard let entry = renaming else { return }
        renaming = nil
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != entry.name else { return }
        if user.contains(where: { $0.id != entry.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            problem = "A user preset named “\(name)” already exists."
            return
        }
        do { try store.rename(entry, to: name); user = store.load() } catch { problem = "Couldn’t rename: \(error.localizedDescription)" }
    }

    private func delete(_ entry: PresetEntry) {
        do {
            deleted = try store.delete(entry)
            user = store.load()
            clearPreview()
        } catch { problem = "Couldn’t delete: \(error.localizedDescription)" }
    }

    private func undoDelete() {
        guard let d = deleted else { return }
        deleted = nil
        do { try store.restore(d); user = store.load() } catch { problem = "Couldn’t restore: \(error.localizedDescription)" }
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
