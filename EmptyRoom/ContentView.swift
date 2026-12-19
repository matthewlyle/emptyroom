import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?
    @State private var settings: DevelopSettings

    init(launch: LaunchState, fixtureURL: URL?) {
        self.launch = launch
        self.fixtureURL = fixtureURL
        _settings = State(initialValue: DevelopSettings(launch.settings ?? [:]))
    }

    var body: some View {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
            EditorView(url: fixtureURL, settings: settings)
            HStack {
                Spacer()
                AdjustmentsView(settings: $settings, photo: fixtureURL)
                    .padding(16)
                    .padding(.top, 28)
            }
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
