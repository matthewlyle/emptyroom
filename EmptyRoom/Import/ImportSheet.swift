import EmptyRoomKit
import SwiftUI

struct ImportSheet: View {
    let model: ImportModel
    private let columns = [GridItem(.adaptive(minimum: 112), spacing: Spacing.s)]

    var body: some View {
        SheetScaffold(
            title: "Import", primary: model.selection.isEmpty ? "Import" : "Import \(model.selection.count)",
            reason: model.reason,
            onPrimary: model.runImport, onCancel: { model.isPresented = false }
        ) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if model.cards.isEmpty {
                    Text("No card or camera found. Insert a card and it opens here.")
                        .font(.callout).secondaryText()
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityIdentifier("import-empty")
                } else {
                    Picker("From", selection: Binding(get: { model.card }, set: { model.card = $0 })) {
                        ForEach(model.cards) { Text($0.name).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("import-card")
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: Spacing.s) {
                            ForEach(model.photos) { ImportCell(model: model, photo: $0) }
                        }
                        .padding(Spacing.xs)
                    }
                    .frame(height: 280)
                    .accessibilityIdentifier("import-grid")
                }
                Text("Into \(model.inbox.path)").font(.caption).secondaryText().lineLimit(1).truncationMode(.middle)
                    .accessibilityIdentifier("import-inbox")
                if let summary = model.summary {
                    Text(summary).font(.caption).accessibilityIdentifier("import-summary")
                }
            }
        }
    }
}

private struct ImportCell: View {
    let model: ImportModel
    let photo: CardPhoto
    @State private var image: CGImage?

    var body: some View {
        let done = model.isImported(photo)
        let selected = model.selection.contains(photo.url)
        Button { model.toggle(photo) } label: {
            VStack(spacing: Spacing.xs) {
                ZStack(alignment: .topTrailing) {
                    Color.black
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                    if done {
                        Text("Imported").font(.caption).padding(Spacing.xs)
                            .background(.black.opacity(0.6), in: Capsule()).padding(Spacing.xs)
                    }
                }
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .opacity(done ? 0.4 : 1)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(selected ? 1 : 0), lineWidth: 2))
                Text(photo.url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.url.lastPathComponent + (done ? ", already imported" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("import-cell-\(photo.url.lastPathComponent)")
        .task { image = await model.thumbnail(for: photo.url) }
    }
}

struct SettingsSheet: View {
    let model: ImportModel
    let send: SendModel

    var body: some View {
        SheetScaffold(
            title: "Settings", width: 560, primary: "Done", showsCancel: false,
            onPrimary: { model.settingsPresented = false }, onCancel: { model.settingsPresented = false }
        ) {
            Form {
                LabeledContent("Inbox") {
                    HStack(spacing: Spacing.s) {
                        Text(model.inbox.path).font(.callout).lineLimit(1).truncationMode(.middle)
                            .accessibilityIdentifier("settings-inbox")
                        Button("Choose…", action: model.chooseInbox).buttonStyle(.bordered)
                    }
                }
                LabeledContent("Server Library") {
                    HStack(spacing: Spacing.s) {
                        Text(send.library?.path ?? "Not set").font(.callout).lineLimit(1).truncationMode(.middle)
                            .accessibilityIdentifier("settings-library")
                        Button("Choose…", action: send.chooseLibrary).buttonStyle(.bordered)
                            .accessibilityIdentifier("settings-library-choose")
                    }
                }
                LabeledContent("LUT folder") {
                    HStack(spacing: Spacing.s) {
                        Text(model.lutFolder.path).font(.callout).lineLimit(1).truncationMode(.middle)
                            .accessibilityIdentifier("settings-lut-folder")
                        Button("Choose…", action: model.chooseLUTFolder).buttonStyle(.bordered)
                            .accessibilityIdentifier("settings-lut-choose")
                    }
                }
            }
            .formStyle(.grouped)
        }
    }
}
