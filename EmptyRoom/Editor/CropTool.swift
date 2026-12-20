import AppKit
import EmptyRoomKit
import SwiftUI

extension FocusedValues {
    @Entry var cropModel: CropModel?
}

/// The shapes a crop window can be locked to.
enum CropAspect: String, CaseIterable, Identifiable {
    case original = "Original", free = "Free", square = "1:1", r45 = "4:5", r54 = "5:4", r32 = "3:2", r23 = "2:3", r169 = "16:9"
    var id: String { rawValue }

    /// Width / height, or nil when the window is free.
    func ratio(for imageSize: CGSize) -> Double? {
        switch self {
        case .original: imageSize.height > 0 ? imageSize.width / imageSize.height : nil
        case .free: nil
        case .square: 1
        case .r45: 4.0 / 5
        case .r54: 5.0 / 4
        case .r32: 3.0 / 2
        case .r23: 2.0 / 3
        case .r169: 16.0 / 9
        }
    }

    /// Fixed shapes turn with the photo; Original and Free follow it by themselves.
    var isFixed: Bool { self != .original && self != .free }
}

/// The crop tool's draft: the window, orientation and aspect being edited. Nothing reaches the
/// photo's history until `commit`, so Esc leaves the photo as it was.
@MainActor @Observable
final class CropModel {
    private(set) var isActive = false
    var frame = CropFrame.full(.zero)
    private(set) var orientation = CropOrientation()
    private(set) var aspect = CropAspect.original
    private var swapped = false
    var levelTool = false
    /// The draft shows the whole sensor rather than the camera's frame.
    private var sensorFrame = false
    private var cameraCrop: CameraCrop?
    private var sensorSize = CGSize.zero
    /// Set while a handle, the window or the angle slider is being dragged: the thirds grid shows.
    var showsGrid = false

    static let angleParameter = AdjustmentParameter(
        "CropAngle", "Angle", range: -CropFrame.maxAngle...CropFrame.maxAngle, step: 0.1, bigStep: 1, decimals: 1)

    var ratio: Double? { aspect.ratio(for: frame.imageSize).map { swapped ? 1 / $0 : $0 } }

    /// Starts editing `session`'s photo. Returns false when the photo can't be read or edited.
    @discardableResult
    func begin(_ session: EditSession) -> Bool {
        guard !session.isReadOnly, let raw = PhotoRenderer.shared.fullSize(at: session.photo) else { return false }
        orientation = CropOrientation(session.settings)
        cameraCrop = CameraCrop(at: session.photo)
        sensorSize = raw
        sensorFrame = cameraCrop != nil && CameraCrop.addressesSensor(session.settings)
        frame = CropFrame(session.settings, imageSize: orientation.orientedSize(baseSize))
        aspect = frame.isFull ? .original : .free
        swapped = false
        levelTool = false
        showsGrid = false
        isActive = true
        return true
    }

    func cancel() {
        isActive = false
        levelTool = false
        showsGrid = false
    }

    /// Writes the draft to the photo as one history step.
    func commit(_ session: EditSession, label: String = "Crop") {
        var settings = session.settings
        orientation.write(to: &settings)
        // Corners are fractions of the whole sensor: a frame drawn on the camera's frame moves onto it.
        if let cameraCrop, !sensorFrame, !frame.isFull {
            let sensor = orientation.orientedSize(sensorSize)
            let camera = orientation.orientedSize(cameraCrop.size(of: sensorSize, settings: .default))
            frame.placed(in: sensor, at: CameraCrop.origin(of: camera, in: sensor)).write(to: &settings)
        } else {
            frame.write(to: &settings, force: sensorFrame)
        }
        session.edit(settings, label: label)
        cancel()
    }

    func toggle(_ session: EditSession) {
        if isActive { cancel() } else { begin(session) }
    }

    /// `settings` as the render should show them while the tool is open: uncropped, with the draft orientation.
    func previewing(_ settings: DevelopSettings) -> DevelopSettings {
        var s = settings
        for key in CropFrame.keys { s.values[key] = nil }
        orientation.write(to: &s)
        if sensorFrame { s.values["HasCrop"] = .bool(true) }
        return s
    }

    private var baseSize: CGSize {
        sensorFrame ? sensorSize : cameraCrop?.size(of: sensorSize, settings: .default) ?? sensorSize
    }

    /// Back to the whole sensor: no crop, no angle, no turn, and the camera's aspect crop undone.
    func reset() {
        sensorFrame = cameraCrop != nil
        orientation = CropOrientation()
        frame = .full(baseSize)
        aspect = .original
        swapped = false
    }

    func select(_ new: CropAspect) {
        aspect = new
        swapped = false
        if let ratio { frame = frame.fitted(ratio: ratio) }
    }

    /// X: portrait ↔ landscape.
    func swapOrientation() {
        if aspect == .free {
            frame = frame.fitted(ratio: frame.size.height / frame.size.width)
        } else {
            swapped.toggle()
            if let ratio { frame = frame.fitted(ratio: ratio) }
        }
    }

