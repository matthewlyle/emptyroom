import EmptyRoomKit
import SwiftUI

/// The sections of one right-rail flyout (`rail`). Self-contained: ContentView hosts it in a `Flyout`;
/// it only needs the settings binding and the open photo.
struct AdjustmentsView: View {
    let rail: RightRail
    @Binding var settings: DevelopSettings
    let photo: URL?
    /// Sections switched off: their settings are kept but the render ignores them.
    @Binding var off: Set<String>
    /// What the photo shows instead of the settings while a LUT name is hovered; never in history.
    @Binding var preview: DevelopSettings?
    /// The LUT folder, so the list reloads when Settings changes it.
    let lutFolder: URL
    /// Color Mixer and Color Grading start folded so the Color flyout fits a 900 pt window.
    /// Owned by the host so ⌘K can unfold the section it jumps to.
    @Binding var expanded: Set<String>

    static let panelWidth: CGFloat = 240

    @Environment(ClippingModel.self) private var clipping
    @Environment(WhiteBalancePicker.self) private var picker
    @State private var asShot: (temperature: Double, tint: Double)?
    @State private var detailDefaults: DetailGroup.Defaults?
    @State private var hovered: String?
    private static let collapsible: Set<String> = ["colorMixer", "colorGrading"]

    private func toggle(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            ForEach(rail.sections) { section in
                self.section(section)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adjustments-panel")
        .task(id: photo) {
            guard let photo else { asShot = nil; detailDefaults = nil; return }
            asShot = await Task.detached { PhotoRenderer.shared.asShotWhiteBalance(at: photo) }.value
            detailDefaults = await Task.detached { PhotoRenderer.shared.detailDefaults(at: photo) }.value
        }
    }

    private func section(_ section: PanelSection) -> some View {
        let dim = off.contains(section.id)
        return VStack(alignment: .leading, spacing: 2) {
            header(section)
            if section.id == "whiteBalance" {
                Picker("White Balance", selection: whiteBalanceMode) {
                    Text("As Shot").tag(WhiteBalanceGroup.asShot)
                    Text("Custom").tag(WhiteBalanceGroup.custom)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("white-balance-mode")
            }
            if section.id == "toneCurve" {
                ToneCurveEditor(settings: $settings, photo: photo).opacity(dim ? 0.4 : 1).disabled(dim)
            }
            if section.id == "colorMixer", expanded.contains(section.id) {
                ColorMixerEditor(settings: $settings).opacity(dim ? 0.4 : 1).disabled(dim)
            }
            if section.id == "lut" {
                LUTPicker(settings: $settings, preview: $preview, folder: lutFolder).opacity(dim ? 0.4 : 1).disabled(dim)
            }
            if section.id == "colorGrading", expanded.contains(section.id) {
                ColorGradingEditor(settings: $settings).opacity(dim ? 0.4 : 1).disabled(dim)
            }
            ForEach(hiddenSliders(of: section) ? [] : section.parameters) { p in
                ParameterSlider(
                    parameter: p, value: value(p), defaultValue: defaultValue(p), isSet: settings.values[p.key] != nil,
                    onChange: { set(p, $0) }, onReset: { reset(p) },
                    onDrag: { active, option in
                        clipping.threshold = active && option ? ClippingModel.Threshold(key: p.key) : nil
                    })
            }
            .opacity(dim ? 0.4 : 1)
            .disabled(dim)
        }
    }

    /// Color Mixer and Color Grading draw their own sliders; LUT Opacity waits for a LUT.
    private func hiddenSliders(of section: PanelSection) -> Bool {
        ["colorMixer", "colorGrading"].contains(section.id) || (section.id == "lut" && settings.string(LUTGroup.file) == nil)
    }

    private func header(_ section: PanelSection) -> some View {
        let changed = section.isChanged(in: settings)
        let isOff = off.contains(section.id)
        return HStack(spacing: 6) {
            if Self.collapsible.contains(section.id) {
                let open = expanded.contains(section.id)
                Button { withAnimation(.easeOut(duration: 0.15)) { toggle(section.id) } } label: {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).secondaryText()
                .accessibilityLabel("\(open ? "Collapse" : "Expand") \(section.title)")
                .accessibilityIdentifier("disclose-\(section.id)")
            }
            Text(section.title).font(.caption.weight(.semibold)).secondaryText()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("section-\(section.id)")
            Spacer()
            if section.id == WhiteBalanceGroup().id {
                @Bindable var picker = picker
                Toggle(isOn: $picker.active) { Image(systemName: "eyedropper") }
                    .toggleStyle(.button).controlSize(.small)
                    .help("White balance picker: click something neutral in the photo. Esc cancels.")
                    .accessibilityLabel("White balance picker")
                    .accessibilityIdentifier("white-balance-picker")
            }
            Button {
                for p in section.parameters { reset(p) }
                for key in section.curveKeys { settings.values[key] = nil }
            } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain).secondaryText()
                .opacity((hovered == section.id || changed) ? 1 : 0).disabled(!changed)
                .accessibilityLabel("Reset \(section.title)")
            Toggle("\(section.title) on", isOn: Binding(get: { !isOff }, set: { on in
                if on { off.remove(section.id) } else { off.insert(section.id) } }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                .opacity((hovered == section.id || isOff) ? 1 : 0)
        }
        .frame(height: 24)
        .onHover { hovered = $0 ? section.id : (hovered == section.id ? nil : hovered) }
    }

    // MARK: Values

    private func defaultValue(_ p: AdjustmentParameter) -> Double {
        switch p.key {
        case WhiteBalanceGroup.temperature: asShot?.temperature ?? p.defaultValue
        case WhiteBalanceGroup.tint: asShot?.tint ?? p.defaultValue
        default: detailDefaults?[p.key] ?? p.defaultValue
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
        } else if v == defaultValue(p) {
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
