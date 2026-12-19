import SwiftUI

/// The split line over the photo: 2 pt line, a draggable Clear glass handle, and Before / After pills (CMP-BA-2).
/// The photo view draws the two halves; this draws only the controls, and passes other clicks through.
struct CompareOverlay: View {
    let axis: CompareAxis
    @Binding var fraction: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private static let handle: CGFloat = 24
    /// Centre of the pills, in window coordinates: just under the toolbar capsule and the title bar inset.
    private static let pillTop: CGFloat = 115

    var body: some View {
        GeometryReader { geo in
            let vertical = axis == .vertical
            let length = vertical ? geo.size.width : geo.size.height
            let pos = length * fraction
            ZStack(alignment: .topLeading) {
                line(vertical: vertical, size: geo.size, pos: pos)
                pills(vertical: vertical, size: geo.size, pos: pos)
                handleView
                    .position(x: vertical ? pos : geo.size.width / 2, y: vertical ? geo.size.height / 2 : pos)
                    .allowsHitTesting(false)
                // Hit strip along the whole line.
                Color.clear
                    .frame(
                        width: vertical ? Self.handle : geo.size.width,
                        height: vertical ? geo.size.height : Self.handle)
                    .contentShape(.rect)
                    .position(
                        x: vertical ? pos : geo.size.width / 2, y: vertical ? geo.size.height / 2 : pos)
                    .pointerStyle(vertical ? .columnResize : .rowResize)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("compare")).onChanged { drag in
                            let p = vertical ? drag.location.x : drag.location.y
                            fraction = min(max(p / max(length, 1), 0.02), 0.98)
                        }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Before and after divider")
                    .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
                    .accessibilityAdjustableAction { direction in
                        let step = direction == .increment ? 0.05 : -0.05
                        fraction = min(max(fraction + step, 0.02), 0.98)
                    }
                    .accessibilityIdentifier("compare-divider")
            }
            .coordinateSpace(.named("compare"))
        }
    }

    private func line(vertical: Bool, size: CGSize, pos: CGFloat) -> some View {
        Rectangle().fill(.white)
            .frame(width: vertical ? 2 : size.width, height: vertical ? size.height : 2)
            .position(x: vertical ? pos : size.width / 2, y: vertical ? size.height / 2 : pos)
            .allowsHitTesting(false)
    }

    @ViewBuilder private func pills(vertical: Bool, size: CGSize, pos: CGFloat) -> some View {
        if vertical {
            Pill(text: "Before").position(x: pos - Spacing.m - 30, y: Self.pillTop)
            Pill(text: "After").position(x: pos + Spacing.m + 26, y: Self.pillTop)
        } else {
            Pill(text: "Before").position(x: Spacing.window + 30, y: pos - Spacing.m - 12)
            Pill(text: "After").position(x: Spacing.window + 26, y: pos + Spacing.m + 12)
        }
    }

    @ViewBuilder private var handleView: some View {
        let circle = Circle().frame(width: Self.handle, height: Self.handle).foregroundStyle(.clear)
        if reduceTransparency || A11y.increaseContrast(contrast) || A11y.debugReduceTransparency {
            circle.background(Color(white: 0.14), in: .circle).overlay(Circle().strokeBorder(.white))
        } else {
            circle.glassEffect(.clear.interactive(), in: .circle)
        }
    }
}
