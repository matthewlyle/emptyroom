import EmptyRoomKit
import SwiftUI

/// The photo at `url`, fitted to the window; nil shows nothing open.
struct EditorView: View {
    let url: URL?
    var settings: DevelopSettings = .default
    var compare: CompareMode = .off
    /// Sets one setting from a drag of the targeted-adjustment tool.
    var onTargetedChange: (String, Double) -> Void = { _, _ in }
    @Environment(TargetedAdjustment.self) private var targeted

    var body: some View {
        PhotoView(url: url, settings: settings, targeted: targeted, compare: compare, onTargetedChange: onTargetedChange)
            .accessibilityIdentifier("editor-photo")
    }
}
