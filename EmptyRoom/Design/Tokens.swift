import SwiftUI

/// Motion tokens (DESIGN.md §7).
enum Motion {
    static let panelIn = Animation.spring(duration: 0.22, bounce: 0)
    static let panelOut = Animation.easeOut(duration: 0.16)
    static let section = Animation.spring(duration: 0.2, bounce: 0)
    static let reduced = Animation.easeOut(duration: 0.15)
}

enum A11y {
    /// Debug builds accept `-reduceTransparency` / `-increaseContrast` so screenshots can show both
    /// (the environment values are read-only and the system settings are not ours to change).
    static var debugReduceTransparency: Bool {
        #if DEBUG
        CommandLine.arguments.contains("-reduceTransparency")
        #else
        false
        #endif
    }

    static func increaseContrast(_ contrast: ColorSchemeContrast) -> Bool {
        #if DEBUG
        if CommandLine.arguments.contains("-increaseContrast") { return true }
        #endif
        return contrast == .increased
    }
}

/// DESIGN.md `clipHighlight` / `clipShadow`: #FF3B30 and #0A84FF at 70% over the photo.
enum ClipColor {
    static let highlight = Color(red: 1, green: 0x3B / 255.0, blue: 0x30 / 255.0)
    static let shadow = Color(red: 0x0A / 255.0, green: 0x84 / 255.0, blue: 1)
    static let overlayOpacity = 0.7
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let window: CGFloat = 16
}

extension View {
    /// The Panel glass level (DESIGN.md §2.5); opaque with a hairline under Reduce Transparency.
    func floatingPanel(width: CGFloat? = nil) -> some View {
        modifier(FloatingPanel(width: width))
    }

    /// `textSecondary` (DESIGN.md A11Y-2): secondary, or `.primary` under Increase Contrast.
    func secondaryText() -> some View { modifier(SecondaryText()) }

    /// Slides in from `edge` while fading; opacity only under Reduce Motion.
    func panelTransition(from edge: Edge, distance: CGFloat = 12) -> some View {
        modifier(PanelTransition(edge: edge, distance: distance))
    }
}

private struct FloatingPanel: ViewModifier {
    let width: CGFloat?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.editorLayout) private var layout

    /// One view path for both looks, so switching layouts keeps the panel's state.
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        let opaque = layout == .canvas || reduceTransparency || A11y.increaseContrast(contrast) || A11y.debugReduceTransparency
        content.frame(width: width)
            .glassEffect(opaque ? .identity : .regular, in: shape)
            .background(opaque ? Color(white: 0.14) : .clear, in: shape)
            .overlay(shape.strokeBorder(opaque ? Color.white.opacity(0.10) : .clear))
    }
}

/// Used with `if visible { view.panelTransition(…) }` inside `withAnimation`.
private struct PanelTransition: ViewModifier {
    let edge: Edge
    let distance: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(
            reduceMotion
                ? .opacity
                : .opacity.combined(with: .offset(
                    x: edge == .leading ? -distance : edge == .trailing ? distance : 0,
                    y: edge == .bottom ? distance : edge == .top ? -distance : 0)))
    }
}

private struct SecondaryText: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.foregroundStyle(A11y.increaseContrast(contrast) ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
    }
}
