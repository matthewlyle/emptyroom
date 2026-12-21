import EmptyRoomKit
import SwiftUI

private extension ColorGradingGroup.Region {
    /// What fits a 240 pt flyout; `title` stays the accessibility label.
    var shortTitle: String {
        switch self {
        case .shadows: "Shadows"
        case .midtones: "Mids"
        case .highlights: "Lights"
        case .global: "All"
        }
    }
}

/// The Color Grading body: a region picker (shadows, midtones, highlights, global), that region's
/// color wheel, its hue, saturation and luminance sliders, and blending and balance.
struct ColorGradingEditor: View {
    @Binding var settings: DevelopSettings
    @State private var region = ColorGradingGroup.Region.shadows

    var body: some View {
        VStack(spacing: 4) {
            Picker("Region", selection: $region) {
                ForEach(ColorGradingGroup.Region.allCases) {
                    Text($0.shortTitle).tag($0).accessibilityLabel($0.title)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .accessibilityIdentifier("color-grading-region")
            ColorWheel(
                hue: settings.number(region.hueKey) ?? 0, saturation: settings.number(region.saturationKey) ?? 0,
                onChange: { hue, sat in
                    set(region.hueKey, hue.rounded(), 0)
                    set(region.saturationKey, sat.rounded(), 0)
                })
                .frame(width: 140, height: 140)
                .padding(.vertical, 4)
            ForEach(region.parameters) { slider($0) }
            slider(ColorGradingGroup.blending)
            slider(ColorGradingGroup.balance)
        }
    }

    private func set(_ key: String, _ v: Double, _ defaultValue: Double) {
        settings.values[key] = v == defaultValue ? nil : .number(v)
    }

    private func slider(_ p: AdjustmentParameter) -> some View {
        ParameterSlider(
            parameter: p, value: settings.number(p.key).map(p.clamped) ?? p.defaultValue, defaultValue: p.defaultValue,
            isSet: settings.values[p.key] != nil,
            onChange: { set(p.key, $0, p.defaultValue) }, onReset: { settings.values[p.key] = nil })
    }
}

/// A hue/saturation wheel: the angle of the puck from the center is the OkLCh hue (0° at 3 o'clock,
/// clockwise), its distance from the center the saturation. Double-click resets both.
struct ColorWheel: View {
    let hue: Double
    let saturation: Double
    let onChange: (Double, Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let angle = hue * .pi / 180
            let d = r * saturation / 100
            ZStack {
                Circle().fill(AngularGradient(
                    colors: (0...12).map {
                        let c = ColorGradingGroup.hueSwatch(Double($0) * 30)
                        return Color(.displayP3, red: c.r, green: c.g, blue: c.b)
                    }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r))
                Circle().strokeBorder(.black.opacity(0.25), lineWidth: 1)
                Circle().fill(.white).frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5))
                    .offset(x: d * cos(angle), y: d * sin(angle))
            }
            .frame(width: r * 2, height: r * 2)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let dx = g.location.x - geo.size.width / 2, dy = g.location.y - geo.size.height / 2
                var h = atan2(dy, dx) * 180 / .pi
                if h < 0 { h += 360 }
                onChange(h, min(hypot(dx, dy) / r, 1) * 100)
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { onChange(0, 0) })
        }
        .accessibilityElement()
        .accessibilityLabel("Color wheel")
        .accessibilityValue("Hue \(Int(hue)), saturation \(Int(saturation))")
        .accessibilityIdentifier("color-wheel")
    }
}
