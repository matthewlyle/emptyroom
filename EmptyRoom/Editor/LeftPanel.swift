import EmptyRoomKit
import SwiftUI

/// Presets, History and Snapshots as tabs of one panel.
struct LeftPanel: View {
    let session: EditSession
    @Binding var presetPreview: DevelopSettings?
    @State private var tab = Tab.history

    enum Tab: String, CaseIterable { case presets = "Presets", history = "History", snapshots = "Snapshots" }

    var body: some View {
        VStack(spacing: 8) {
            Picker("Panel", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top], 12)
            .accessibilityIdentifier("left-panel-tabs")
            switch tab {
            case .presets: PresetsView(session: session, preview: $presetPreview)
            case .history: HistoryView(session: session)
            case .snapshots: SnapshotsView(session: session)
            }
        }
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel(width: 280)
    }
}
