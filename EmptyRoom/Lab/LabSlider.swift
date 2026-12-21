#if DEBUG
import AppKit
import EmptyRoomKit
import SwiftUI

struct LabSliderOptions: Equatable {
    var relative = true, swipe = true, scrub = true, fine = true, haptic = true, hidePointer = false, effectTracks = true
}

enum LabSliderKind { case line, bar }

/// What a track shows for the keys whose effect is a color: temperature, tint, hue and saturation.
enum LabTracks {
    private static let bandColors: [String: NSColor] = [
        "Red": .systemRed, "Orange": .systemOrange, "Yellow": .systemYellow, "Green": .systemGreen,
        "Aqua": .systemTeal, "Blue": .systemBlue, "Purple": .systemPurple, "Magenta": NSColor(red: 0.9, green: 0.2, blue: 0.75, alpha: 1),
    ]

    static func colors(for key: String) -> [NSColor]? {
        switch key {
        case WhiteBalanceGroup.temperature:
            return [NSColor(red: 0.25, green: 0.5, blue: 0.95, alpha: 1), NSColor(white: 0.9, alpha: 1), NSColor(red: 0.98, green: 0.7, blue: 0.2, alpha: 1)]
        case WhiteBalanceGroup.tint:
            return [NSColor(red: 0.3, green: 0.8, blue: 0.35, alpha: 1), NSColor(white: 0.6, alpha: 1), NSColor(red: 0.9, green: 0.25, blue: 0.8, alpha: 1)]
        case "vibrance", "saturation":
            return [NSColor(white: 0.5, alpha: 1), NSColor(red: 0.95, green: 0.3, blue: 0.4, alpha: 1)]
        default: break
        }
        let band = ColorMixerGroup.bands.first { key.hasSuffix($0) }
        if key.hasPrefix(ColorMixerGroup.Channel.hue.rawValue) {
            return rainbow(around: band)
        }
        if key.hasPrefix(ColorMixerGroup.Channel.saturation.rawValue) {
            return [NSColor(white: 0.5, alpha: 1), band.flatMap { bandColors[$0] } ?? .systemRed]
        }
        if key.hasSuffix("Hue") { return rainbow(around: nil) }
        if key.hasSuffix("Saturation") { return [NSColor(white: 0.5, alpha: 1), .systemPink] }
        return nil
    }

    private static func rainbow(around band: String?) -> [NSColor] {
        // Grading hue runs 0…360°; a mixer band's hue slider shifts toward its neighbours.
        guard band == nil else {
            let i = ColorMixerGroup.bands.firstIndex(of: band!)!
            let n = ColorMixerGroup.bands.count
            return [ColorMixerGroup.bands[(i + n - 1) % n], band!, ColorMixerGroup.bands[(i + 1) % n]].compactMap { bandColors[$0] }
        }
        return stride(from: 0.0, through: 360.0, by: 60).map {
            let c = ColorGradingGroup.hueSwatch($0)
            return NSColor(displayP3Red: c.r, green: c.g, blue: c.b, alpha: 1)
        }
    }
}

/// A number the pointer can scrub. Click edits; with scrubbing on, a drag changes the value instead.
final class LabValueField: NSTextField {
    var scrubEnabled = false
    var onScrubBegin: () -> Void = {}
    var onScrub: (_ dx: CGFloat, _ fine: Bool) -> Void = { _, _ in }
    var onScrubEnd: () -> Void = {}

    override func mouseDown(with event: NSEvent) {
        guard scrubEnabled else { return beginEditing() }
        let startX = event.locationInWindow.x
        var moved = false
        var lastX = startX
        onScrubBegin()
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            if !moved && abs(next.locationInWindow.x - startX) < 3 { continue }
            moved = true
            onScrub(next.locationInWindow.x - lastX, next.modifierFlags.contains(.shift))
            lastX = next.locationInWindow.x
        }
        onScrubEnd()
        if !moved { beginEditing() }
    }

    private func beginEditing() {
        isEditable = true
        isSelectable = true
        window?.makeFirstResponder(self)
        currentEditor()?.selectAll(nil)
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        isEditable = false
        isSelectable = false
    }
}

