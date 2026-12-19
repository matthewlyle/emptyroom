import SwiftUI
import Testing

struct SnapshotExampleTests {
    /// Liquid Glass (`.glassEffect`) does not draw in an offscreen `cacheDisplay`: the panel is
    /// missing from the image. Snapshots therefore cover layout, text and colour; glass looks go
    /// through the Mac probe.
    @Test func panelOverGradient() throws {
        let view = ZStack {
            LinearGradient(colors: [.orange, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text("Exposure +0.35")
                .foregroundStyle(.white)
                .padding(24)
                .background(.black.opacity(0.5), in: .rect(cornerRadius: 20))
        }
        try assertSnapshot(of: view, named: "panel-over-gradient", size: CGSize(width: 320, height: 200))
    }
}
