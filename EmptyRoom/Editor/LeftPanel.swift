import EmptyRoomKit
import SwiftUI

/// History and Snapshots as tabs of one panel (Presets joins them with the presets issue).
struct LeftPanel: View {
    let session: EditSession
    @State private var tab = Tab.history

    enum Tab: String, CaseIterable { case history = "History", snapshots = "Snapshots" }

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
            case .history: HistoryView(session: session)
            case .snapshots: SnapshotsView(session: session)
            }
        }
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel(width: 280)
    }
}
