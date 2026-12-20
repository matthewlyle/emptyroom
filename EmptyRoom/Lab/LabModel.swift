#if DEBUG
import EmptyRoomKit
import Foundation
import Observation
import SwiftUI

// The Design Lab (issue #82): a Debug-only window to try panel layouts and slider designs live.
// A prototype: DESIGN.md's rules, snapshots and the accessibility audit don't apply to it.

enum LabLayout: String, CaseIterable, Identifiable {
    case l1, l2
    var id: String { rawValue }
    var code: String { rawValue.uppercased() }
    var title: String { self == .l1 ? "Rail + pinned" : "Rail + flyout" }
}

enum LabSliderStyle: String, CaseIterable, Identifiable {
    case s0, s1, s2
    var id: String { rawValue }
    var code: String { rawValue.uppercased() }
    var title: String {
        switch self {
        case .s0: "Today"
        case .s1: "Line"
        case .s2: "Bar"
        }
    }
}

enum LabFilmstrip: String, CaseIterable, Identifiable {
    case today, slim, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: "Filmstrip 96"
        case .slim: "Filmstrip 56"
        case .hidden: "Filmstrip hidden"
        }
    }
    var code: String {
        switch self {
        case .today: "F96"
        case .slim: "F56"
        case .hidden: "Fauto"
        }
    }
}

/// One icon of a rail. Lightroom's grouping: Light, Color, Effects, Detail, with the panels around them.
enum LabRailItem: String, CaseIterable, Identifiable {
    case presets, light, color, effects, detail, lut, history, snapshots
    var id: String { rawValue }

    var title: String {
        switch self {
        case .presets: "Presets"
        case .light: "Light"
        case .color: "Color"
        case .effects: "Effects"
        case .detail: "Detail"
        case .lut: "LUT"
        case .history: "History"
        case .snapshots: "Snapshots"
        }
    }

    var symbol: String {
        switch self {
        case .presets: "wand.and.stars"
        case .light: "sun.max"
        case .color: "paintpalette"
        case .effects: "sparkles"
        case .detail: "triangle"
        case .lut: "cube"
        case .history: "clock.arrow.circlepath"
        case .snapshots: "camera"
        }
    }

    /// Presets, History and Snapshots reuse today's views; the rest are adjustment sections.
    var isAdjustment: Bool { ![.presets, .history, .snapshots].contains(self) }

    static let adjustments = allCases.filter(\.isAdjustment)
    static let panels = allCases.filter { !$0.isAdjustment }

    var blocks: [LabBlock] {
        switch self {
        case .light:
            [.sliders("Light", ["Exposure2012", "Contrast2012", "Highlights2012", "Shadows2012", "Whites2012", "Blacks2012"]),
             .toneCurve]
        case .color:
            [.whiteBalance, .sliders("Saturation", ["Vibrance", "Saturation"]), .mixer, .grading]
        case .effects:
            [.sliders("Presence", ["Texture", "Clarity2012", "Dehaze"]),
             .sliders("Vignette", ["PostCropVignetteAmount", "PostCropVignetteMidpoint", "PostCropVignetteFeather",
                                   "PostCropVignetteRoundness", "PostCropVignetteStyle", "PostCropVignetteHighlightContrast"]),
             .sliders("Grain", ["GrainAmount", "GrainSize", "GrainFrequency"])]
        case .detail:
            [.sliders("Detail", Self.group("detail").parameters.map(\.key))]
        case .lut:
            [.lut]
        case .presets, .history, .snapshots:
            []
        }
    }

    /// True while any setting of the section's blocks is set.
    func isChanged(in settings: DevelopSettings) -> Bool {
        blocks.contains { $0.keys.contains { settings.values[$0] != nil } }
    }

    static func group(_ id: String) -> any AdjustmentGroup { AdjustmentGroups.all.first { $0.id == id }! }
}

enum LabBlock: Hashable {
    case sliders(String, [String])
    case toneCurve, whiteBalance, mixer, grading, lut

    var title: String {
        switch self {
        case let .sliders(title, _): title
        case .toneCurve: "Tone Curve"
        case .whiteBalance: "White Balance"
        case .mixer: "Color Mixer"
        case .grading: "Color Grading"
        case .lut: "LUT"
        }
    }

    var keys: Set<String> {
        switch self {
        case let .sliders(_, keys): Set(keys)
        case .toneCurve: PresetGroups.keys(of: LabRailItem.group("toneCurve"))
        case .whiteBalance: PresetGroups.keys(of: LabRailItem.group("whiteBalance"))
        case .mixer: PresetGroups.keys(of: LabRailItem.group("colorMixer"))
        case .grading: PresetGroups.keys(of: LabRailItem.group("colorGrading"))
        case .lut: PresetGroups.keys(of: LabRailItem.group("lut"))
        }
    }

    /// The sliders ⌘K can jump to.
    var jumpable: [AdjustmentParameter] {
        switch self {
        case let .sliders(_, keys): keys.compactMap { LabParameters.byKey[$0] }
        case .toneCurve: LabRailItem.group("toneCurve").parameters
        case .whiteBalance: LabRailItem.group("whiteBalance").parameters
        case .lut: LabRailItem.group("lut").parameters
        case .mixer, .grading: []
        }
    }
}

