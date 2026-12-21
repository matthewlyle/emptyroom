import AppKit
import EmptyRoomKit
import SwiftUI
import UniformTypeIdentifiers

/// The LUT section's body: the LUT folder's files. Hover previews one on the photo, click chooses
/// it (click the chosen one again to remove it), and files are added by the menu or by dropping
/// them here. The opacity slider below it is the group's own.
struct LUTPicker: View {
    @Binding var settings: DevelopSettings
    @Binding var preview: DevelopSettings?
    let folder: URL

    @State private var names: [String] = []
    @State private var hovered: String?
    @State private var problem: String?
    @State private var dropTargeted = false

    private var chosen: String? { settings.string(LUTGroup.file) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(names.isEmpty ? "No LUTs in the LUT folder" : "\(names.count) in the LUT folder")
                    .font(.caption).secondaryText()
                Spacer()
                Menu {
                    Button("Add LUTs…", action: chooseFiles)
                    Button("Reveal LUT Folder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Add .cube LUTs")
                    .accessibilityLabel("Add LUT")
                    .accessibilityIdentifier("lut-add")
            }
            if let chosen {
                HStack {
                    Text("Input").font(.caption).secondaryText()
                    Spacer()
                    Picker("Input", selection: Binding(
                        get: { LUTInput(settings: settings) },
                        set: { input in
                            var next = settings
                            next.values[LUTInput.settingsKey] = .string(input.rawValue)
                            settings = next
                            LUTLibrary.shared.remember(input, for: chosen)
                        })) {
                        ForEach(LUTInput.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("The color space this LUT was made for")
                    .accessibilityIdentifier("lut-input")
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(names, id: \.self, content: row) }
            }
            .frame(height: names.isEmpty ? 0 : min(CGFloat(names.count) * 26, 130))
            .onHover { if !$0 { clearPreview() } }
            .accessibilityIdentifier("lut-list")
        }
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .task(id: folder) { names = LUTLibrary.shared.names() }
        .onDisappear { clearPreview() }
        .alert("LUTs", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lut-picker")
    }

    private func row(_ name: String) -> some View {
        let selected = chosen == name
        return Button {
            var next = settings
            next.values[LUTGroup.file] = selected ? nil : .string(name)
            next.values[LUTInput.settingsKey] = selected ? nil : .string(LUTLibrary.shared.input(for: name).rawValue)
            settings = next
            clearPreview()
        } label: {
            HStack {
                Text(LUTLibrary.displayName(name)).font(.callout).lineLimit(1)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovered == name ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hovered = name
                var shown = settings
                shown.values[LUTGroup.file] = .string(name)
                shown.values[LUTInput.settingsKey] = .string(LUTLibrary.shared.input(for: name).rawValue)
                preview = shown
            } else if hovered == name {
                clearPreview()
            }
        }
        .accessibilityIdentifier("lut-\(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func clearPreview() {
        hovered = nil
        preview = nil
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Add LUTs"
        panel.message = "Choose .cube LUT files, or folders of them."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [UTType(filenameExtension: "cube")].compactMap { $0 } + [.folder]
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ urls: [URL]) {
        let result = LUTLibrary.shared.add(urls)
        names = LUTLibrary.shared.names()
        if !result.failed.isEmpty {
            problem = result.failed.map { $0.file.isEmpty ? $0.reason : "\($0.file): \($0.reason)" }.joined(separator: "\n")
        } else if result.added.isEmpty {
            problem = "No .cube files found in what you chose."
        }
    }
}
