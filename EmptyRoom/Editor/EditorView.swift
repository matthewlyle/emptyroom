import EmptyRoomKit
import SwiftUI

/// The photo at `url`, fitted to the window; nil shows nothing open.
struct EditorView: View {
    let url: URL?
    var settings: DevelopSettings = .default
    var compare: CompareMode = .off
    /// Sets one setting from a drag of the targeted-adjustment tool.
    var onTargetedChange: (String, Double) -> Void = { _, _ in }
    /// Sets white balance from a click on the photo, at a point in photo pixels.
    var onPickWhiteBalance: (CGPoint) -> Void = { _ in }
    @Environment(TargetedAdjustment.self) private var targeted
    @Environment(WhiteBalancePicker.self) private var picker
    @Environment(ClippingModel.self) private var clipping

    var body: some View {
        PhotoView(url: url, settings: settings, targeted: targeted, clipping: clipping, compare: compare, picker: picker,
                  onTargetedChange: onTargetedChange, onPickWhiteBalance: onPickWhiteBalance)
            .accessibilityIdentifier("editor-photo")
    }
}