/// S1 "Line" and S2 "Bar": one AppKit control, so it can see two-finger scrolls, the pressure of a
/// trackpad click's haptics and the pointer, none of which a SwiftUI row can.
final class LabSliderView: NSView, NSTextFieldDelegate {
    var parameter: AdjustmentParameter { didSet { needsDisplay = true; needsLayout = true; setAccessibilityIdentifier("lab-slider-\(parameter.key)") } }
    var kind: LabSliderKind { didSet { needsDisplay = true; needsLayout = true } }
    var options = LabSliderOptions() { didSet { field.scrubEnabled = options.scrub; needsDisplay = true } }
    var defaultValue = 0.0 { didSet { needsDisplay = true } }
    var isSet = false { didSet { needsDisplay = true; refreshField() } }
    var onChange: (Double) -> Void = { _ in }
    var onReset: () -> Void = {}
    var lastFocusNonce = 0

    private(set) var value = Double.nan
    /// The value before snapping to the parameter's decimals, so a slow drag or swipe still adds up.
    private var live = 0.0
    private var hovering = false
    private var pointerHidden = false
    private var pointerStart = CGPoint.zero
    private var lastDragX: CGFloat = 0
    private let field = LabValueField()

    private enum Axis { case horizontal, vertical }
    /// One two-finger gesture is one stream across every row, momentum included.
    private static var axis: Axis?
    private static var accumulated = CGSize.zero

    init(parameter: AdjustmentParameter, kind: LabSliderKind) {
        self.parameter = parameter
        self.kind = kind
        super.init(frame: .zero)
        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = false
        field.isSelectable = false
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(commitField)
        field.onScrubBegin = { [unowned self] in live = value; beginPointerHide() }
        field.onScrub = { [unowned self] dx, fine in
            move(by: Double(dx) / 250 * (parameter.range.upperBound - parameter.range.lowerBound) * (fine && options.fine ? 0.1 : 1))
        }
        field.onScrubEnd = { [unowned self] in endPointerHide() }
        addSubview(field)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityIdentifier("lab-slider-\(parameter.key)")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 24) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Model

    func update(value new: Double) {
        guard new != value else { return }
        value = new
        live = new
        refreshField()
        needsDisplay = true
    }

    private func refreshField() {
        guard field.currentEditor() == nil else { return }
        field.stringValue = String(format: "%.\(parameter.decimals)f", value)
        field.textColor = isSet ? .labelColor : .secondaryLabelColor
        setAccessibilityLabel(parameter.label)
        setAccessibilityValue(field.stringValue)
    }

    private func snap(_ v: Double) -> Double {
        let p = pow(10, Double(parameter.decimals))
        return parameter.clamped((v * p).rounded() / p)
    }

    private var span: Double { parameter.range.upperBound - parameter.range.lowerBound }

    private func fraction(_ v: Double) -> Double { (v - parameter.range.lowerBound) / span }

    /// Moves the unsnapped value by `delta` and reports the snapped result when it changed.
    private func move(by delta: Double) { set(live + delta) }

