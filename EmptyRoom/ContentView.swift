import AppKit
import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?
    let browser: BrowserModel
    @State private var session: EditSession?

    private var settings: Binding<DevelopSettings> {
        Binding(get: { session?.settings ?? .default }, set: { session?.edit($0) })
    }

    var body: some View {
        VStack(spacing: 0) {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
            EditorView(url: browser.selectedPhoto, settings: session?.settings ?? .default)
            HStack(alignment: .top) {
                if let session {
                    VStack(spacing: 12) {
                        HistoryView(session: session)
                        SnapshotsView(session: session)
                    }
                    .padding(16)
                }
                Spacer()
                AdjustmentsView(settings: settings, photo: browser.selectedPhoto)
                    .disabled(session?.isReadOnly ?? false)
                    .padding(16)
            }
            if let notice = session?.notice {
                VStack {
                    Text(notice.message)
                        .padding(10)
                        .glassEffect(.regular, in: .rect(cornerRadius: 12))
                        .accessibilityIdentifier("sidecar-notice")
                    Spacer()
                }
                .padding(.top, 8)
            }
            #if DEBUG
            VStack(alignment: .leading, spacing: 4) {
                Text("fixture: \(fixtureURL?.lastPathComponent ?? "none")").accessibilityIdentifier("launch-fixture")
                Text(browser.selectedPhoto?.lastPathComponent ?? "").accessibilityIdentifier("open-photo")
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
        .background(.black)
        .frame(minWidth: 900, minHeight: 600)
        .focusedSceneValue(\.editSession, session)
        .onChange(of: browser.selectedPhoto) { _, url in openSession(for: url, seed: false) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            session?.flush()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session?.flush()
        }
        .task {
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "-folder"), i + 1 < CommandLine.arguments.count {
                browser.open(URL(filePath: CommandLine.arguments[i + 1]))
                return
            }
            if let fixtureURL {
                browser.open(fixtureURL.deletingLastPathComponent())
                browser.select(fixtureURL)
                openSession(for: fixtureURL, seed: true)
                return
            }
            #endif
            browser.restoreLastFolder()
        }
    }

    /// Flushes the session of the photo being left, then starts one for `url`.
    private func openSession(for url: URL?, seed: Bool) {
        if session?.photo == url { return }
        session?.flush()
        let next = url.map { EditSession(photo: $0) }
        if seed, let next, let values = launch.settings, !values.isEmpty, !next.sidecar.canUndo {
            next.edit(DevelopSettings(values), label: "Launch settings")
        }
        session = next
    }
}
