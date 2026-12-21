#if DEBUG
import EmptyRoomKit
import SwiftUI

/// Reads and writes one adjustment slider for the Lab's rows. The same rules as the shipped
/// `AdjustmentsView` (white balance pins both of its sliders), kept apart so that view is untouched.
struct LabEdit {
    @Binding var settings: DevelopSettings
    let asShot: (temperature: Double, tint: Double)?
    var detailDefaults: DetailGroup.Defaults?
    let model: LabModel

    func defaultValue(_ p: AdjustmentParameter) -> Double {
        switch p.key {
        case WhiteBalanceGroup.temperature: asShot?.temperature ?? p.defaultValue
        case WhiteBalanceGroup.tint: asShot?.tint ?? p.defaultValue
        default: detailDefaults?[p.key] ?? p.defaultValue
        }
    }

    func value(_ p: AdjustmentParameter) -> Double { settings.number(p.key).map(p.clamped) ?? defaultValue(p) }

    func set(_ p: AdjustmentParameter, _ v: Double) {
        if p.key == WhiteBalanceGroup.temperature || p.key == WhiteBalanceGroup.tint {
            for q in LabRailItem.group("whiteBalance").parameters {
                settings.values[q.key] = .number(q.key == p.key ? v : value(q))
            }
            settings.values[WhiteBalanceGroup.mode] = .string(WhiteBalanceGroup.custom)
        } else if v == defaultValue(p) {
            settings.values[p.key] = nil
        } else {
            settings.values[p.key] = .number(v)
        }
    }

    func reset(_ p: AdjustmentParameter) {
        settings.values[p.key] = nil
        if p.key == WhiteBalanceGroup.temperature || p.key == WhiteBalanceGroup.tint,
           settings.values[WhiteBalanceGroup.temperature] == nil, settings.values[WhiteBalanceGroup.tint] == nil {
            settings.values[WhiteBalanceGroup.mode] = nil
        }
    }

    @ViewBuilder func row(_ p: AdjustmentParameter) -> some View {
        Group {
            if model.slider == .s0 {
                LabLegacySliderRow(
                    parameter: p, value: value(p), defaultValue: defaultValue(p), isSet: settings.values[p.key] != nil,
                    onChange: { set(p, $0) }, onReset: { reset(p) })
            } else {
                LabSlider(
                    parameter: p, kind: model.slider == .s1 ? .line : .bar, value: value(p), defaultValue: defaultValue(p),
                    isSet: settings.values[p.key] != nil, options: model.options,
                    focusNonce: model.focusKey == p.key ? model.focusNonce : nil,
                    onChange: { set(p, $0) }, onReset: { reset(p) })
                    .frame(height: 24)
            }
        }
        .id(p.key)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if p.key == LabBench.key { model.benchRowFrame = frame }
        }
    }
}

/// The icons of one rail. A dot says the section holds a changed value.
struct LabRail: View {
    let items: [LabRailItem]
    let open: LabRailItem?
    let settings: DevelopSettings
    let select: (LabRailItem) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ForEach(items) { item in
                Button { select(item) } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15))
                        .frame(width: 34, height: 34)
                        .background(open == item ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(alignment: .topTrailing) {
                            if item.isChanged(in: settings) {
                                Circle().fill(Color.accentColor).frame(width: 6, height: 6).padding(4)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityIdentifier("lab-rail-\(item.rawValue)")
            }
        }
        .padding(5)
        .floatingPanel(width: 44)
    }
}

/// One section opened beside a rail: an adjustment section sized to its content, or today's
/// History or Snapshots view.
struct LabPanel: View {
    let item: LabRailItem
    let width: CGFloat
    let maxHeight: CGFloat
    let session: EditSession
    @Binding var lutPreview: DevelopSettings?
    let model: LabModel
    let photo: URL?
    let lutFolder: URL

