import SwiftUI

/// DESIGN.md LAY-8: how the editor places its panels around the photo.
enum EditorLayout: String, CaseIterable, Identifiable {
    /// The photo fills the window; panels float over it in glass.
    case glass
    /// Panels sit in opaque fixed areas; the photo is fitted into the canvas between them.
    case canvas

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glass: "Glass Overlay Layout"
        case .canvas: "Docked Canvas Layout"
        }
    }

    /// How far the photo area is pulled in from each window edge so it never sits under a panel.
    func photoInsets(panelsHidden: Bool, hasFilmstrip: Bool) -> EdgeInsets {
        guard self == .canvas, !panelsHidden else { return EdgeInsets() }
        return EdgeInsets(
            top: Spacing.window + 44 + Spacing.m,
            leading: Spacing.window + Self.leftWidth + Spacing.window,
            bottom: hasFilmstrip ? Spacing.window + Self.filmstripHeight + Spacing.window : 0,
            trailing: Spacing.window + Self.rightWidth + Spacing.window)
    }

    static let leftWidth: CGFloat = 280
    static let rightWidth: CGFloat = 300
    static let filmstripHeight: CGFloat = 96
}

extension EnvironmentValues {
    @Entry var editorLayout: EditorLayout = .canvas
}

extension FocusedValues {
    @Entry var editorLayout: Binding<EditorLayout>?
}