enum LabParameters {
    static let byKey: [String: AdjustmentParameter] =
        Dictionary(AdjustmentGroups.all.flatMap(\.parameters).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
}

struct LabJumpEntry: Identifiable {
    let item: LabRailItem
    let block: LabBlock
    /// The slider to focus; nil for a block with no single slider (Color Mixer, Color Grading).
    let parameter: AdjustmentParameter?
    var id: String { "\(item.rawValue)/\(block.title)/\(parameter?.key ?? "")" }
    var label: String { parameter?.label ?? block.title }
    var detail: String { parameter == nil ? item.title : "\(block.title) · \(item.title)" }

    static let all: [LabJumpEntry] = LabRailItem.adjustments.flatMap { item in
        item.blocks.flatMap { block -> [LabJumpEntry] in
            [LabJumpEntry(item: item, block: block, parameter: nil)]
                + block.jumpable.map { LabJumpEntry(item: item, block: block, parameter: $0) }
        }
    }

    static func matches(_ query: String) -> [LabJumpEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return all.filter { $0.label.lowercased().contains(q) || $0.block.title.lowercased().contains(q) }
            .sorted { ($0.label.lowercased().hasPrefix(q) ? 0 : 1) < ($1.label.lowercased().hasPrefix(q) ? 0 : 1) }
    }
}

/// The Lab's choices, remembered across launches, and the open sections.
@MainActor @Observable
final class LabModel {
    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: "lab.\(key)") as? Bool ?? fallback
    }
    private static func store(_ key: String, _ value: Any) { UserDefaults.standard.set(value, forKey: "lab.\(key)") }

    var layout = LabLayout(rawValue: UserDefaults.standard.string(forKey: "lab.layout") ?? "") ?? .l2 {
        didSet { Self.store("layout", layout.rawValue); if layout == .l2 { closeAll() } else { normalize() } }
    }
    var slider = LabSliderStyle(rawValue: UserDefaults.standard.string(forKey: "lab.slider") ?? "") ?? .s2 {
        didSet { Self.store("slider", slider.rawValue) }
    }
    var filmstrip = LabFilmstrip(rawValue: UserDefaults.standard.string(forKey: "lab.filmstrip") ?? "") ?? .today {
        didSet { Self.store("filmstrip", filmstrip.rawValue) }
    }
    var relative = LabModel.bool("relative", true) { didSet { Self.store("relative", relative) } }
    var swipe = LabModel.bool("swipe", true) { didSet { Self.store("swipe", swipe) } }
    var scrub = LabModel.bool("scrub", true) { didSet { Self.store("scrub", scrub) } }
    var fine = LabModel.bool("fine", true) { didSet { Self.store("fine", fine) } }
    var haptic = LabModel.bool("haptic", true) { didSet { Self.store("haptic", haptic) } }
    var hidePointer = LabModel.bool("hidePointer", false) { didSet { Self.store("hidePointer", hidePointer) } }
    var effectTracks = LabModel.bool("effectTracks", true) { didSet { Self.store("effectTracks", effectTracks) } }
    /// Presets, History and Snapshots in the right rail with the adjustments; off: their own rail on the left.
    var panelsInRail = LabModel.bool("panelsInRail", false) { didSet { Self.store("panelsInRail", panelsInRail); normalize() } }

    var openRight: LabRailItem? = .light
    var openLeft: LabRailItem? = .history
    var jumping = false
    var focusKey: String?
    var focusNonce = 0
    /// Widths the two rail clusters take of the window, for the photo's visible width.
    var leftWidth: CGFloat = 0
    var rightWidth: CGFloat = 0
    /// The Exposure row's frame in the window, for the drag-speed run.
    var benchRowFrame: CGRect?

    var rightItems: [LabRailItem] { panelsInRail ? LabRailItem.allCases : LabRailItem.adjustments }
    var leftItems: [LabRailItem] { panelsInRail ? [] : LabRailItem.panels }

    var options: LabSliderOptions {
        LabSliderOptions(relative: relative, swipe: swipe, scrub: scrub, fine: fine, haptic: haptic,
                         hidePointer: hidePointer, effectTracks: effectTracks)
    }

    /// `L2 · S2 · swipe · haptic`: the layout, the slider and the switched-on options, in short codes.
    var code: String {
        var parts = [layout.code, slider.code]
        if slider != .s0 {
            let flags: [(Bool, String)] = [(relative, "drag"), (swipe, "swipe"), (scrub, "scrub"), (fine, "fine"),
                                           (haptic, "haptic"), (hidePointer, "hide"), (effectTracks, "fx")]
            parts += flags.filter(\.0).map(\.1)
        }
        parts.append(filmstrip.code)
        if panelsInRail { parts.append("1rail") }
        return parts.joined(separator: " · ")
    }

    /// L1 always has a section open in each rail; items that left a rail are dropped.
    func normalize() {
        if let open = openRight, !rightItems.contains(open) { openRight = nil }
        if let open = openLeft, !leftItems.contains(open) { openLeft = nil }
        if layout == .l1 {
            if openRight == nil { openRight = rightItems.first { $0 == .light } ?? rightItems.first }
            if openLeft == nil { openLeft = leftItems.first { $0 == .history } ?? leftItems.first }
        }
    }

    func select(_ item: LabRailItem, left: Bool) {
        let current = left ? openLeft : openRight
        let next: LabRailItem? = layout == .l2 && current == item ? nil : item
        if left { openLeft = next } else { openRight = next }
    }

    func closeAll() { openRight = nil; openLeft = nil }

    func jump(to entry: LabJumpEntry) {
        jumping = false
        openRight = entry.item
        focusKey = entry.parameter?.key
        focusNonce += 1
    }
}
#endif
