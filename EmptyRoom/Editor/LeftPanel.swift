import EmptyRoomKit
import SwiftUI

/// The content of a left-rail flyout: a title (CMP-PN-6) over Presets, History or Snapshots.
struct LeftPanel: View {
    let session: EditSession
    let tab: LeftRail

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(tab.title).font(.caption.weight(.semibold)).secondaryText()
                .padding([.horizontal, .top], Spacing.m)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("left-panel-title")
            switch tab {
            case .presets:
                Text("No presets yet.").font(.caption).secondaryText()
                    .padding([.horizontal, .bottom], Spacing.m)
                    .accessibilityIdentifier("presets-panel")
            case .history: HistoryView(session: session)
            case .snapshots: SnapshotsView(session: session)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel(width: Self.width)
    }

    static let width: CGFloat = 280
    static let maxHeight: CGFloat = 420
}
