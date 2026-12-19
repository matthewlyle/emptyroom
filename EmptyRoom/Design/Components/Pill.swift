import SwiftUI

/// DESIGN.md CMP-BA-1: a `caption` label on a capsule over the photo (Before / After).
struct Pill: View {
    let text: String
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let label = Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs + 1)
        if reduceTransparency || A11y.increaseContrast(contrast) || A11y.debugReduceTransparency {
            label.background(Color(white: 0.14), in: .capsule)
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
        } else {
            label.glassEffect(.regular, in: .capsule)
        }
    }
}

#Preview {
    HStack { Pill(text: "Before"); Pill(text: "After") }.padding().background(.gray)
}
