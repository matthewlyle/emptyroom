import EmptyRoomKit
import SwiftUI

/// The adjustment sliders for `settings`, grouped as `AdjustmentGroups.all`. Self-contained: a
/// layout hosts it and positions it; it only needs the settings binding and the open photo.
struct AdjustmentsView: View {
    @Binding var settings: DevelopSettings
    let photo: URL?

    @State private var asShot: (temperature: Double, tint: Double)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(AdjustmentGroups.all, id: \.id) { group in
                    section(group)
                }
            }
            .padding(12)
        }
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adjustments-panel")
        .task(id: photo) {
            guard let photo else { asShot = nil; return }
            asShot = await Task.detached { PhotoRenderer.shared.asShotWhiteBalance(at: photo) }.value
        }
    }

    private func section(_ group: any AdjustmentGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.title).font(.headline)
            if group.id == "whiteBalance" {
                Picker("White Balance", selection: whiteBalanceMode) {
                    Text("As Shot").tag(WhiteBalanceGroup.asShot)
                    Text("Custom").tag(WhiteBalanceGroup.custom)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("white-balance-mode")
            }
            ForEach(group.parameters) { p in
                SliderRow(
                    parameter: p, value: value(p), isSet: settings.values[p.key] != nil,
                    onChange: { set(p, $0) }, onReset: { reset(p) })
            }
        }
    }

    // MARK: Values

    private func defaultValue(_ p: AdjustmentParameter) -> Double {
        switch p.key {
        case WhiteBalanceGroup.temperature: asShot?.temperature ?? p.defaultValue
        case WhiteBalanceGroup.tint: asShot?.tint ?? p.defaultValue
        default: p.defaultValue
        }
    }

    private func value(_ p: AdjustmentParameter) -> Double {
        settings.number(p.key).map(p.clamped) ?? defaultValue(p)
    }

    private func set(_ p: AdjustmentParameter, _ v: Double) {
        if p.key == WhiteBalanceGroup.temperature || p.key == WhiteBalanceGroup.tint {
            // Moving one of the pair pins both, so the other stops following the camera.
            for q in AdjustmentGroups.all.flatMap(\.parameters) where q.key == WhiteBalanceGroup.temperature || q.key == WhiteBalanceGroup.tint {
                settings.values[q.key] = .number(q.key == p.key ? v : value(q))
            }
            settings.values[WhiteBalanceGroup.mode] = .string(WhiteBalanceGroup.custom)
        } else if v == p.defaultValue {
            settings.values[p.key] = nil
        } else {
            settings.values[p.key] = .number(v)
        }
    }

    private func reset(_ p: AdjustmentParameter) {
        settings.values[p.key] = nil
        if p.key == WhiteBalanceGroup.temperature || p.key == WhiteBalanceGroup.tint,
           settings.values[WhiteBalanceGroup.temperature] == nil, settings.values[WhiteBalanceGroup.tint] == nil {
            settings.values[WhiteBalanceGroup.mode] = nil
        }
    }

    private var whiteBalanceMode: Binding<String> {
        Binding(
            get: { settings.string(WhiteBalanceGroup.mode) ?? WhiteBalanceGroup.asShot },
            set: { mode in
                if mode == WhiteBalanceGroup.asShot {
                    for k in [WhiteBalanceGroup.mode, WhiteBalanceGroup.temperature, WhiteBalanceGroup.tint] {
                        settings.values[k] = nil
                    }
                } else {
                    settings.values[WhiteBalanceGroup.mode] = .string(mode)
                }
            })
    }
}
