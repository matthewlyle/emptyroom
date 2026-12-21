import EmptyRoomKit
import SwiftUI

/// The tone curve's point editor: a channel picker and a square plot of the curve over the photo's
/// histogram. Click adds a point, drag moves it, double-click or dragging it off the plot removes it.
struct ToneCurveEditor: View {
    @Binding var settings: DevelopSettings
    let photo: URL?

    enum Channel: String, CaseIterable, Identifiable {
        case rgb = "RGB", red = "Red", green = "Green", blue = "Blue"
        var id: String { rawValue }
        var key: String {
            switch self {
            case .rgb: ToneCurveGroup.rgb
            case .red: ToneCurveGroup.red
            case .green: ToneCurveGroup.green
            case .blue: ToneCurveGroup.blue
            }
        }
        var color: Color {
            switch self {
            case .rgb: .white
            case .red: .red
            case .green: .green
            case .blue: .blue
            }
        }
    }

    @State private var channel = Channel.rgb
    @State private var histogram: Histogram?
    /// The point being dragged, or nil between drags.
    @State private var dragging: Int?
    @State private var removedInDrag = false
    /// Where the pointer was at the last drag event, in curve units, so a drag moves the point by
    /// the pointer's travel (⇧: a fifth of it) instead of snapping it under the pointer.
    @State private var lastPointer = CGPoint.zero
    @State private var onDiagonal = false
    /// Where and when the last press began; a second press on a point inside the system's
    /// double-click interval removes it.
    @State private var lastPress: (time: Date, location: CGPoint)?

    private var curve: PointCurve { PointCurve(settings.values[channel.key]) }
    private let pointRadius: CGFloat = 4

    var body: some View {
        VStack(spacing: 6) {
            Picker("Channel", selection: $channel) {
                ForEach(Channel.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .accessibilityIdentifier("tone-curve-channel")
            plot
                .aspectRatio(1, contentMode: .fit)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(channel.rawValue) curve, \(curve.points.count) points")
                .accessibilityIdentifier("tone-curve-plot")
        }
        .padding(.bottom, 4)
        .task(id: photo) {
            guard let photo else { histogram = nil; return }
            histogram = await Task.detached {
                PhotoRenderer.shared.embeddedPreview(at: photo).flatMap { Histogram($0) }
            }.value
        }
    }

    private var plot: some View {
        GeometryReader { geo in
            let side = geo.size.width
            ZStack {
                Canvas { ctx, size in draw(ctx, size) }
                    .frame(width: side, height: side)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag(to: $0.location, side: side) }
                        .onEnded { _ in dragging = nil; removedInDrag = false })
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func hitRadius(_ side: CGFloat) -> CGFloat { 10 / side * 255 }

    /// View coordinates to curve units (0…255, y up).
    private func unit(_ p: CGPoint, _ side: CGFloat) -> CGPoint {
        CGPoint(x: p.x / side * 255, y: (1 - p.y / side) * 255)
    }

    private func drag(to location: CGPoint, side: CGFloat) {
        guard !removedInDrag else { return }
        var c = curve
        let p = unit(location, side)
        if dragging == nil {
            let now = Date()
            let hit = c.hit(p, radius: hitRadius(side))
            let isDoubleClick = lastPress.map {
                now.timeIntervalSince($0.time) < NSEvent.doubleClickInterval && hypot($0.location.x - location.x, $0.location.y - location.y) < 6
            } ?? false
            lastPress = (now, location)
            if let hit, isDoubleClick {
                c.remove(hit)
                removedInDrag = true
                store(c)
                return
            }
            dragging = hit ?? c.insert(p)
            if dragging == nil { return }
            lastPointer = p
            onDiagonal = dragging.map { isOnDiagonal(c.points[$0]) } ?? false
        }
        guard let i = dragging else { return }
        let travel = NSEvent.modifierFlags.contains(.shift) ? 0.2 : 1.0
        let target = CGPoint(x: c.points[i].x + (p.x - lastPointer.x) * travel,
                             y: c.points[i].y + (p.y - lastPointer.y) * travel)
        lastPointer = p
        let slack: CGFloat = 16
        let outside = location.x < -slack || location.x > side + slack || location.y < -slack || location.y > side + slack
        if outside, i > 0, i < c.points.count - 1 {
            c.remove(i)
            dragging = nil
            removedInDrag = true
        } else {
            let moved = c.move(i, to: target)
            let now = isOnDiagonal(moved)
            if now && !onDiagonal { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            onDiagonal = now
        }
        store(c)
    }

    /// A point back on the identity line (within 1 unit of 255).
    private func isOnDiagonal(_ p: CGPoint) -> Bool { abs(p.x - p.y) < 1 }

    private func store(_ c: PointCurve) {
        settings.values[channel.key] = c.jsonValue
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.fill(Path(rect), with: .color(.black.opacity(0.35)))
        if let histogram {
            let bins: [(Color, [Float])] = channel == .rgb
                ? [(.red, histogram.red), (.green, histogram.green), (.blue, histogram.blue)]
                : [(channel.color, { switch channel {
                    case .red: histogram.red
                    case .green: histogram.green
                    default: histogram.blue
                    } }())]
            for (color, values) in bins {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (i, v) in values.enumerated() {
                    path.addLine(to: CGPoint(x: CGFloat(i) / 255 * size.width, y: size.height * (1 - CGFloat(v) * 0.9)))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                ctx.fill(path, with: .color(color.opacity(channel == .rgb ? 0.22 : 0.3)))
            }
        }
        var grid = Path()
        for i in 1..<4 {
            let t = CGFloat(i) / 4
            grid.move(to: CGPoint(x: t * size.width, y: 0)); grid.addLine(to: CGPoint(x: t * size.width, y: size.height))
            grid.move(to: CGPoint(x: 0, y: t * size.height)); grid.addLine(to: CGPoint(x: size.width, y: t * size.height))
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.12)), lineWidth: 0.5)
        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: size.height)); diagonal.addLine(to: CGPoint(x: size.width, y: 0))
        ctx.stroke(diagonal, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

        let c = curve
        let f = c.evaluator()
        var line = Path()
        for i in 0...128 {
            let x = Double(i) / 128
            let p = CGPoint(x: x * size.width, y: (1 - f(x)) * size.height)
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        ctx.stroke(line, with: .color(channel == .rgb ? .white : channel.color), lineWidth: 1.5)
        for pt in c.points {
            let center = CGPoint(x: pt.x / 255 * size.width, y: (1 - pt.y / 255) * size.height)
            let dot = Path(ellipseIn: CGRect(x: center.x - pointRadius, y: center.y - pointRadius,
                                             width: pointRadius * 2, height: pointRadius * 2))
            ctx.fill(dot, with: .color(.white))
            ctx.stroke(dot, with: .color(.black.opacity(0.5)), lineWidth: 1)
        }
    }
}
