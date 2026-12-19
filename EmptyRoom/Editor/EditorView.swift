import EmptyRoomKit
import SwiftUI

/// The photo at `url`, fitted to the window; nil shows nothing open.
struct EditorView: View {
    let url: URL?
    var settings: DevelopSettings = .default
    /// Sets one setting from a drag of the targeted-adjustment tool.
    var onTargetedChange: (String, Double) -> Void = { _, _ in }
    @Environment(TargetedAdjustment.self) private var targeted
    @Environment(ClippingModel.self) private var clipping

    var body: some View {
        PhotoView(url: url, settings: settings, targeted: targeted, clipping: clipping, onTargetedChange: onTargetedChange)
            .accessibilityIdentifier("editor-photo")
    }
}
