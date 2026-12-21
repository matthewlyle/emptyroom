import EmptyRoomKit
import SwiftUI

/// One thing ⌘K can jump to: a section, or a slider inside one.
struct JumpEntry: Identifiable {
    let rail: RightRail
    let section: PanelSection
    /// The slider to focus; nil for the section itself.
    let parameter: AdjustmentParameter?

    var id: String { "\(section.id)/\(parameter?.key ?? "")" }
    var label: String { parameter?.label ?? section.title }
    var detail: String { parameter == nil ? rail.title : "\(section.title) · \(rail.title)" }

    /// Every section and slider of the right flyouts. Color Mixer and Color Grading draw their own
    /// sliders, and LUT Opacity only exists once a LUT is picked, so those sections stand alone.
    static let all: [JumpEntry] = RightRail.allCases.flatMap { rail in
        rail.sections.flatMap { section -> [JumpEntry] in
            let own = !["colorMixer", "colorGrading", "lut"].contains(section.id)
            return [JumpEntry(rail: rail, section: section, parameter: nil)]
                + (own ? section.parameters.map { JumpEntry(rail: rail, section: section, parameter: $0) } : [])
        }
    }

    static func matches(_ query: String) -> [JumpEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        let hits = all.filter { $0.label.lowercased().contains(q) || $0.section.title.lowercased().contains(q) }
        return hits.sorted { ($0.label.lowercased().hasPrefix(q) ? 0 : 1) < ($1.label.lowercased().hasPrefix(q) ? 0 : 1) }
    }
}

/// Whether the ⌘K field is open; Edit › Jump to Tool… and ⌘K toggle it.
@MainActor @Observable final class JumpModel {
    var showing = false
}

extension FocusedValues {
    @Entry var jumpModel: JumpModel?
}

/// ⌘K: type part of a tool's name, ↑ ↓ choose, ⏎ opens its flyout and focuses the slider, ⎋ closes.
struct JumpToTool: View {
    let model: JumpModel
    let onJump: (JumpEntry) -> Void
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    private var results: [JumpEntry] { Array(JumpEntry.matches(query).prefix(8)) }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Jump to a tool", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(12)
                .focused($focused)
                .onSubmit { if results.indices.contains(selected) { onJump(results[selected]) } }
                .onKeyPress(.downArrow) { selected = min(selected + 1, max(results.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { selected = max(selected - 1, 0); return .handled }
                .onKeyPress(.escape) { model.showing = false; return .handled }
                .onChange(of: query) { selected = 0 }
                .accessibilityLabel("Jump to a tool")
                .accessibilityIdentifier("jump-field")
            if !results.isEmpty {
                Divider()
                ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                    HStack {
                        Text(entry.label)
                        Spacer()
                        Text(entry.detail).font(.caption).secondaryText()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(index == selected ? Color.accentColor.opacity(0.35) : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture { onJump(entry) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(index == selected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("jump-result-\(entry.id)")
                }
            }
        }
        .floatingPanel(width: 380)
        .task { try? await Task.sleep(for: .milliseconds(80)); focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("jump")
    }
}
