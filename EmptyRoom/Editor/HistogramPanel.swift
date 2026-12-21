import EmptyRoomKit
import SwiftUI

/// CMP-HG-1 / CMP-HG-2: the RGB histogram at the top of the open right flyout. The corner triangles light when that
/// end clips and toggle the matching overlay on the photo.
struct HistogramPanel: View {
    @Bindable var model: ClippingModel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { ctx, size in
            guard let h = model.histogram else { return }
            ctx.drawLayer { layer in
                layer.blendMode = .plusLighter
                for (color, bins) in [(Color.red, h.red), (Color.green, h.green), (Color.blue, h.blue)] {
                    layer.fill(path(bins, size, closed: true), with: .color(color.opacity(0.6)))
                }
            }
            ctx.stroke(path(h.luminance, size, closed: false), with: .color(.white), lineWidth: 1)
        }
        .frame(height: 80)
        .overlay(alignment: .topLeading) {
            triangle(lit: model.histogram?.clipsShadows == true, on: $model.showShadows, color: ClipColor.shadow,
                     label: "Shadow clipping", id: "clip-shadows")
        }
        .overlay(alignment: .topTrailing) {
            triangle(lit: model.histogram?.clipsHighlights == true, on: $model.showHighlights, color: ClipColor.highlight,
                     label: "Highlight clipping", id: "clip-highlights")
        }
        .padding([.horizontal, .top], Spacing.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("histogram-panel")
    }

    private func path(_ bins: [Float], _ size: CGSize, closed: Bool) -> Path {
        var p = Path()
        if closed { p.move(to: CGPoint(x: 0, y: size.height)) }
        for (i, v) in bins.enumerated() {
            let pt = CGPoint(x: CGFloat(i) / 255 * size.width, y: size.height * (1 - CGFloat(v)))
            if i == 0 && !closed { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        if closed { p.addLine(to: CGPoint(x: size.width, y: size.height)); p.closeSubpath() }
        return p
    }

    private func triangle(lit: Bool, on: Binding<Bool>, color: Color, label: String, id: String) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Image(systemName: "triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(lit ? AnyShapeStyle(color) : AnyShapeStyle(.tertiary))
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(on.wrappedValue ? 0.14 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("\(label) overlay (J)")
        .accessibilityLabel(label)
        .accessibilityValue(on.wrappedValue ? "Overlay on" : "Overlay off")
        .accessibilityIdentifier(id)
    }
}
