import EmptyRoomKit
import SwiftUI
import Testing
@testable import EmptyRoom

@MainActor
struct LayoutSnapshotTests {
    private func panel(_ layout: EditorLayout) -> some View {
        AdjustmentsView(
            settings: .constant(.default), photo: nil, off: .constant([]),
            preview: .constant(nil), lutFolder: URL(filePath: "/nonexistent"))
            .environment(ClippingModel())
            .environment(TargetedAdjustment())
            .environment(WhiteBalancePicker())
            .environment(\.editorLayout, layout)
            .padding(16)
            .background(Color.black)
    }

    /// Glass draws nothing offscreen, so the glass snapshot shows the bare content on canvas black;
    /// the canvas one shows the opaque `panelFill` card and border.
    @Test func glassPanel() throws {
        try assertSnapshot(of: panel(.glass), named: "layout-glass-panel", size: CGSize(width: 332, height: 500))
    }

    @Test func canvasPanel() throws {
        try assertSnapshot(of: panel(.canvas), named: "layout-canvas-panel", size: CGSize(width: 332, height: 500))
    }

    /// The Detail section alone: every other section is collapsed through the persisted state the panel reads.
    @Test func detailSection() throws {
        let key = "collapsedSections"
        let saved = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.set(
            AdjustmentGroups.all.map(\.id).filter { $0 != "detail" }.joined(separator: ","), forKey: key)
        let view = AdjustmentsView(
            settings: .constant(DevelopSettings(["sharpening": .number(120), "noiseLuminance": .number(30)])),
            photo: nil, off: .constant([]), preview: .constant(nil), lutFolder: URL(filePath: "/nonexistent"))
            .environment(ClippingModel())
            .environment(WhiteBalancePicker())
            .environment(TargetedAdjustment())
            .environment(\.editorLayout, .canvas)
            .padding(16)
            .background(Color.black)
        try assertSnapshot(of: view, named: "detail-section", size: CGSize(width: 332, height: 580))
    }

    @Test func photoInsets() {
        let glass = EditorLayout.glass.photoInsets(panelsHidden: false, hasFilmstrip: true)
        #expect(glass.leading == 0 && glass.trailing == 0 && glass.top == 0 && glass.bottom == 0)
        let canvas = EditorLayout.canvas.photoInsets(panelsHidden: false, hasFilmstrip: true)
        #expect(canvas.leading == 312 && canvas.trailing == 332 && canvas.bottom == 128 && canvas.top == 72)
        #expect(EditorLayout.canvas.photoInsets(panelsHidden: true, hasFilmstrip: true).leading == 0)
        #expect(EditorLayout.canvas.photoInsets(panelsHidden: false, hasFilmstrip: false).bottom == 0)
    }
}
