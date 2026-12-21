#if DEBUG
import AppKit
import EmptyRoomKit
import SwiftUI

/// The Design Lab window: the photo edge to edge, rendered by the real pipeline, with the chosen
/// layout over it. Edits live in memory (`EditSession(persists: false)`): no sidecar is written.
struct LabView: View {
    let browser: BrowserModel
    let sender: SendModel
    let importer: ImportModel
    let launch: LaunchState

    @State private var model = LabModel()
    @State private var sessions: [URL: EditSession] = [:]
    @State private var lutPreview: DevelopSettings?
    @State private var transfer = SettingsTransfer()
    @State private var targeted = TargetedAdjustment()
    @State private var clipping = ClippingModel()
    @State private var picker = WhiteBalancePicker()
    @State private var windowSize = CGSize(width: 1440, height: 900)
    @State private var revealFilmstrip = false
    @State private var benchResult: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: EditSession? {
        browser.selectedPhoto.flatMap { sessions[$0] }
    }

    private var settings: DevelopSettings { session?.settings ?? .default }

    private static let panelWidth: CGFloat = 240
    private static let leftPanelWidth: CGFloat = 280
    private static let margin: CGFloat = 16
    private static let top: CGFloat = 112

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PhotoView(
                url: browser.selectedPhoto, settings: lutPreview ?? settings, targeted: targeted, clipping: clipping, compare: .off, picker: picker,
                onTargetedChange: { key, value in
                    guard let session else { return }
                    var next = session.settings
                    next.values[key] = value == 0 ? nil : .number(value)
                    session.edit(next)
                }, onPickWhiteBalance: { _ in })
                .ignoresSafeArea()
                .accessibilityIdentifier("lab-photo")
            panels
            filmstrip
            LabSwitcher(model: model, visibleWidth: visibleWidth, benchResult: benchResult, bench: runBench)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 10)
            if model.jumping {
                Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { model.jumping = false }
                LabJump(model: model)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 140)
            }
            shortcuts
        }
        .environment(\.editorLayout, .canvas)
        .environment(targeted)
        .environment(clipping)
        .environment(transfer)
        .preferredColorScheme(.dark)
        .frame(minWidth: 1000, minHeight: 640)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
        .onAppear { transfer.browser = browser; model.normalize(); openSession(browser.selectedPhoto) }
        .onChange(of: browser.selectedPhoto) { _, url in lutPreview = nil; openSession(url) }
        .task {
            guard let size = LabBench.launchStyle else { return }
            // `-labBench S0|S1|S2`: one drag-speed run, then quit.
            try? await Task.sleep(for: .seconds(4))
            model.slider = LabSliderStyle(rawValue: size.lowercased()) ?? .s1
            model.layout = .l1
            model.openRight = DetailGroup.keys.contains(LabBench.key) ? .detail : .light
            try? await Task.sleep(for: .seconds(1))
            await LabBench.run(model: model, window: NSApp.keyWindow ?? NSApp.windows.first { $0.title == "Design Lab" })
            exit(0)
        }
    }

    /// The window's width less what the rail clusters cover.
    private var visibleWidth: Int {
        let covered = (model.leftWidth > 0 ? model.leftWidth + Self.margin : 0) + (model.rightWidth > 0 ? model.rightWidth + Self.margin : 0)
        return Int(max(windowSize.width - covered, 0).rounded())
    }

    private func openSession(_ url: URL?) {
        guard let url else { return }
        if sessions[url] == nil {
            let next = EditSession(photo: url, persists: false)
            if let values = launch.settings, !values.isEmpty { next.edit(DevelopSettings(values), label: "Launch settings") }
            sessions[url] = next
        }
    }

    private func runBench() {
        Task {
            benchResult = "running…"
            let window = NSApp.keyWindow ?? NSApp.windows.first { $0.title == "Design Lab" }
            benchResult = await LabBench.run(model: model, window: window)
        }
    }

    // MARK: Layout

    @ViewBuilder private var panels: some View {
        let animation: Animation = reduceMotion ? Motion.reduced : Motion.panelIn
        HStack(alignment: .top, spacing: 0) {
            if !model.leftItems.isEmpty {
                cluster(left: true).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.leftWidth = $0 }
            }
            Spacer(minLength: 0)
            cluster(left: false).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.rightWidth = $0 }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, Self.top)
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(animation, value: model.openRight)
        .animation(animation, value: model.openLeft)
        .onChange(of: model.leftItems.isEmpty) { _, empty in if empty { model.leftWidth = 0 } }
    }

    /// A rail on one edge with its open section beside it (toward the photo).
    private func cluster(left: Bool) -> some View {
        let items = left ? model.leftItems : model.rightItems
        let open = left ? model.openLeft : model.openRight
        let bottom: CGFloat = model.filmstrip == .today ? 96 + 2 * Self.margin : 56 + 2 * Self.margin
        let maxHeight = max(windowSize.height - Self.top - bottom, 200)
        return HStack(alignment: .top, spacing: 4) {
            if left { rail(items, open, left: true) }
            if let open, let session {
                LabPanel(
                    item: open, width: left ? Self.leftPanelWidth : Self.panelWidth, maxHeight: maxHeight, session: session,
                    lutPreview: $lutPreview, model: model, photo: browser.selectedPhoto, lutFolder: importer.lutFolder)
                    .transition(.opacity.combined(with: .offset(x: left ? -10 : 10)))
            }
            if !left { rail(items, open, left: false) }
        }
    }

    private func rail(_ items: [LabRailItem], _ open: LabRailItem?, left: Bool) -> some View {
        LabRail(items: items, open: open, settings: settings) { model.select($0, left: left) }
    }

    @ViewBuilder private var filmstrip: some View {
        if !browser.photos.isEmpty {
            switch model.filmstrip {
            case .today:
                VStack {
                    Spacer()
                    FilmstripView(browser: browser, sender: sender)
                        .floatingPanel()
                        .padding([.horizontal, .bottom], Self.margin)
                }
            case .slim:
                VStack {
                    Spacer()
                    LabSlimFilmstrip(browser: browser)
                        .floatingPanel()
                        .padding([.horizontal, .bottom], Self.margin)
                }
            case .hidden:
                VStack {
                    Spacer()
                    ZStack(alignment: .bottom) {
                        Color.clear.frame(height: revealFilmstrip ? 56 + 2 * Self.margin : 6)
                        if revealFilmstrip {
                            LabSlimFilmstrip(browser: browser)
                                .floatingPanel()
                                .padding([.horizontal, .bottom], Self.margin)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        let inside: Bool
                        if case .active = phase { inside = true } else { inside = false }
                        if inside != revealFilmstrip { withAnimation(reduceMotion ? Motion.reduced : Motion.panelIn) { revealFilmstrip = inside } }
                    }
                }
            }
        }
    }

    /// ⌘K opens the jump field; ⎋ closes it, then any open flyout.
    private var shortcuts: some View {
        Group {
            Button("Jump") { model.jumping.toggle() }.keyboardShortcut("k", modifiers: .command)
            Button("Close") {
                if model.jumping { model.jumping = false } else if model.layout == .l2 { model.closeAll() }
            }
            .keyboardShortcut(.cancelAction)
        }
        .opacity(0).frame(width: 0, height: 0).allowsHitTesting(false)
    }
}

