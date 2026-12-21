#if DEBUG
import EmptyRoomKit
import SwiftUI

/// The editor's old slider, kept as the Lab's S0 baseline until the Lab goes (#129). A labeled slider with an editable value. Double-click resets; ↑/↓ nudge by `step`, ⇧ by `bigStep`.
struct LabLegacySliderRow: View {
    let parameter: AdjustmentParameter
    let value: Double
    let defaultValue: Double
    let isSet: Bool
    let onChange: (Double) -> Void
    let onReset: () -> Void
    /// Called while the thumb is dragged: `active`, and whether ⌥ is held.
    var onDrag: (_ active: Bool, _ option: Bool) -> Void = { _, _ in }

    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private var unsetStyle: AnyShapeStyle { A11y.increaseContrast(contrast) ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary) }

    var body: some View {
        dense
        .frame(minHeight: 24)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in
            let delta: Double
            switch press.key {
            case .upArrow: delta = 1
            case .downArrow: delta = -1
            default: return .ignored
            }
            onChange(snap(value + delta * (press.modifiers.contains(.shift) ? parameter.bigStep : parameter.step)))
            return .handled
        }
    }

    private var dense: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.accentColor).frame(width: 4, height: 4).opacity(isSet ? 1 : 0)
            Text(parameter.label).font(.caption)
                .frame(width: 66, alignment: .leading)
                .foregroundStyle(isSet ? AnyShapeStyle(.primary) : unsetStyle)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onReset)
            track
            valueField.font(.caption.monospacedDigit()).frame(width: 40)
        }
    }

    private var track: some View {
        GeometryReader { geo in
            let lo = parameter.range.lowerBound, hi = parameter.range.upperBound
            let thumb: CGFloat = 16
            let usable = max(geo.size.width - thumb, 1)
            let x: (Double) -> CGFloat = { thumb / 2 + usable * CGFloat(($0 - lo) / (hi - lo)) }
            let fillStart = lo < defaultValue ? x(min(defaultValue, value)) : x(lo)
            let fillEnd = lo < defaultValue ? x(max(defaultValue, value)) : x(value)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                Capsule().fill(Color.accentColor).frame(width: max(fillEnd - fillStart, 0), height: 4)
                    .offset(x: fillStart).opacity(fillEnd - fillStart > 0.5 ? 1 : 0)
                Circle().fill(.white).frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2).opacity(focused ? 1 : 0))
                    .offset(x: x(value) - thumb / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                focused = true
                // The event that produced this drag step, not the hardware's current state.
                onDrag(true, NSApp.currentEvent?.modifierFlags.contains(.option) ?? false)
                let t = min(max((g.location.x - thumb / 2) / usable, 0), 1)
                onChange(snap(lo + Double(t) * (hi - lo)))
            }.onEnded { _ in onDrag(false, false) })
            .simultaneousGesture(TapGesture(count: 2).onEnded(onReset))
        }
        .frame(height: 16)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onChange(snap($0)) }), in: parameter.range, step: parameter.step)
                .accessibilityLabel(parameter.label)
        }
        .accessibilityIdentifier("slider-\(parameter.key)")
    }

    private var valueField: some View {
        TextField(parameter.label, value: Binding(get: { value }, set: { onChange(snap($0)) }),
                  format: .number.precision(.fractionLength(parameter.decimals)))
            .textFieldStyle(.plain)
            .font(.callout.monospacedDigit())
            .foregroundStyle(isSet || A11y.increaseContrast(contrast) ? Color(nsColor: .labelColor) : Color(nsColor: .secondaryLabelColor))
            .multilineTextAlignment(.trailing)
            .accessibilityIdentifier("value-\(parameter.key)")
    }

    private func snap(_ v: Double) -> Double {
        let p = pow(10, Double(parameter.decimals))
        return parameter.clamped((v * p).rounded() / p)
    }
}

#endif
