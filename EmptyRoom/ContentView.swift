import AppKit
import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?
    let browser: BrowserModel
    @Bindable var importer: ImportModel
    @State private var session: EditSession?

    @State private var panelsHidden = false
    @State private var tabMonitor: Any?
    @State private var offSections: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Tab toggles every panel; the animation depends on the direction and Reduce Motion.
    private var hiddenBinding: Binding<Bool> {
        Binding(get: { panelsHidden }, set: { hide in
            withAnimation(reduceMotion ? Motion.reduced : hide ? Motion.panelOut : Motion.panelIn) { panelsHidden = hide }
        })
    }

    /// The session's settings without the sections that are switched off.
    private var renderSettings: DevelopSettings {
        var values = (session?.settings ?? .default).values
        for group in AdjustmentGroups.all where offSections.contains(group.id) {
            for p in group.parameters { values[p.key] = nil }
        }
        return DevelopSettings(values)
    }

    private var settings: Binding<DevelopSettings> {
        Binding(get: { session?.settings ?? .default }, set: { session?.edit($0) })
    }

    var body: some View {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
                .ignoresSafeArea()
            EditorView(url: browser.selectedPhoto, settings: renderSettings)
                .ignoresSafeArea()
            if !panelsHidden {
                HStack(alignment: .top) {
                    if let session {
                        LeftPanel(session: session)
                            .panelTransition(from: .leading)
                    }
                    Spacer()
                    AdjustmentsView(settings: settings, photo: browser.selectedPhoto, off: $offSections)
                        .disabled(session?.isReadOnly ?? false)
                        .panelTransition(from: .trailing)
                }
                .padding(Spacing.window)
                .padding(.bottom, browser.photos.isEmpty ? 0 : 96 + Spacing.window)
                if let notice = session?.notice {
                    VStack {
                        Text(notice.message)
                            .padding(10)
                            .floatingPanel()
                            .accessibilityIdentifier("sidecar-notice")
                        Spacer()
                    }
                    .padding(.top, 8)
                    .panelTransition(from: .top, distance: 8)
                }
                if !browser.photos.isEmpty {
                    VStack {
                        Spacer()
                        FilmstripView(browser: browser)
                            .floatingPanel()
                            .padding([.horizontal, .bottom], Spacing.window)
                            .panelTransition(from: .bottom, distance: 8)
                    }
                }
            }
            #if DEBUG
            if launch.panel == "debug" {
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
            }
            #endif
        }
        .background(.black)
        .frame(minWidth: 1100, minHeight: 700)
        .focusedSceneValue(\.editSession, session)
        .focusedSceneValue(\.panelsHidden, hiddenBinding)
        .sheet(isPresented: $importer.isPresented) { ImportSheet(model: importer) }
        .sheet(isPresented: $importer.settingsPresented) { SettingsSheet(model: importer) }
        .onAppear(perform: installTabMonitor)
        .onDisappear { if let tabMonitor { NSEvent.removeMonitor(tabMonitor) }; tabMonitor = nil }
        .onChange(of: browser.selectedPhoto) { _, url in openSession(for: url, seed: false) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            session?.flush()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session?.flush()
        }
        .task {
            importer.onImported = { browser.open($0) }
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "-card"), i + 1 < CommandLine.arguments.count {
                importer.addTestCard(URL(filePath: CommandLine.arguments[i + 1]))
            }
            if let i = CommandLine.arguments.firstIndex(of: "-inbox"), i + 1 < CommandLine.arguments.count {
                importer.useInbox(URL(filePath: CommandLine.arguments[i + 1]))
            }
            if launch.panel == "import" { importer.present() }
            #endif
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

    /// Plain Tab hides or shows the panels (menu: View > Hide Panels) unless a text field is editing.
    /// SwiftUI's own shortcut never sees Tab while the photo view has focus, so a monitor takes it.
    private func installTabMonitor() {
        guard tabMonitor == nil else { return }
        tabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            guard event.keyCode == 48, plain, !(event.window?.firstResponder is NSText) else { return event }
            hiddenBinding.wrappedValue.toggle()
            return nil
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

