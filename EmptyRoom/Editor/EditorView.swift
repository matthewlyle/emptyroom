import EmptyRoomKit
import SwiftUI

/// The photo at `url`, fitted to the window; nil shows nothing open.
struct EditorView: View {
    let url: URL?
    var settings: DevelopSettings = .default

    var body: some View {
        PhotoView(url: url, settings: settings)
            .accessibilityIdentifier("editor-photo")
    }
}
