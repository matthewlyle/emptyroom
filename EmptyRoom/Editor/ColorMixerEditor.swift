import EmptyRoomKit
import Observation
import SwiftUI

/// State shared by the Color Mixer panel and the photo: whether the targeted-adjustment tool is on
/// and which channel (hue, saturation, luminance, gray) dragging on the photo changes.
@Observable
final class TargetedAdjustment {
    var active = false
    var channel = ColorMixerGroup.Channel.hue
}

extension ColorMixerGroup.Channel {
    var shortTitle: String {
        switch self {
        case .hue: "Hue"
        case .saturation: "Sat"
        case .luminance: "Lum"
        case .gray: "Gray"
        }
    }

    var title: String {
        switch self {
        case .hue: "Hue"
        case .saturation: "Saturation"
        case .luminance: "Luminance"
        case .gray: "Gray"
        }
    }
}

/// The Color Mixer's body: a channel picker, the Black & White switch, the targeted-adjustment
/// tool, and the 8 band sliders of the picked channel.
struct ColorMixerEditor: View {
    @Binding var settings: DevelopSettings
    @Environment(TargetedAdjustment.self) private var targeted

    private var isGray: Bool { settings.values[ColorMixerGroup.grayscale] == .bool(true) }

    var body: some View {
        @Bindable var targeted = targeted
        VStack(spacing: 4) {
            Picker("Channel", selection: $targeted.channel) {
                ForEach(ColorMixerGroup.Channel.allCases) {
                    Text($0.shortTitle).accessibilityLabel($0.title).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("color-mixer-channel")
            HStack {
                Toggle("Black & White", isOn: Binding(
                    get: { isGray },
                    set: { settings.values[ColorMixerGroup.grayscale] = $0 ? .bool(true) : nil }))
                    .font(.caption)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("color-mixer-bw")
                Spacer()
                Toggle(isOn: $targeted.active) { Image(systemName: "scope") }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("Targeted adjustment: drag up or down on the photo to change the color under the pointer")
                    .accessibilityLabel("Targeted adjustment")
                    .accessibilityIdentifier("targeted-tool")
            }
            ForEach(ColorMixerGroup.parameters(for: targeted.channel)) { p in
                ParameterSlider(
                    parameter: p, value: settings.number(p.key).map(p.clamped) ?? 0, defaultValue: 0,
                    isSet: settings.values[p.key] != nil,
                    onChange: { settings.values[p.key] = $0 == 0 ? nil : .number($0) },
                    onReset: { settings.values[p.key] = nil })
            }
        }
    }
}
