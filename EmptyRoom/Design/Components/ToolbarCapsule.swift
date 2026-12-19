import SwiftUI

/// DESIGN.md LAY-2 / CMP-TB-4: the toolbar is one Control capsule, 44 pt tall, centred; its
/// buttons are `GlassEffectContainer` members with no glass of their own.
struct ToolbarCapsule<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let row = HStack(spacing: Spacing.s) { content }
            .padding(.horizontal, Spacing.s)
            .frame(height: 44)
        if reduceTransparency || A11y.increaseContrast(contrast) || A11y.debugReduceTransparency {
            row.background(Color(white: 0.14), in: .capsule)
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
        } else {
            GlassEffectContainer { row.glassEffect(.regular.interactive(), in: .capsule) }
        }
    }
}

/// An icon button for `ToolbarCapsule`: 17 pt medium symbol, 36 × 32 hit target, tooltip with
/// its shortcut and an accessibility label (CMP-TB-1, CMP-TB-3).
struct ToolbarButton: View {
    let symbol: String
    let label: String
    var shortcut: String?
    /// A toggle that is on: accent icon on an accent-tinted fill (CMP-TB-2).
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .frame(width: 36, height: 32)
                .background(active ? Color.accentColor.opacity(0.3) : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(shortcut.map { "\(label) (\($0))" } ?? label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
