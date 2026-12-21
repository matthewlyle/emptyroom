import EmptyRoomKit
import SwiftUI

/// The adjustment sliders for `settings`, grouped as `AdjustmentGroups.all`. Self-contained: a
/// layout hosts it and positions it; it only needs the settings binding and the open photo.
struct AdjustmentsView: View {
    @Binding var settings: DevelopSettings
    let photo: URL?
    /// Sections switched off: their settings are kept but the render ignores them.
    @Binding var off: Set<String>
    /// True while ⌥-dragging Masking: the render shows the sharpening mask.
    @Binding var maskPreview: Bool
    /// What the photo shows instead of the settings while a LUT name is hovered; never in history.
    @Binding var preview: DevelopSettings?
    /// The LUT folder, so the list reloads when Settings changes it.
    let lutFolder: URL

    private static let panelWidth: CGFloat = 300

    @Environment(ClippingModel.self) private var clipping
    @Environment(WhiteBalancePicker.self) private var picker
    @State private var asShot: (temperature: Double, tint: Double)?
    @AppStorage("collapsedSections") private var collapsedStore = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: String?

    private var collapsed: Set<String> {
        get { Set(collapsedStore.split(separator: ",").map(String.init)) }
        nonmutating set { collapsedStore = newValue.sorted().joined(separator: ",") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(AdjustmentGroups.all.filter(\.showsInPanel), id: \.id) { group in
                    section(group)
                }
            }
            .padding(12)
            // Rows keep the panel's width, so a wider ideal width (a focused field, a focus ring) can't widen and re-centre them.
            .frame(width: Self.panelWidth)
        }
        .floatingPanel(width: Self.panelWidth)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adjustments-panel")
        .task(id: photo) {
            guard let photo else { asShot = nil; return }
            asShot = await Task.detached { PhotoRenderer.shared.asShotWhiteBalance(at: photo) }.value
        }
    }

    private func section(_ group: any AdjustmentGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            header(group)
            if !collapsed.contains(group.id) && group.id == "whiteBalance" {
                Picker("White Balance", selection: whiteBalanceMode) {
                    Text("As Shot").tag(WhiteBalanceGroup.asShot)
                    Text("Custom").tag(WhiteBalanceGroup.custom)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("white-balance-mode")
            }
            if !collapsed.contains(group.id) {
                if group.id == "toneCurve" {
                    ToneCurveEditor(settings: $settings, photo: photo)
                        .opacity(off.contains(group.id) ? 0.4 : 1)
                        .disabled(off.contains(group.id))
                }
                if group.id == "colorMixer" {
                    ColorMixerEditor(settings: $settings)
                        .opacity(off.contains(group.id) ? 0.4 : 1)
                        .disabled(off.contains(group.id))
                }
                if group.id == "lut" {
                    LUTPicker(settings: $settings, preview: $preview, folder: lutFolder)
                        .opacity(off.contains(group.id) ? 0.4 : 1)
                        .disabled(off.contains(group.id))
                }
                if group.id == "colorGrading" {
                    ColorGradingEditor(settings: $settings)
                        .opacity(off.contains(group.id) ? 0.4 : 1)
                        .disabled(off.contains(group.id))
                }
                ForEach(hiddenSliders(of: group) ? [] : group.parameters) { p in
                    SliderRow(
                        parameter: p, value: value(p), defaultValue: defaultValue(p), isSet: settings.values[p.key] != nil,
                        onChange: { set(p, $0) }, onReset: { reset(p) },
                        onDrag: { active, option in
                            if p.key == DetailGroup.edgeMasking { maskPreview = active && option }
                            clipping.threshold = active && option ? ClippingModel.Threshold(key: p.key) : nil
                        })
                }
                .opacity(off.contains(group.id) ? 0.4 : 1)
                .disabled(off.contains(group.id))
            }
        }
    }

    /// Color Mixer and Color Grading draw their own sliders; LUT Opacity waits for a LUT.
    private func hiddenSliders(of group: any AdjustmentGroup) -> Bool {
        ["colorMixer", "colorGrading"].contains(group.id) || (group.id == "lut" && settings.string(LUTGroup.file) == nil)
    }

    private func header(_ group: any AdjustmentGroup) -> some View {
        let changed = group.parameters.contains { settings.values[$0.key] != nil }
            || group.curveKeys.contains { settings.values[$0] != nil }
        let isOff = off.contains(group.id)
        let isCollapsed = collapsed.contains(group.id)
        return HStack(spacing: 6) {
            Button {
                withAnimation(reduceMotion ? Motion.reduced : Motion.section) {
                    if isCollapsed { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    Text(group.title).font(.caption.weight(.semibold))
                    Spacer()
                }
                .secondaryText()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(group.title), \(isCollapsed ? "collapsed" : "expanded")")
            .accessibilityIdentifier("section-\(group.id)")
            if group.id == WhiteBalanceGroup().id {
                @Bindable var picker = picker
                Toggle(isOn: $picker.active) { Image(systemName: "eyedropper") }
                    .toggleStyle(.button).controlSize(.small)
                    .help("White balance picker: click something neutral in the photo. Esc cancels.")
                    .accessibilityLabel("White balance picker")
                    .accessibilityIdentifier("white-balance-picker")
            }
            Button {
                for p in group.parameters { reset(p) }
                for key in group.curveKeys { settings.values[key] = nil }
            } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain).secondaryText()
                .opacity((hovered == group.id || changed) ? 1 : 0).disabled(!changed)
                .accessibilityLabel("Reset \(group.title)")
            Toggle("\(group.title) on", isOn: Binding(get: { !isOff }, set: { on in
                if on { off.remove(group.id) } else { off.insert(group.id) } }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                .opacity((hovered == group.id || isOff) ? 1 : 0)
        }
        .frame(height: 24)
        .onHover { hovered = $0 ? group.id : (hovered == group.id ? nil : hovered) }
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
