import AppKit
import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?
    let browser: BrowserModel
    @State private var session: EditSession?

    init(launch: LaunchState, fixtureURL: URL?, browser: BrowserModel) {
        self.launch = launch
        self.fixtureURL = fixtureURL
        self.browser = browser
        let session = fixtureURL.map { EditSession(photo: $0) }
        if let session, let seed = launch.settings, !seed.isEmpty, !session.sidecar.canUndo {
            session.edit(DevelopSettings(seed), label: "Launch settings")
        }
        _session = State(initialValue: session)
    }

    private var settings: Binding<DevelopSettings> {
        Binding(get: { session?.settings ?? .default }, set: { session?.edit($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
            EditorView(url: fixtureURL, settings: session?.settings ?? .default)
            HStack(alignment: .top) {
                if let session {
                    VStack(spacing: 12) {
                        HistoryView(session: session)
                        SnapshotsView(session: session)
                    }
                    .padding(16)
                    .padding(.top, 28)
                }
                Spacer()
                AdjustmentsView(settings: settings, photo: fixtureURL)
                    .disabled(session?.isReadOnly ?? false)
                    .padding(16)
                    .padding(.top, 28)
            }
            if let notice = session?.notice {
                VStack {
                    Text(notice.message)
                        .padding(10)
                        .glassEffect(.regular, in: .rect(cornerRadius: 12))
                        .accessibilityIdentifier("sidecar-notice")
                    Spacer()
                }
                .padding(.top, 36)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            #endif
        }
        if !browser.photos.isEmpty { FilmstripView(browser: browser) }
        }
        .ignoresSafeArea()
        .frame(minWidth: 900, minHeight: 600)
        .focusedSceneValue(\.editSession, session)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session?.flush()
        }
    }
}
