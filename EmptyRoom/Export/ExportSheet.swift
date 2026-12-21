import AppKit
import EmptyRoomKit
import SwiftUI

/// The Export sheet (⌘E): folder, album, quality, long edge, color space. Writes JPEGs named like the raws.
struct ExportSheet: View {
    let photos: [URL]
    let model: ExportModel
    let dismiss: () -> Void

    @State private var prefs: ExportPreferences
    @State private var edgeChoice: EdgeChoice
    @State private var customEdge: Int
    @State private var albums: [String] = []
    @State private var plan: ExportPlan?
    @FocusState private var albumFocused: Bool

    enum EdgeChoice: Hashable { case original, p4096, p2048, custom }

    init(photos: [URL], model: ExportModel, dismiss: @escaping () -> Void) {
        self.photos = photos
        self.model = model
        self.dismiss = dismiss
        let prefs = model.preferences
        _prefs = State(initialValue: prefs)
        switch prefs.options.longEdge {
        case .original: _edgeChoice = State(initialValue: .original); _customEdge = State(initialValue: 3000)
        case .pixels(4096): _edgeChoice = State(initialValue: .p4096); _customEdge = State(initialValue: 3000)
        case .pixels(2048): _edgeChoice = State(initialValue: .p2048); _customEdge = State(initialValue: 3000)
        case .pixels(let n): _edgeChoice = State(initialValue: .custom); _customEdge = State(initialValue: n)
        }
    }

    private var longEdge: LongEdge {
        switch edgeChoice {
        case .original: .original
        case .p4096: .pixels(4096)
        case .p2048: .pixels(2048)
        case .custom: .pixels(customEdge)
        }
    }

    private var invalidReason: String? {
        if photos.isEmpty { return "Select at least one photo." }
        if edgeChoice == .custom && !(16...20000).contains(customEdge) { return "Long edge must be 16 to 20000 pixels." }
        if model.isRunning { return "Another export is still running." }
        let name = prefs.album
        if name.contains("/") || name.hasPrefix(".") { return "The album name can't contain “/” or start with a dot." }
        return nil
    }

    private var usingAlbumsFolder: Bool { prefs.customFolder == nil }

    var body: some View {
        SheetScaffold(
            title: photos.count == 1 ? "Export 1 photo" : "Export \(photos.count) photos",
            primary: "Export", reason: invalidReason, onPrimary: export, onCancel: dismiss
        ) {
            Form {
                LabeledContent("Folder") {
                    HStack(spacing: 6) {
                        Text(prefs.baseFolder.abbreviatingHome)
                            .lineLimit(1).truncationMode(.middle).secondaryText()
                            .accessibilityIdentifier("export-folder")
                        Button("Choose…", action: chooseFolder)
                        if !usingAlbumsFolder {
                            Button("Albums") { prefs.customFolder = nil }
                                .help("Back to the Albums folder from Settings")
                        }
                    }
                }
                LabeledContent("Album") {
                    HStack(spacing: 6) {
                        TextField("Album", text: $prefs.album, prompt: Text("No subfolder"))
                            .labelsHidden().multilineTextAlignment(.trailing)
                            .focused($albumFocused)
                            .accessibilityIdentifier("export-album")
                        Menu {
                            ForEach(albums, id: \.self) { name in Button(name) { prefs.album = name } }
                        } label: { Image(systemName: "chevron.up.chevron.down") }
                            .menuIndicator(.hidden).fixedSize()
                            .disabled(albums.isEmpty)
                            .accessibilityLabel("Existing albums")
                    }
                }
                LabeledContent("Quality") {
                    HStack {
                        Slider(value: Binding(get: { Double(prefs.options.quality) },
                                              set: { prefs.options.quality = Int($0) }), in: 1...100)
                            .accessibilityIdentifier("export-quality")
                        Text("\(prefs.options.quality)").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
                LabeledContent("Long edge") {
                    HStack(spacing: 6) {
                        if edgeChoice == .custom {
                            TextField("px", value: $customEdge, format: .number.grouping(.never))
                                .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                                .accessibilityIdentifier("export-custom-edge")
                        }
                        Picker("Long edge", selection: $edgeChoice) {
                            Text("Original").tag(EdgeChoice.original)
                            Text("4096 px").tag(EdgeChoice.p4096)
                            Text("2048 px").tag(EdgeChoice.p2048)
                            Text("Custom").tag(EdgeChoice.custom)
                        }
                        .labelsHidden().fixedSize()
                        .accessibilityIdentifier("export-long-edge")
                    }
                }
                LabeledContent("Color space") {
                    Picker("Color space", selection: $prefs.options.colorSpace) {
                        ForEach(OutputGamut.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .accessibilityIdentifier("export-color-space")
                }
                LabeledContent("Format") { Text("JPEG").secondaryText() }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .frame(height: 306)
        }
        .onAppear { albumFocused = true; refreshAlbums() }
        .onChange(of: prefs.customFolder) { refreshAlbums() }
        .alert(
            plan?.conflicts.count == 1 ? "1 file already exists" : "\(plan?.conflicts.count ?? 0) files already exist",
            isPresented: Binding(get: { plan != nil }, set: { if !$0 { plan = nil } }), presenting: plan
        ) { plan in
            Button("Replace") { run(plan, .replace) }
            Button("Skip") { run(plan, .skip) }
            Button("Keep Both") { run(plan, .keepBoth) }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(plan.conflicts.prefix(3).map(\.destination.lastPathComponent).joined(separator: ", ")
                + (plan.conflicts.count > 3 ? " and more" : "") + " in the destination folder.")
        }
    }

    private func refreshAlbums() { albums = ExportPlan.albums(in: prefs.baseFolder) }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = prefs.baseFolder
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.customFolder = url.path
    }

    private func export() {
        prefs.options.longEdge = longEdge
        prefs.album = prefs.album.trimmingCharacters(in: .whitespaces)
        let plan = ExportPlan(photos: photos, base: prefs.baseFolder, album: prefs.album)
        if plan.conflicts.isEmpty { run(plan, .replace) } else { self.plan = plan }
    }

    private func run(_ plan: ExportPlan, _ policy: ConflictPolicy) {
        model.remember(prefs)
        model.start(plan.resolved(policy), options: prefs.options)
        dismiss()
    }
}

private extension URL {
    var abbreviatingHome: String { (path as NSString).abbreviatingWithTildeInPath }
}