/// The bar that switches layout, slider, filmstrip and the options, and shows the combination.
struct LabSwitcher: View {
    @Bindable var model: LabModel
    let visibleWidth: Int
    let benchResult: String?
    let bench: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Picker("Layout", selection: $model.layout) {
                    ForEach(LabLayout.allCases) { Text("\($0.code) \($0.title)").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                Picker("Slider", selection: $model.slider) {
                    ForEach(LabSliderStyle.allCases) { Text("\($0.code) \($0.title)").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                Picker("Filmstrip", selection: $model.filmstrip) {
                    ForEach(LabFilmstrip.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden().frame(width: 150)
            }
            HStack(spacing: 6) {
                chip("Relative drag", $model.relative)
                chip("Swipe", $model.swipe)
                chip("Scrub", $model.scrub)
                chip("Fine ⇧", $model.fine)
                chip("Haptic", $model.haptic)
                chip("Hide pointer", $model.hidePointer)
                chip("Effect tracks", $model.effectTracks)
                Divider().frame(height: 16)
                chip("Panels in right rail", $model.panelsInRail)
                Button("Drag test") { bench() }.controlSize(.small).help("Drags Exposure for 5 s and counts dropped frames")
            }
            .disabled(false)
            HStack(spacing: 10) {
                Text(model.code).font(.caption.monospaced()).accessibilityIdentifier("lab-code")
                Text("photo \(visibleWidth) pt").font(.caption.monospaced()).secondaryText()
                    .accessibilityIdentifier("lab-visible-width")
                if let benchResult { Text(benchResult).font(.caption.monospaced()).secondaryText() }
            }
        }
        .controlSize(.small)
        .padding(10)
        .floatingPanel()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lab-switcher")
    }

    private func chip(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(.button).font(.caption)
    }
}
#endif
