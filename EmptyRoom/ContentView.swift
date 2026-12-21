import AppKit
import EmptyRoomKit
import SwiftUI

struct ContentView: View {
    let launch: LaunchState
    let fixtureURL: URL?
    let browser: BrowserModel
    @Bindable var importer: ImportModel
    @Bindable var sender: SendModel
    @State private var session: EditSession?
    @State private var crop = CropModel()
    @State private var compare = CompareModel()
    @State private var transfer = SettingsTransfer()

    @State private var panelsHidden = false
    @State private var exportModel = ExportModel.shared
    @State private var showingExport = false
    @State private var tabMonitor: Any?
    @State private var offSections: Set<String> = []
    @State private var targeted = TargetedAdjustment()
    @State private var picker = WhiteBalancePicker()
    @State private var lutPreview: DevelopSettings?
    @State private var clipping = ClippingModel()
    @AppStorage("showHistogram") private var showHistogram = true
    @State private var leftFlyout: LeftRail?
    @State private var rightFlyout: RightRail?
    @State private var jump = JumpModel()
    @State private var expandedSections: Set<String> = []
    @State private var sliderFocus = SliderFocus()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Tab toggles every panel; the animation depends on the direction and Reduce Motion.
    private var hiddenBinding: Binding<Bool> {
        Binding(get: { panelsHidden }, set: { hide in
            withAnimation(reduceMotion ? Motion.reduced : hide ? Motion.panelOut : Motion.panelIn) { panelsHidden = hide }
        })
    }

    /// The session's settings without the sections that are switched off.
    private var renderSettings: DevelopSettings {
        var values = (lutPreview ?? session?.settings ?? .default).values
        for section in PanelSection.all where offSections.contains(section.id) {
            for key in section.keys { values[key] = nil }
        }
        let shown = DevelopSettings(values)
        return crop.isActive ? crop.previewing(shown) : shown
    }

    /// Solves white balance so the clicked point is neutral and records it as one step.
    private func pickWhiteBalance(at point: CGPoint) {
        guard let session, let url = browser.selectedPhoto else { return }
        let current = session.settings
        Task {
            let picked = await Task.detached {
                PhotoRenderer.shared.pickWhiteBalance(at: url, settings: current, photoPoint: point)
            }.value
            guard let picked, self.session === session else { return }
            let group = WhiteBalanceGroup()
            var next = session.settings
            next.values[WhiteBalanceGroup.mode] = .string(WhiteBalanceGroup.custom)
            next.values[WhiteBalanceGroup.temperature] = .number(group.parameters[0].clamped(picked.temperature))
            next.values[WhiteBalanceGroup.tint] = .number(group.parameters[1].clamped(picked.tint))
            session.edit(next, label: "White Balance: Picked")
        }
    }

    private var settings: Binding<DevelopSettings> {
        Binding(get: { session?.settings ?? .default }, set: { session?.edit($0) })
    }

    /// The selection in folder order; the open photo when nothing else is selected.
    private var exportPhotos: [URL] {
        let selected = browser.photos.map(\.url).filter { browser.selection.contains($0) }
        return selected.isEmpty ? browser.selectedPhoto.map { [$0] } ?? [] : selected
    }