    func rotateRight() { turn(orientation.rotatedRight, frame.rotatedRight) }
    func rotateLeft() { turn(orientation.rotatedLeft, frame.rotatedLeft) }
    func flipHorizontally() { turn(orientation.flippedHorizontally, frame.flippedHorizontally, swapsRatio: false) }

    private func turn(_ o: CropOrientation, _ f: CropFrame, swapsRatio: Bool = true) {
        orientation = o
        frame = f
        if swapsRatio, aspect.isFixed { swapped.toggle() }
    }

    func setAngle(_ degrees: Double) { frame = frame.straightened(to: degrees) }

    /// The angle slider moved: show the straighten grid until it stops.
    func slideAngle(_ degrees: Double) {
        setAngle(degrees)
        showsGrid = true
        hideGrid?.cancel()
        hideGrid = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.showsGrid = false
        }
    }
    @ObservationIgnored private var hideGrid: Task<Void, Never>?

    /// Rotates or flips the open photo directly, as one history step, when the tool is closed.
    func quick(_ session: EditSession, label: String, _ change: (CropModel) -> Void) {
        let wasActive = isActive
        if !wasActive, !begin(session) { return }
        change(self)
        if !wasActive { commit(session, label: label) }
    }
}

/// The frame, handles, dimming and controls over the photo while cropping.
struct CropOverlay: View {
    let model: CropModel
    let session: EditSession

