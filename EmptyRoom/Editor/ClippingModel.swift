import EmptyRoomKit
import SwiftUI

/// The live histogram of the photo on screen and which clipping views are showing (CMP-HG-2).
@MainActor @Observable
final class ClippingModel {
    /// Lightroom's threshold view, held while ⌥-dragging a tone slider: black with white where
    /// highlights clip, or white with black where shadows clip.
    enum Threshold {
        case highlights, shadows

        init?(key: String) {
            switch key {
            case "Exposure2012", "Whites2012", "Highlights2012": self = .highlights
            case "Blacks2012", "Shadows2012": self = .shadows
            default: return nil
            }
        }
    }

    var histogram: Histogram?
    var showHighlights = false
    var showShadows = false
    var threshold: Threshold?

    /// J: both overlays on, or both off when either is on.
    func toggleBoth() {
        let on = !(showHighlights || showShadows)
        showHighlights = on
        showShadows = on
    }
}