    var body: some View {
        ZStack {
            Color.black
                .accessibilityIdentifier("empty-canvas")
                .ignoresSafeArea()
            ZStack {
                EditorView(url: browser.selectedPhoto, settings: renderSettings, compare: compare.mode, onTargetedChange: { key, value in
                    guard let session else { return }
                    var next = session.settings
                    next.values[key] = value == 0 ? nil : .number(value)
                    session.edit(next)
                }, onPickWhiteBalance: pickWhiteBalance)
                if case let .split(axis, _) = compare.mode {
                    CompareOverlay(axis: axis, fraction: $compare.fraction)
                }
                if crop.isActive, let session {
                    CropOverlay(model: crop, session: session)
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea()
            if let pill = compare.pill {
                VStack {
                    Pill(text: pill)
                        .padding(.top, Spacing.l + 44 + Spacing.m)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    Spacer()
                }
                .allowsHitTesting(false)
            }
            if !panelsHidden {
                if leftFlyout != nil || rightFlyout != nil {
                    // A click on the photo closes the flyouts and does nothing else, except while picking, cropping or comparing.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { closeFlyouts() }
                        .allowsHitTesting(!picker.active && !crop.isActive && compare.split == nil)
                        .accessibilityHidden(true)
                }
                HStack(alignment: .top, spacing: Spacing.xs) {
                    if let session {
                        Rail(tabs: LeftRail.allCases, open: $leftFlyout, title: \.title, symbol: \.symbol)
                            .panelTransition(from: .leading)
                        if let tab = leftFlyout {
                            LeftPanel(session: session, tab: tab)
                                .panelTransition(from: .leading)
                        }
                    }
                    Spacer(minLength: 0)
                    if let tab = rightFlyout {
                        Flyout(width: AdjustmentsView.panelWidth) {
                            if showHistogram && session != nil { HistogramPanel(model: clipping) }
                        } content: {
                            AdjustmentsView(
                                rail: tab, settings: settings, photo: browser.selectedPhoto, off: $offSections,
                                preview: $lutPreview, lutFolder: importer.lutFolder, expanded: $expandedSections)
                                .disabled(session?.isReadOnly ?? false)
                        }
                        .id(tab)
                        .panelTransition(from: .trailing)
                    }
                    Rail(
                        tabs: RightRail.allCases, open: $rightFlyout, title: \.title, symbol: \.symbol,
                        dots: Set(RightRail.allCases.filter { rail in
                            rail.sections.contains { $0.isChanged(in: session?.settings ?? .default) }
                        }))
                        .panelTransition(from: .trailing)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, Spacing.window)
                .padding(.top, Spacing.window + 44 + Spacing.m)
                .padding(.bottom, browser.photos.isEmpty ? Spacing.window : 96 + Spacing.window + Spacing.window)
                if jump.showing {
                    Color.black.opacity(0.25).onTapGesture { jump.showing = false }
                        .accessibilityHidden(true)
                    VStack {
                        JumpToTool(model: jump) { jumpTo($0) }
                        Spacer()
                    }
                    .padding(.top, 120)
                }
                VStack {
                    ToolbarCapsule {
                        ToolbarButton(
                            symbol: "rectangle.split.2x1", label: "Before/After", shortcut: "\\", active: compare.split != nil
                        ) { compare.toggleSplit() }
                            .accessibilityIdentifier("toolbar-before-after")
                        ToolbarButton(symbol: "chart.bar", label: "Histogram", active: showHistogram) { showHistogram.toggle() }
                            .accessibilityIdentifier("toolbar-histogram")
                        Divider().frame(height: 20)
                        ExportToolbar(model: exportModel, canExport: !exportPhotos.isEmpty) { showingExport = true }
                    }
                    .padding(.top, Spacing.l)
                    if let notice = session?.notice {
                        Text(notice.message)
                            .font(.caption)
                            .padding(10)
                            .frame(width: 320, alignment: .leading)
                            .floatingPanel(width: 320)
                            .accessibilityIdentifier("sidecar-notice")
                    }
                    Spacer()
                }
                .panelTransition(from: .top, distance: 8)
                if !browser.photos.isEmpty {
                    VStack {
                        Spacer()
                        FilmstripView(browser: browser, sender: sender)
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
        .environment(targeted)
        .environment(picker)
        .environment(clipping)
        .environment(transfer)
        .environment(\.sliderFocus, sliderFocus)
        .frame(minWidth: 1100, minHeight: 700)
        .focusedSceneValue(\.editSession, session)
        .focusedSceneValue(\.panelsHidden, hiddenBinding)
        .focusedSceneValue(\.showExport, exportPhotos.isEmpty ? nil : $showingExport)
        .focusedSceneValue(\.cropModel, crop)
        .focusedSceneValue(\.compareModel, compare)
        .focusedSceneValue(\.jumpModel, jump)
        .focusedSceneValue(\.settingsTransfer, transfer)
        .sheet(isPresented: $transfer.showingCopySheet) {
            if let session {
                CopySettingsSheet(
                    settings: session.settings, initial: transfer.lastGroups,
                    onCopy: { transfer.copy(session, groups: $0); transfer.showingCopySheet = false },
                    onCancel: { transfer.showingCopySheet = false })
            }
        }
        .sheet(isPresented: $showingExport) {
            ExportSheet(photos: exportPhotos, model: exportModel) { showingExport = false }
        }
        .sheet(isPresented: $importer.isPresented) { ImportSheet(model: importer) }
        .sheet(isPresented: $importer.settingsPresented) { SettingsSheet(model: importer, send: sender) }
        .sheet(isPresented: $sender.isPresented) { SendSheet(model: sender) }
        .onAppear { transfer.browser = browser; installTabMonitor() }
        .onDisappear { if let tabMonitor { NSEvent.removeMonitor(tabMonitor) }; tabMonitor = nil }
        .onChange(of: browser.selectedPhoto) { _, url in
            lutPreview = nil
            picker.active = false
            openSession(for: url, seed: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            session?.flush()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session?.flush()
        }
        .task {
            importer.onImported = { browser.open($0) }
            #if DEBUG
            if let key = DragBench.key {
                // `-dragBench <setting>`: once the photo has rendered, open the slider's flyout, run one 5 s drag, quit.
                Task {
                    for _ in 0..<600 where DragProfile.renders == 0 { try? await Task.sleep(for: .milliseconds(100)) }
                    try? await Task.sleep(for: .seconds(1))
                    rightFlyout = DetailGroup.keys.contains(key) ? .detail : .light
                    try? await Task.sleep(for: .seconds(1))
                    _ = await DragBench.run(key: key, window: NSApp.keyWindow ?? NSApp.windows.first)
                    exit(0)
                }
            }
            if let i = CommandLine.arguments.firstIndex(of: "-card"), i + 1 < CommandLine.arguments.count {
                importer.addTestCard(URL(filePath: CommandLine.arguments[i + 1]))
            }
            if let i = CommandLine.arguments.firstIndex(of: "-inbox"), i + 1 < CommandLine.arguments.count {
                importer.useInbox(URL(filePath: CommandLine.arguments[i + 1]))
            }
            if let i = CommandLine.arguments.firstIndex(of: "-library"), i + 1 < CommandLine.arguments.count {
                sender.useLibrary(URL(filePath: CommandLine.arguments[i + 1]))
            }
            if launch.panel == "import" { importer.present() }
            #endif
            #if DEBUG
            if let albums = launch.albums { exportModel.preferences.albumsPath = albums }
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

    /// Opens the entry's flyout and, for a slider, hands it the keyboard.
    private func jumpTo(_ entry: JumpEntry) {
        jump.showing = false
        if panelsHidden { hiddenBinding.wrappedValue = false }
        leftFlyout = nil
        rightFlyout = entry.rail
        if ["colorMixer", "colorGrading"].contains(entry.section.id) { expandedSections.insert(entry.section.id) }
        if let parameter = entry.parameter { sliderFocus.request(parameter.key) }
    }

    private func closeFlyouts() {
        withAnimation(reduceMotion ? Motion.reduced : Motion.panelOut) { leftFlyout = nil; rightFlyout = nil }
    }

    /// Plain Tab hides or shows the panels (menu: View > Hide Panels) unless a text field is editing.
    /// SwiftUI's own shortcut never sees Tab while the photo view has focus, so a monitor takes it.
    private func installTabMonitor() {
        guard tabMonitor == nil else { return }
        tabMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            if event.type == .keyUp {
                guard event.keyCode == 42 else { return event }
                compare.backslashUp()
                return nil
            }
            guard plain, !(event.window?.firstResponder is NSText) else { return event }
            switch event.keyCode {
            case 42:  // \
                if !event.isARepeat { compare.backslashDown() }
            case 48:
                hiddenBinding.wrappedValue.toggle()
            case 38:  // J
                clipping.toggleBoth()
            case 15:  // R
                guard let session else { return event }
                crop.toggle(session)
            case 7 where crop.isActive:  // X
                crop.swapOrientation()
            case 36 where crop.isActive:  // Return
                guard let session else { return event }
                crop.commit(session)
            case 53 where jump.showing:  // Esc
                jump.showing = false
            case 53 where picker.active:  // Esc
                picker.active = false
            case 53 where crop.isActive:  // Esc
                crop.cancel()
            case 53 where !panelsHidden && (leftFlyout != nil || rightFlyout != nil):  // Esc
                closeFlyouts()
            default:
                return event
            }
            return nil
        }
    }

    /// Flushes the session of the photo being left, then starts one for `url`.
    private func openSession(for url: URL?, seed: Bool) {
        if session?.photo == url { return }
        session?.flush()
        crop.cancel()
        let next = url.map { EditSession(photo: $0) }
        if seed, let next, let values = launch.settings, !values.isEmpty, !next.sidecar.canUndo {
            next.edit(DevelopSettings(values), label: "Launch settings")
        }
        session = next
    }
}