    @State private var start: CropFrame?
    @State private var levelLine: (CGPoint, CGPoint)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let image = imageRect(in: geo.size)
            let k = image.width / max(model.frame.imageSize.width, 1)
            ZStack {
                dim(image: image, k: k)
                window(image: image, k: k)
                if model.levelTool { levelLayer(image: image, k: k) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .top) { controls.padding(.top, Spacing.window) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crop-overlay")
    }

    /// Where the photo sits in the view: fitted, centred, as `PhotoViewport.fit` places it.
    private func imageRect(in size: CGSize) -> CGRect {
        let image = model.frame.imageSize
        guard image.width > 0, image.height > 0 else { return .zero }
        let k = min(size.width / image.width, size.height / image.height)
        let w = image.width * k, h = image.height * k
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func viewPoint(_ p: CGPoint, _ image: CGRect, _ k: Double) -> CGPoint {
        CGPoint(x: image.minX + p.x * k, y: image.minY + p.y * k)
    }

    // MARK: Layers

    private func dim(image: CGRect, k: Double) -> some View {
        let corners = model.frame.corners.map { viewPoint($0, image, k) }
        return Canvas { ctx, size in
            var path = Path(CGRect(origin: .zero, size: size))
            path.move(to: corners[0])
            for c in corners.dropFirst() { path.addLine(to: c) }
            path.closeSubpath()
            ctx.fill(path, with: .color(.black.opacity(0.6)), style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
    }

    private func window(image: CGRect, k: Double) -> some View {
        let f = model.frame
        let w = f.size.width * k, h = f.size.height * k
        let center = viewPoint(f.center, image, k)
        // Thirds while moving the window; 8 × 8 while straightening.
        let lines = model.showsGrid ? (start == nil ? 8 : 3) : 0
        return ZStack {
            Color.clear
                .frame(width: w, height: h)
                .contentShape(Rectangle())
                .gesture(drag { start, t in model.frame = start.moved(by: CGSize(width: t.width / k, height: t.height / k)) })
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.commit(session) })
            Rectangle().strokeBorder(.white, lineWidth: 1).frame(width: w, height: h).allowsHitTesting(false)
            if lines > 0 { Grid(lines: lines).stroke(Color.white.opacity(0.4), lineWidth: 1).frame(width: w, height: h).allowsHitTesting(false) }
            ForEach(Self.handles, id: \.id) { handle in
                handleView(handle, size: CGSize(width: w, height: h), k: k)
            }
        }
        .frame(width: w, height: h)
        .rotationEffect(.degrees(-f.angle))
        .position(center)
        .overlay(alignment: .top) {
            if model.showsGrid, f.angle != 0 {
                Text(f.angle.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) + "°")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(.top, 60)
                    .accessibilityIdentifier("crop-angle-pill")
            }
        }
    }

    struct Handle { let x: Int, y: Int
        var id: String { "\(x),\(y)" }
        var isCorner: Bool { x != 0 && y != 0 }
        var position: FrameResizePosition {
            switch (x, y) {
            case (-1, -1): .topLeading
            case (1, -1): .topTrailing
            case (-1, 1): .bottomLeading
            case (1, 1): .bottomTrailing
            case (0, -1): .top
            case (0, 1): .bottom
            case (-1, 0): .leading
            default: .trailing
            }
        }
    }
    static let handles = [(-1, -1), (1, -1), (-1, 1), (1, 1), (0, -1), (0, 1), (-1, 0), (1, 0)].map { Handle(x: $0, y: $1) }

    private func handleView(_ handle: Handle, size: CGSize, k: Double) -> some View {
        ZStack {
            if handle.isCorner {
                CornerMark(sx: handle.x, sy: handle.y).stroke(.white, lineWidth: 3)
            } else {
                Rectangle().fill(.white)
                    .frame(width: handle.x == 0 ? 24 : 3, height: handle.y == 0 ? 24 : 3)
            }
        }
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
        .pointerStyle(.frameResize(position: handle.position))
        .gesture(drag { start, t in
            model.frame = start.resized(
                handle: (handle.x, handle.y), by: CGSize(width: t.width / k, height: t.height / k), ratio: model.ratio)
        })
        .offset(x: Double(handle.x) * size.width / 2, y: Double(handle.y) * size.height / 2)
        .accessibilityElement()
        .accessibilityLabel("Crop handle")
        .accessibilityIdentifier("crop-handle-\(handle.id)")
    }

    /// A drag in view points, applied to the window as it was when the drag began.
    private func drag(_ change: @escaping (CropFrame, CGSize) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { g in
                if start == nil { start = model.frame; model.showsGrid = true }
                if let start { change(start, g.translation) }
            }
            .onEnded { _ in start = nil; model.showsGrid = false }
    }

    private func levelLayer(image: CGRect, k: Double) -> some View {
        ZStack {
            Color.white.opacity(0.001)
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .local)
                    .onChanged { g in levelLine = (g.startLocation, g.location) }
                    .onEnded { g in
                        levelLine = nil
                        let a = CGPoint(x: (g.startLocation.x - image.minX) / k, y: (g.startLocation.y - image.minY) / k)
                        let b = CGPoint(x: (g.location.x - image.minX) / k, y: (g.location.y - image.minY) / k)
                        guard hypot(b.x - a.x, b.y - a.y) > 8 else { return }
                        model.setAngle(CropFrame.levelAngle(from: a, to: b))
                        model.levelTool = false
                    })
            if let (a, b) = levelLine {
                Path { p in p.move(to: a); p.addLine(to: b) }.stroke(Color.accentColor, lineWidth: 2)
            }
        }
        .accessibilityIdentifier("crop-level-layer")
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(CropAspect.allCases) { a in
                        Button(a.rawValue) { model.select(a) }
                    }
                } label: {
                    Text(model.aspect.rawValue)
                }
                .menuStyle(.button)
                .fixedSize()
                .accessibilityLabel("Aspect ratio")
                .accessibilityValue(model.aspect.rawValue)
                .accessibilityIdentifier("crop-aspect")
                tool("arrow.left.arrow.right", "Swap orientation (X)", "crop-swap") { model.swapOrientation() }
                Divider().frame(height: 18)
                tool("rotate.left", "Rotate left (⌘[)", "crop-rotate-left") { model.rotateLeft() }
                tool("rotate.right", "Rotate right (⌘])", "crop-rotate-right") { model.rotateRight() }
                tool("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontal", "crop-flip") {
                    model.flipHorizontally()
                }
                tool("level", "Level: draw along the horizon", "crop-level", on: model.levelTool) {
                    model.levelTool.toggle()
                }
                Divider().frame(height: 18)
                Button("Reset") { model.reset() }
                    .accessibilityIdentifier("crop-reset")
                    .help("Reset crop to the whole sensor")
                Button("Cancel") { model.cancel() }
                    .accessibilityIdentifier("crop-cancel")
                    .help("Cancel (⎋)")
                Button("Done") { model.commit(session) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("crop-apply")
                    .help("Apply (⏎)")
            }
            SliderRow(
                parameter: CropModel.angleParameter, value: model.frame.angle, defaultValue: 0, isSet: model.frame.angle != 0,
                onChange: { model.slideAngle($0) }, onReset: { model.setAngle(0) })
                .frame(width: 300)
        }
        .padding(12)
        .floatingPanel()
    }

    private func tool(
        _ symbol: String, _ help: String, _ id: String, on: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 28, height: 24)
                .background(on ? Color.accentColor.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(id)
    }
}

private nonisolated struct CornerMark: Shape {
    let sx: Int, sy: Int
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: CGPoint(x: c.x - Double(sx) * 16, y: c.y))
        p.addLine(to: c)
        p.addLine(to: CGPoint(x: c.x, y: c.y - Double(sy) * 16))
        return p
    }
}

/// `lines` × `lines` evenly spaced lines inside the rectangle (the thirds grid is 3 × 3 cells).
private nonisolated struct Grid: Shape {
    let lines: Int
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 1..<lines {
            let t = Double(i) / Double(lines)
            p.move(to: CGPoint(x: rect.minX + rect.width * t, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + rect.width * t, y: rect.maxY))
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * t))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * t))
        }
        return p
    }
}
