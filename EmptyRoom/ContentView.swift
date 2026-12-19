import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?

    var body: some View {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
            EditorView(url: fixtureURL)
            #if DEBUG
            VStack(alignment: .leading, spacing: 4) {
                Text("fixture: \(fixtureURL?.lastPathComponent ?? "none")").accessibilityIdentifier("launch-fixture")
                Text("panel: \(launch.panel ?? "none")").accessibilityIdentifier("launch-panel")
                Text("settings: \(launch.settings.map { "\($0.count) keys" } ?? launch.settingsError ?? "none")")
                    .accessibilityIdentifier("launch-settings")
            }
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            #endif
        }
        .ignoresSafeArea()
        .frame(minWidth: 900, minHeight: 600)
    }
}
