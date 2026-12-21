import EmptyRoomKit
import SwiftUI
import Testing
@testable import EmptyRoom

@MainActor
struct LayoutSnapshotTests {
    private func flyout(_ rail: RightRail, _ settings: DevelopSettings = .default) -> some View {
        AdjustmentsView(
            rail: rail, settings: .constant(settings), photo: nil, off: .constant([]),
            preview: .constant(nil), lutFolder: URL(filePath: "/nonexistent"),
            expanded: .constant([]))
            .environment(ClippingModel())
            .environment(TargetedAdjustment())
            .environment(WhiteBalancePicker())
            .frame(width: AdjustmentsView.panelWidth - 24)
            .padding(12)
            .background(Color.black)
    }

    /// Glass draws nothing offscreen, so these show the bare flyout content on canvas black.
    @Test func lightFlyout() throws {
        try assertSnapshot(of: flyout(.light), named: "flyout-light", size: CGSize(width: 240, height: 500))
    }

    @Test func colorFlyout() throws {
        try assertSnapshot(of: flyout(.color), named: "flyout-color", size: CGSize(width: 240, height: 310))
    }

    @Test func effectsFlyout() throws {
        try assertSnapshot(of: flyout(.effects), named: "flyout-effects", size: CGSize(width: 240, height: 440))
    }

    @Test func detailFlyout() throws {
        let settings = DevelopSettings(["sharpening": .number(120), "noiseLuminance": .number(30)])
        try assertSnapshot(of: flyout(.detail, settings), named: "flyout-detail", size: CGSize(width: 240, height: 360))
    }

    /// A section reads only its own keys: Saturation owns Vibrance and Saturation, Presence the other three.
    @Test func sectionsSplitGroups() {
        let colorKeys = RightRail.color.sections.flatMap(\.keys)
        let effectKeys = RightRail.effects.sections.flatMap(\.keys)
        #expect(Set(colorKeys).isSuperset(of: ["vibrance", "saturation"]))
        #expect(Set(effectKeys).isSuperset(of: ["texture", "clarity", "dehaze", "vignetteAmount", "grainAmount"]))
        #expect(Set(colorKeys).isDisjoint(with: effectKeys))
        let all = PanelSection.all.flatMap(\.keys)
        #expect(all.count == Set(all).count, "no setting belongs to two sections")
        let shown = AdjustmentGroups.all.filter(\.showsInPanel).flatMap { $0.parameters.map(\.key) + $0.curveKeys }
        #expect(Set(shown) == Set(all), "every panel setting has a section")
        #expect(PanelSection(id: "x", title: "x", groupID: "light").isChanged(in: DevelopSettings(["contrast": .number(5)])))
    }
}
