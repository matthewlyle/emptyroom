import EmptyRoomKit
import SwiftUI

/// A labeled slider with an editable value. Double-click resets; ↑/↓ nudge by `step`, ⇧ by `bigStep`.
struct SliderRow: View {
    let parameter: AdjustmentParameter
    let value: Double
    let isSet: Bool
    let onChange: (Double) -> Void
    let onReset: () -> Void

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
            Text(parameter.label).font(.caption)
                .frame(width: 70, alignment: .leading)
                .foregroundStyle(isSet ? AnyShapeStyle(.primary) : unsetStyle)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onReset)
            track.controlSize(.mini)
            valueField.font(.caption.monospacedDigit()).frame(width: 40)
        }
    }

    private var track: some View {
        Slider(value: Binding(get: { value }, set: { onChange(snap($0)) }), in: parameter.range)
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in focused = true })
            .simultaneousGesture(TapGesture(count: 2).onEnded(onReset))
            .accessibilityLabel(parameter.label)
            .accessibilityIdentifier("slider-\(parameter.key)")
    }

    private var valueField: some View {
        TextField(parameter.label, value: Binding(get: { value }, set: { onChange(snap($0)) }),
                  format: .number.precision(.fractionLength(parameter.decimals)))
            .textFieldStyle(.plain)
            .font(.callout.monospacedDigit())
            .foregroundStyle(isSet ? AnyShapeStyle(.primary) : unsetStyle)
            .multilineTextAlignment(.trailing)
            .accessibilityIdentifier("value-\(parameter.key)")
    }

    private func snap(_ v: Double) -> Double {
        let p = pow(10, Double(parameter.decimals))
        return parameter.clamped((v * p).rounded() / p)
    }
}

