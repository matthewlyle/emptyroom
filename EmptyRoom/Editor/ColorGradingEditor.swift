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
                    set(region.hueKey, (hue * 10).rounded() / 10, 0)
                    set(region.saturationKey, (sat * 10).rounded() / 10, 0)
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
    /// The pointer at the previous drag event, nil between drags; ⇧ moves the puck a fifth of its travel.
    @State private var lastPointer: CGPoint?
    @State private var grab = CGSize.zero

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
                let puck = CGPoint(x: geo.size.width / 2 + d * cos(angle), y: geo.size.height / 2 + d * sin(angle))
                let loc = g.location, shift = NSEvent.modifierFlags.contains(.shift)
                let target: CGPoint
                if let last = lastPointer {
                    target = shift ? CGPoint(x: puck.x + (loc.x - last.x) * 0.2, y: puck.y + (loc.y - last.y) * 0.2)
                                   : CGPoint(x: loc.x + grab.width, y: loc.y + grab.height)
                } else {
                    // Pressing on the puck keeps it where it is; pressing elsewhere moves it there.
                    grab = hypot(loc.x - puck.x, loc.y - puck.y) <= 12 ? CGSize(width: puck.x - loc.x, height: puck.y - loc.y) : .zero
                    target = shift ? puck : CGPoint(x: loc.x + grab.width, y: loc.y + grab.height)
                }
                lastPointer = loc
                let dx = target.x - geo.size.width / 2, dy = target.y - geo.size.height / 2
                var h = atan2(dy, dx) * 180 / .pi
                if h < 0 { h += 360 }
                let sat = min(hypot(dx, dy) / r, 1) * 100
                if sat < 1, saturation >= 1 {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
                onChange(h, sat)
            }.onEnded { _ in lastPointer = nil })
            .simultaneousGesture(TapGesture(count: 2).onEnded { onChange(0, 0) })
        }
        .accessibilityElement()
        .accessibilityLabel("Color wheel")
        .accessibilityValue("Hue \(Int(hue)), saturation \(Int(saturation))")
        .accessibilityIdentifier("color-wheel")
    }
}