    private func set(_ unsnapped: Double) {
        live = parameter.clamped(unsnapped)
        let next = snap(live)
        guard next != value else { return }
        if options.haptic {
            let lo = parameter.range.lowerBound, hi = parameter.range.upperBound
            let crossed = (value < defaultValue && next >= defaultValue) || (value > defaultValue && next <= defaultValue)
            let ended = (next == hi && value != hi) || (next == lo && value != lo)
            if crossed || ended { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        value = next
        refreshField()
        needsDisplay = true
        onChange(next)
    }

    // MARK: Geometry

    private static let valueWidth: CGFloat = 40
    private static let trackStart: CGFloat = 76

    /// What a relative drag measures against: the track of a Line, the whole bar of a Bar.
    private var trackRect: NSRect {
        switch kind {
        case .line: NSRect(x: Self.trackStart, y: 0, width: max(bounds.width - Self.trackStart - Self.valueWidth - 4, 20), height: bounds.height)
        case .bar: bounds
        }
    }

    private var thumbInset: CGFloat { kind == .line ? 7 : 0 }

    private func x(for v: Double) -> CGFloat {
        let t = trackRect
        return t.minX + thumbInset + (t.width - 2 * thumbInset) * CGFloat(fraction(v))
    }

    private func valueAt(x: CGFloat) -> Double {
        let t = trackRect
        let f = min(max((x - t.minX - thumbInset) / max(t.width - 2 * thumbInset, 1), 0), 1)
        return parameter.range.lowerBound + Double(f) * span
    }

    override func layout() {
        super.layout()
        let width = Self.valueWidth
        field.frame = NSRect(x: bounds.maxX - width - (kind == .bar ? 8 : 0), y: (bounds.height - 16) / 2, width: width, height: 16)
        refreshField()
    }

    // MARK: Drawing

    private var focused: Bool { window?.firstResponder === self }

    override func draw(_ dirtyRect: NSRect) {
        let hi = bounds.insetBy(dx: 0, dy: 1)
        if hovering || focused {
            NSColor.white.withAlphaComponent(focused ? 0.09 : 0.07).setFill()
            NSBezierPath(roundedRect: hi, xRadius: 6, yRadius: 6).fill()
        }
        let gradient = options.effectTracks ? LabTracks.colors(for: parameter.key).flatMap { NSGradient(colors: $0) } : nil
        let font = NSFont.systemFont(ofSize: 11)
        let labelColor: NSColor = isSet ? .labelColor : .secondaryLabelColor
        let truncate = NSMutableParagraphStyle()
        truncate.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: labelColor, .paragraphStyle: truncate]
        let labelRect = NSRect(x: 10, y: 0, width: kind == .line ? Self.trackStart - 14 : bounds.width - Self.valueWidth - 28, height: bounds.height)
        let textY = (bounds.height - font.boundingRectForFont.height) / 2 + 1
        let accent = NSColor.controlAccentColor
        let tx = x(for: value), dx = x(for: defaultValue)
        switch kind {
        case .line:
            if isSet {
                accent.setFill()
                NSBezierPath(ovalIn: NSRect(x: 2, y: bounds.midY - 2, width: 4, height: 4)).fill()
            }
            (parameter.label as NSString).draw(in: labelRect.offsetBy(dx: 0, dy: textY), withAttributes: attrs)
            let t = trackRect
            let bar = NSRect(x: t.minX, y: bounds.midY - 2, width: t.width, height: 4)
            let path = NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2)
            if let gradient {
                gradient.draw(in: path, angle: 0)
            } else {
                NSColor.white.withAlphaComponent(0.18).setFill()
                path.fill()
                let lo = min(tx, dx), hiX = max(tx, dx)
                if hiX - lo > 0.5 {
                    accent.setFill()
                    NSBezierPath(roundedRect: NSRect(x: lo, y: bar.minY, width: hiX - lo, height: 4), xRadius: 2, yRadius: 2).fill()
                }
            }
            let thumb = NSRect(x: tx - 7, y: bounds.midY - 7, width: 14, height: 14)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 1.5
            shadow.shadowOffset = NSSize(width: 0, height: -0.5)
            shadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: thumb).fill()
            NSGraphicsContext.restoreGraphicsState()
            if focused {
                accent.setStroke()
                let ring = NSBezierPath(ovalIn: thumb.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 2
                ring.stroke()
            }
        case .bar:
            let bar = bounds.insetBy(dx: 0, dy: 1)
            let path = NSBezierPath(roundedRect: bar, xRadius: 6, yRadius: 6)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            if let gradient {
                gradient.draw(in: bar, angle: 0)
                NSColor.black.withAlphaComponent(0.4).setFill()
                bar.fill()
                // The marker sits where the value is: the gradient says what it does.
                NSColor.white.setFill()
                NSRect(x: tx - 1, y: bar.minY, width: 2, height: bar.height).fill()
            } else {
                NSColor.white.withAlphaComponent(0.10).setFill()
                bar.fill()
                accent.withAlphaComponent(0.6).setFill()
                NSRect(x: min(tx, dx), y: bar.minY, width: abs(tx - dx), height: bar.height).fill()
                if fraction(defaultValue) > 0.01, fraction(defaultValue) < 0.99 {
                    NSColor.white.withAlphaComponent(0.35).setFill()
                    NSRect(x: dx - 0.5, y: bar.minY, width: 1, height: bar.height).fill()
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            if focused {
                accent.setStroke()
                path.lineWidth = 2
                path.stroke()
            }
            (parameter.label as NSString).draw(in: labelRect.offsetBy(dx: 0, dy: textY), withAttributes: attrs)
        }
    }

    // MARK: Hover, focus

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        live = value
        if event.clickCount == 2 { onReset(); return }
        if !options.relative { set(valueAt(x: convert(event.locationInWindow, from: nil).x)) }
        pointerStart = NSEvent.mouseLocation
        lastDragX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        beginPointerHide()
        let fine = options.fine && event.modifierFlags.contains(.shift)
        let dx = event.locationInWindow.x - lastDragX
        lastDragX = event.locationInWindow.x
        if options.relative || fine {
            let width = Double(trackRect.width - 2 * thumbInset)
            move(by: Double(dx) / max(width, 1) * span * (fine ? 0.1 : 1))
        } else {
            set(valueAt(x: convert(event.locationInWindow, from: nil).x))
        }
    }

    override func mouseUp(with event: NSEvent) { endPointerHide() }

    private func beginPointerHide() {
        guard options.hidePointer, !pointerHidden else { return }
        pointerHidden = true
        pointerStart = NSEvent.mouseLocation
        NSCursor.hide()
    }

    /// Shows the pointer again where the drag started.
    private func endPointerHide() {
        guard pointerHidden else { return }
        pointerHidden = false
        NSCursor.unhide()
        let height = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: pointerStart.x, y: height - pointerStart.y))
    }

    // MARK: Two-finger swipe

    override func scrollWheel(with event: NSEvent) {
        guard options.swipe else { return super.scrollWheel(with: event) }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            Self.axis = nil
            Self.accumulated = .zero
            live = value
        }
        let discrete = !event.hasPreciseScrollingDeltas && event.phase.isEmpty && event.momentumPhase.isEmpty
        if discrete { Self.axis = nil; Self.accumulated = .zero; live = value }
        if Self.axis == nil, event.momentumPhase.isEmpty {
            Self.accumulated.width += event.scrollingDeltaX
            Self.accumulated.height += event.scrollingDeltaY
            let a = abs(Self.accumulated.width), b = abs(Self.accumulated.height)
            guard max(a, b) >= (discrete ? 0.01 : 4) else { return }
            Self.axis = a > b ? .horizontal : .vertical
            if Self.axis == .horizontal { apply(swipe: Self.accumulated.width, event) }
            if Self.axis == .vertical { return super.scrollWheel(with: event) }
            return
        }
        switch Self.axis {
        case .horizontal:
            // The fingers lifting do nothing: momentum after a swipe is dropped.
            if event.momentumPhase.isEmpty { apply(swipe: event.scrollingDeltaX, event) }
        default:
            super.scrollWheel(with: event)
        }
    }

    private func apply(swipe dx: CGFloat, _ event: NSEvent) {
        let fine = options.fine && event.modifierFlags.contains(.shift)
        move(by: Double(dx) / 300 * span * (fine ? 0.1 : 1))
    }

    // MARK: Keyboard, text

    override func keyDown(with event: NSEvent) {
        let big = event.modifierFlags.contains(.shift)
        let step = big ? parameter.bigStep : parameter.step
        switch event.keyCode {
        case 126, 124: live = value; set(value + step)
        case 125, 123: live = value; set(value - step)
        default: super.keyDown(with: event)
        }
    }

    @objc private func commitField() {
        if let typed = Double(field.stringValue.trimmingCharacters(in: .whitespaces)) { live = value; set(typed) }
        refreshField()
        window?.makeFirstResponder(self)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let typed = Double(field.stringValue.trimmingCharacters(in: .whitespaces)) { live = value; set(typed) }
        refreshField()
    }

    override func accessibilityPerformIncrement() -> Bool { live = value; set(value + parameter.step); return true }
    override func accessibilityPerformDecrement() -> Bool { live = value; set(value - parameter.step); return true }
}

struct LabSlider: NSViewRepresentable {
    let parameter: AdjustmentParameter
    let kind: LabSliderKind
    let value: Double
    let defaultValue: Double
    let isSet: Bool
    let options: LabSliderOptions
    /// Set while ⌘K asked for this row: it takes the keyboard focus once per `focusNonce`.
    let focusNonce: Int?
    let onChange: (Double) -> Void
    let onReset: () -> Void

    func makeNSView(context: Context) -> LabSliderView { LabSliderView(parameter: parameter, kind: kind) }

    func updateNSView(_ view: LabSliderView, context: Context) {
        view.parameter = parameter
        view.kind = kind
        view.options = options
        view.defaultValue = defaultValue
        view.isSet = isSet
        view.onChange = onChange
        view.onReset = onReset
        view.update(value: value)
        if let focusNonce, view.lastFocusNonce != focusNonce {
            view.lastFocusNonce = focusNonce
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { view.window?.makeFirstResponder(view) }
        }
    }
}
#endif
