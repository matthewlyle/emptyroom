import EmptyRoomKit
import SwiftUI

struct FilmstripView: View {
    let browser: BrowserModel
    let sender: SendModel
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(browser.photos) { photo in
                        ThumbnailCell(browser: browser, sender: sender, photo: photo)
                            .id(photo.url)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .onChange(of: browser.selectedPhoto) { _, url in
                if let url { proxy.scrollTo(url) }
            }
        }
        .frame(height: 96)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onChange(of: browser.photos.first?.url) { focused = true }
        .onKeyPress(.leftArrow, phases: [.down, .repeat]) { press in
            browser.move(-1, extending: press.modifiers.contains(.shift)); return .handled
        }
        .onKeyPress(.rightArrow, phases: [.down, .repeat]) { press in
            browser.move(1, extending: press.modifiers.contains(.shift)); return .handled
        }
        .accessibilityIdentifier("filmstrip")
    }
}

private struct ThumbnailCell: View {
    let browser: BrowserModel
    let sender: SendModel
    let photo: Photo
    @State private var image: CGImage?

    var body: some View {
        let selected = browser.selection.contains(photo.url)
        ZStack {
            Color.white.opacity(0.06)
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            }
        }
        .frame(width: 112, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .padding(4)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.accentColor, lineWidth: selected ? 2 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let mods = NSEvent.modifierFlags
            if mods.contains(.shift) { browser.extend(to: photo.url) }
            else if mods.contains(.command) { browser.toggle(photo.url) }
            else { browser.select(photo.url) }
        }
        .contextMenu {
            Button("Send to Server") {
                // Right-clicking outside the selection acts on that photo alone, as in Finder.
                if !browser.selection.contains(photo.url) { browser.select(photo.url) }
                sender.start(browser.selectedPhotos)
            }
            .disabled(sender.isSending)
        }
        .task(id: photo.url) { image = await browser.thumbnail(for: photo.url) }
        .accessibilityElement()
        .accessibilityLabel(photo.url.lastPathComponent)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("thumb-\(photo.url.lastPathComponent)")
    }
}
