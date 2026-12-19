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

    var body: some View {
        HStack(spacing: 8) {
            Text(parameter.label)
                .font(.callout)
                .frame(width: 84, alignment: .leading)
                .foregroundStyle(isSet ? .primary : .secondary)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onReset)
            Slider(value: Binding(get: { value }, set: { onChange(snap($0)) }), in: parameter.range)
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in focused = true })
                .simultaneousGesture(TapGesture(count: 2).onEnded(onReset))
                .accessibilityLabel(parameter.label)
                .accessibilityIdentifier("slider-\(parameter.key)")
            TextField(parameter.label, value: Binding(get: { value }, set: { onChange(snap($0)) }),
                      format: .number.precision(.fractionLength(parameter.decimals)))
                .textFieldStyle(.plain)
                .font(.callout.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .frame(width: 52)
                .accessibilityIdentifier("value-\(parameter.key)")
        }
        .frame(minHeight: 28)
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

    private func snap(_ v: Double) -> Double {
        let p = pow(10, Double(parameter.decimals))
        return parameter.clamped((v * p).rounded() / p)
    }
}