    @State private var contentHeight: CGFloat = 240
    @State private var asShot: (temperature: Double, tint: Double)?
    @State private var detailDefaults: DetailGroup.Defaults?
    @Environment(TargetedAdjustment.self) private var targeted

    private var settings: Binding<DevelopSettings> {
        Binding(get: { session.settings }, set: { session.edit($0) })
    }

    var body: some View {
        Group {
            switch item {
            case .history: panelView(HistoryView(session: session))
            case .snapshots: panelView(SnapshotsView(session: session).padding(8))
            default: adjustments
            }
        }
        .accessibilityIdentifier("lab-panel-\(item.rawValue)")
    }

    private func panelView(_ content: some View) -> some View {
        VStack(spacing: 4) {
            Text(item.title).font(.caption.weight(.semibold)).secondaryText()
                .frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], 12)
            content
        }
        .frame(maxHeight: min(420, maxHeight))
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel(width: width)
    }

    private var adjustments: some View {
        let edit = LabEdit(settings: settings, asShot: asShot, detailDefaults: detailDefaults, model: model)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(item.blocks, id: \.self) { block in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(block.title).font(.caption.weight(.semibold)).secondaryText().frame(height: 20)
                            blockBody(block, edit)
                        }
                    }
                }
                .frame(width: width - 20, alignment: .leading)
                .clipped()
                .padding(10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(contentHeight, maxHeight))
            .task(id: model.focusNonce) {
                guard let key = model.focusKey, model.focusNonce > 0 else { return }
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(key, anchor: .center)
            }
        }
        .floatingPanel(width: width)
        .task(id: photo) {
            guard let photo else { asShot = nil; detailDefaults = nil; return }
            asShot = await Task.detached { PhotoRenderer.shared.asShotWhiteBalance(at: photo) }.value
            detailDefaults = await Task.detached { PhotoRenderer.shared.detailDefaults(at: photo) }.value
        }
    }

    @ViewBuilder private func blockBody(_ block: LabBlock, _ edit: LabEdit) -> some View {
        switch block {
        case let .sliders(_, keys):
            ForEach(keys.compactMap { LabParameters.byKey[$0] }) { edit.row($0) }
        case .toneCurve:
            ToneCurveEditor(settings: settings, photo: photo)
            ForEach(LabRailItem.group("toneCurve").parameters) { edit.row($0) }
        case .whiteBalance:
            Picker("White Balance", selection: whiteBalanceMode) {
                Text("As Shot").tag(WhiteBalanceGroup.asShot)
                Text("Custom").tag(WhiteBalanceGroup.custom)
            }
            .pickerStyle(.segmented).labelsHidden()
            ForEach(LabRailItem.group("whiteBalance").parameters) { edit.row($0) }
        case .mixer:
            mixer(edit)
        case .grading:
            grading(edit)
        case .lut:
            LUTPicker(settings: settings, preview: $lutPreview, folder: lutFolder)
            if settings.wrappedValue.string(LUTGroup.file) != nil {
                ForEach(LabRailItem.group("lut").parameters) { edit.row($0) }
            }
        }
    }

    private func mixer(_ edit: LabEdit) -> some View {
        @Bindable var targeted = targeted
        let isGray = settings.wrappedValue.values[ColorMixerGroup.grayscale] == .bool(true)
        return VStack(spacing: 4) {
            Picker("Channel", selection: $targeted.channel) {
                ForEach(ColorMixerGroup.Channel.allCases) { Text($0.shortTitle).accessibilityLabel($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack {
                Toggle("Black & White", isOn: Binding(
                    get: { isGray },
                    set: { settings.wrappedValue.values[ColorMixerGroup.grayscale] = $0 ? .bool(true) : nil }))
                    .font(.caption).toggleStyle(.checkbox)
                Spacer()
                Toggle(isOn: $targeted.active) { Image(systemName: "scope") }
                    .toggleStyle(.button).controlSize(.small)
                    .help("Targeted adjustment: drag up or down on the photo to change the color under the pointer")
            }
            ForEach(ColorMixerGroup.parameters(for: targeted.channel)) { edit.row($0) }
        }
    }

    @State private var region = ColorGradingGroup.Region.shadows

    private func grading(_ edit: LabEdit) -> some View {
        let s = settings.wrappedValue
        return VStack(spacing: 4) {
            Picker("Region", selection: $region) {
                ForEach(ColorGradingGroup.Region.allCases) { Text($0.title).font(.caption).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            ColorWheel(
                hue: s.number(region.hueKey) ?? 0, saturation: s.number(region.saturationKey) ?? 0,
                onChange: { hue, sat in
                    settings.wrappedValue.values[region.hueKey] = hue.rounded() == 0 ? nil : .number(hue.rounded())
                    settings.wrappedValue.values[region.saturationKey] = sat.rounded() == 0 ? nil : .number(sat.rounded())
                })
                .frame(width: 140, height: 140).padding(.vertical, 4)
            ForEach(region.parameters) { edit.row($0) }
            edit.row(ColorGradingGroup.blending)
            edit.row(ColorGradingGroup.balance)
        }
    }

    private var whiteBalanceMode: Binding<String> {
        Binding(
            get: { settings.wrappedValue.string(WhiteBalanceGroup.mode) ?? WhiteBalanceGroup.asShot },
            set: { mode in
                if mode == WhiteBalanceGroup.asShot {
                    for k in [WhiteBalanceGroup.mode, WhiteBalanceGroup.temperature, WhiteBalanceGroup.tint] {
                        settings.wrappedValue.values[k] = nil
                    }
                } else {
                    settings.wrappedValue.values[WhiteBalanceGroup.mode] = .string(mode)
                }
            })
    }
}

/// ⌘K: type part of a slider's name, ⏎ opens its section and focuses it.
struct LabJump: View {
    let model: LabModel
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    private var results: [LabJumpEntry] { Array(LabJumpEntry.matches(query).prefix(8)) }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Jump to a slider", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(12)
                .focused($focused)
                .onSubmit { if results.indices.contains(selected) { model.jump(to: results[selected]) } }
                .onKeyPress(.downArrow) { selected = min(selected + 1, max(results.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { selected = max(selected - 1, 0); return .handled }
                .onKeyPress(.escape) { model.jumping = false; return .handled }
                .onChange(of: query) { selected = 0 }
                .accessibilityIdentifier("lab-jump-field")
            if !results.isEmpty {
                Divider()
                ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                    HStack {
                        Text(entry.label)
                        Spacer()
                        Text(entry.detail).font(.caption).secondaryText()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(index == selected ? Color.accentColor.opacity(0.35) : .clear)
                    .contentShape(Rectangle())
                    .onTapGesture { model.jump(to: entry) }
                }
            }
        }
        .floatingPanel(width: 380)
        .task { try? await Task.sleep(for: .milliseconds(80)); focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lab-jump")
    }
}

/// The 56 pt filmstrip: smaller thumbnails and no file names.
struct LabSlimFilmstrip: View {
    let browser: BrowserModel

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 4) {
                ForEach(browser.photos) { photo in
                    SlimCell(browser: browser, photo: photo)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .frame(height: 56)
        .accessibilityIdentifier("lab-filmstrip-slim")
    }

    private struct SlimCell: View {
        let browser: BrowserModel
        let photo: Photo
        @State private var image: CGImage?

        var body: some View {
            let selected = browser.selection.contains(photo.url)
            ZStack {
                Color.white.opacity(0.06)
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            }
            .frame(width: 66, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(3)
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: selected ? 2 : 0) }
            .contentShape(Rectangle())
            .onTapGesture { browser.select(photo.url) }
            .task(id: photo.url) { image = await browser.thumbnail(for: photo.url) }
        }
    }
}
#endif
