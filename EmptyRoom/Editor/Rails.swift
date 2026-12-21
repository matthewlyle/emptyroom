import EmptyRoomKit
import SwiftUI

/// One section of an adjustment flyout: a whole group, or the part of one (DESIGN.md CMP-SH-4).
struct PanelSection: Identifiable, Sendable {
    enum Subset: Sendable { case all, keys([String]), prefix(String) }

    let id: String
    let title: String
    let groupID: String
    var subset = Subset.all

    var group: any AdjustmentGroup { AdjustmentGroups.all.first { $0.id == groupID }! }

    var parameters: [AdjustmentParameter] {
        switch subset {
        case .all: group.parameters
        case let .keys(keys): group.parameters.filter { keys.contains($0.key) }
        case let .prefix(prefix): group.parameters.filter { $0.key.hasPrefix(prefix) }
        }
    }

    var curveKeys: [String] { subset.isAll ? group.curveKeys : [] }

    /// Every settings key this section owns.
    var keys: [String] { parameters.map(\.key) + curveKeys }

    func isChanged(in settings: DevelopSettings) -> Bool { keys.contains { settings.values[$0] != nil } }

    /// Every section of the right flyouts, in render order.
    static let all = RightRail.allCases.flatMap(\.sections)
}

private extension PanelSection.Subset {
    var isAll: Bool { if case .all = self { true } else { false } }
}

/// The right rail: one flyout per adjustment family.
enum RightRail: String, CaseIterable, Identifiable {
    case light, color, effects, detail, lut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light"
        case .color: "Color"
        case .effects: "Effects"
        case .detail: "Detail"
        case .lut: "LUT"
        }
    }

    var symbol: String {
        switch self {
        case .light: "sun.max"
        case .color: "paintpalette"
        case .effects: "sparkles"
        case .detail: "triangle"
        case .lut: "cube"
        }
    }

    var sections: [PanelSection] {
        switch self {
        case .light:
            [PanelSection(id: "light", title: "Light", groupID: "light"),
             PanelSection(id: "toneCurve", title: "Tone Curve", groupID: "toneCurve")]
        case .color:
            [PanelSection(id: "whiteBalance", title: "White Balance", groupID: "whiteBalance"),
             PanelSection(id: "saturation", title: "Saturation", groupID: "presence", subset: .keys(["vibrance", "saturation"])),
             PanelSection(id: "colorMixer", title: "Color Mixer", groupID: "colorMixer"),
             PanelSection(id: "colorGrading", title: "Color Grading", groupID: "colorGrading")]
        case .effects:
            [PanelSection(id: "presence", title: "Presence", groupID: "presence", subset: .keys(["texture", "clarity", "dehaze"])),
             PanelSection(id: "vignette", title: "Vignette", groupID: "effects", subset: .prefix("vignette")),
             PanelSection(id: "grain", title: "Grain", groupID: "effects", subset: .prefix("grain"))]
        case .detail:
            [PanelSection(id: "detail", title: "Detail", groupID: "detail")]
        case .lut:
            [PanelSection(id: "lut", title: "LUT", groupID: "lut")]
        }
    }
}

/// The left rail: Presets, History and Snapshots.
enum LeftRail: String, CaseIterable, Identifiable {
    case presets, history, snapshots

    var id: String { rawValue }

    var title: String {
        switch self {
        case .presets: "Presets"
        case .history: "History"
        case .snapshots: "Snapshots"
        }
    }

    var symbol: String {
        switch self {
        case .presets: "wand.and.stars"
        case .history: "clock.arrow.circlepath"
        case .snapshots: "camera"
        }
    }
}

/// DESIGN.md §4.3: a 44 pt glass rail of icon buttons; `dots` marks the tabs holding a changed value.
struct Rail<Tab: Identifiable & Hashable>: View {
    let tabs: [Tab]
    @Binding var open: Tab?
    let title: (Tab) -> String
    let symbol: (Tab) -> String
    var dots: Set<Tab> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Spacing.xs) {
            ForEach(tabs) { tab in
                RailButton(title: title(tab), symbol: symbol(tab), isOpen: open == tab, hasDot: dots.contains(tab)) {
                    withAnimation(reduceMotion ? Motion.reduced : Motion.panelIn) { open = open == tab ? nil : tab }
                }
                .accessibilityIdentifier("rail-\(tab.id)")
            }
        }
        .padding(Spacing.xs)
        .floatingPanel(width: 44)
        .accessibilityElement(children: .contain)
    }
}

private struct RailButton: View {
    let title: String
    let symbol: String
    let isOpen: Bool
    let hasDot: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(isOpen ? 0.16 : hovering ? 0.08 : 0), in: .rect(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    if hasDot {
                        Circle().fill(Color.accentColor).frame(width: 6, height: 6).padding(4)
                    }
                }
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(hasDot ? "Changed" : "")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// A flyout's panel: an optional fixed `header`, then the content, which scrolls once the panel
/// reaches the room the parent offers.
struct Flyout<Header: View, Content: View>: View {
    let width: CGFloat
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                content
                    .padding(Spacing.m)
                    .frame(width: width)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .frame(maxHeight: contentHeight)
        }
        .frame(width: width)
        .floatingPanel(width: width)
    }
}
