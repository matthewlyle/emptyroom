import AppKit
import EmptyRoomKit
import SwiftUI

/// Asks one slider, found by its setting key, to take the keyboard focus, so ← → nudge it
/// without another click. Put one in the environment (`.environment(\.sliderFocus, focus)`) above
/// the sliders and call `focus.request(key)`; a slider that is not on screen yet takes the
/// request when it appears.
@MainActor @Observable final class SliderFocus {
    private(set) var key: String?
    private(set) var nonce = 0

    func request(_ key: String) {
        self.key = key
        nonce += 1
    }
}

extension EnvironmentValues {
    @Entry var sliderFocus: SliderFocus?
}

/// What a track shows for the keys whose effect is a color: temperature, tint, hue and saturation.
enum SliderTracks {
    private static let bandColors: [String: NSColor] = [
        "Red": .systemRed, "Orange": .systemOrange, "Yellow": .systemYellow, "Green": .systemGreen,
        "Aqua": .systemTeal, "Blue": .systemBlue, "Purple": .systemPurple, "Magenta": NSColor(red: 0.9, green: 0.2, blue: 0.75, alpha: 1),
    ]

    /// The gradient stops for a setting key, or nil when its track is the plain accent fill.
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
        if key.hasPrefix(ColorMixerGroup.Channel.luminance.rawValue) {
            return [NSColor(white: 0.1, alpha: 1), band.flatMap { bandColors[$0] } ?? .systemRed, NSColor(white: 0.95, alpha: 1)]
        }
        if key.hasPrefix("grade"), key.hasSuffix("Luminance") {
            return [NSColor(white: 0.1, alpha: 1), NSColor(white: 0.95, alpha: 1)]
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

/// A number the pointer can scrub: a click types, a drag changes the value.
final class SliderValueField: NSTextField {
    var onScrubBegin: () -> Void = {}
    var onScrub: (_ dx: CGFloat, _ fine: Bool) -> Void = { _, _ in }
    var onScrubEnd: () -> Void = {}

    override func mouseDown(with event: NSEvent) {
        if currentEditor() != nil { return super.mouseDown(with: event) }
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

/// The track's accessibility element: an invisible subview over the track, so a row exposes a
/// slider (`slider-<key>`) and a text field (`value-<key>`) side by side. Events pass through it.
private final class SliderTrackElement: NSView {
    var onIncrement: () -> Bool = { false }
    var onDecrement: () -> Bool = { false }
    var onSetValue: (Double) -> Void = { _ in }
    var shownLabel = ""
    var shownValue = ""

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { shownLabel }
    override func accessibilityValue() -> Any? { shownValue }
    override func accessibilityPerformIncrement() -> Bool { onIncrement() }
    override func accessibilityPerformDecrement() -> Bool { onDecrement() }
    override func setAccessibilityValue(_ value: Any?) {
        if let n = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init) { onSetValue(n) }
    }
}

/// The editor's slider: label, track and number on one 24 pt row. One AppKit control, so it can see
/// two-finger scrolls, the trackpad's haptics and the pointer, none of which a SwiftUI row can.
/// Dragging is relative, a sideways swipe changes the value, ⇧ slows either to a tenth, and the
/// pointer hides while a drag runs (DESIGN.md §4.1).
final class ParameterSliderView: NSView, NSTextFieldDelegate {
    var parameter: AdjustmentParameter { didSet { needsDisplay = true; needsLayout = true; updateIdentifiers() } }
    var defaultValue = 0.0 { didSet { needsDisplay = true } }
    var isSet = false { didSet { needsDisplay = true; refreshField() } }
    var onChange: (Double) -> Void = { _ in }
    var onReset: () -> Void = {}
    /// Called while the pointer drags the row: `active`, and whether ⌥ is held.
    var onDrag: (_ active: Bool, _ option: Bool) -> Void = { _, _ in }
    var lastFocusNonce = 0

    private(set) var value = Double.nan
    /// The value before snapping to the parameter's decimals, so a slow drag or swipe still adds up.
    private var live = 0.0
    private var hovering = false
    private var pointerHidden = false
    private var pointerStart = CGPoint.zero
    private var lastDragX: CGFloat = 0
    private let field = SliderValueField()
    private let track = SliderTrackElement()

    private enum Axis { case horizontal, vertical }
    /// One two-finger gesture is one stream across every row, momentum included.
    private static var axis: Axis?
    private static var accumulated = CGSize.zero

    init(parameter: AdjustmentParameter) {
        self.parameter = parameter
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
            move(by: Double(dx) / 250 * span * (fine ? 0.1 : 1))
        }
        field.onScrubEnd = { [unowned self] in endPointerHide() }
        addSubview(field)
        addSubview(track)
        track.onIncrement = { [unowned self] in nudge(by: parameter.step) }
        track.onDecrement = { [unowned self] in nudge(by: -parameter.step) }
        track.onSetValue = { [unowned self] v in live = value; set(v) }
        updateIdentifiers()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 24) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func updateIdentifiers() {
        track.setAccessibilityIdentifier("slider-\(parameter.key)")
        field.setAccessibilityIdentifier("value-\(parameter.key)")
        field.setAccessibilityLabel(parameter.label)
        field.setAccessibilityRole(.textField)
    }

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
        field.textColor = isSet || Self.highContrast ? .labelColor : .secondaryLabelColor
        track.shownLabel = parameter.label
        track.shownValue = field.stringValue
    }

    private static var highContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    private func nudge(by delta: Double) -> Bool {
        live = value
        set(value + delta)
        return true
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
        let lo = parameter.range.lowerBound, hi = parameter.range.upperBound
        let crossed = (value < defaultValue && next >= defaultValue) || (value > defaultValue && next <= defaultValue)
        let ended = (next == hi && value != hi) || (next == lo && value != lo)
        if crossed || ended { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        value = next
        refreshField()
        needsDisplay = true
        onChange(next)
    }

    // MARK: Geometry

    private static let valueWidth: CGFloat = 40
    private static let trackStart: CGFloat = 76
    private static let thumbInset: CGFloat = 7

    private var trackRect: NSRect {
        NSRect(x: Self.trackStart, y: 0, width: max(bounds.width - Self.trackStart - Self.valueWidth - 4, 20), height: bounds.height)
    }

    private func x(for v: Double) -> CGFloat {
        let t = trackRect
        return t.minX + Self.thumbInset + (t.width - 2 * Self.thumbInset) * CGFloat(fraction(v))
    }

    override func layout() {
        super.layout()
        field.frame = NSRect(x: bounds.maxX - Self.valueWidth, y: (bounds.height - 16) / 2, width: Self.valueWidth, height: 16)
        track.frame = trackRect
        refreshField()
    }

    // MARK: Drawing

    private var focused: Bool { window?.firstResponder === self }

    override func draw(_ dirtyRect: NSRect) {
        if hovering || focused {
            NSColor.white.withAlphaComponent(focused ? 0.09 : 0.07).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        let gradient = SliderTracks.colors(for: parameter.key).flatMap { NSGradient(colors: $0) }
        let font = NSFont.systemFont(ofSize: 11)
        let truncate = NSMutableParagraphStyle()
        truncate.lineBreakMode = .byTruncatingTail
        let labelColor: NSColor = isSet || Self.highContrast ? .labelColor : .secondaryLabelColor
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: labelColor, .paragraphStyle: truncate]
        let labelRect = NSRect(x: 10, y: 0, width: Self.trackStart - 14, height: bounds.height)
        let textY = (bounds.height - font.boundingRectForFont.height) / 2 + 1
        let accent = NSColor.controlAccentColor
        let tx = x(for: value), dx = x(for: defaultValue)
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
            let lo = min(tx, dx), hi = max(tx, dx)
            if hi - lo > 0.5 {
                accent.setFill()
                NSBezierPath(roundedRect: NSRect(x: lo, y: bar.minY, width: hi - lo, height: 4), xRadius: 2, yRadius: 2).fill()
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
        pointerStart = NSEvent.mouseLocation
        lastDragX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        beginPointerHide()
        onDrag(true, event.modifierFlags.contains(.option))
        let width = Double(trackRect.width - 2 * Self.thumbInset)
        let dx = event.locationInWindow.x - lastDragX
        lastDragX = event.locationInWindow.x
        move(by: Double(dx) / max(width, 1) * span * (event.modifierFlags.contains(.shift) ? 0.1 : 1))
    }

    override func mouseUp(with event: NSEvent) {
        endPointerHide()
        onDrag(false, false)
    }

    private func beginPointerHide() {
        guard !pointerHidden else { return }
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
        move(by: Double(dx) / 300 * span * (event.modifierFlags.contains(.shift) ? 0.1 : 1))
    }

    // MARK: Keyboard, text

    /// ← → (and ↑ ↓) nudge by the step, ⇧ by the big step, ⌥ by a tenth of the step (never below
    /// one displayed unit); Home and End jump to the ends, ⌫ resets.
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags
        var step = parameter.step
        if flags.contains(.shift) { step = parameter.bigStep }
        if flags.contains(.option) { step = max(parameter.step / 10, pow(10, -Double(parameter.decimals))) }
        live = value
        switch event.keyCode {
        case 126, 124: set(value + step)
        case 125, 123: set(value - step)
        case 115: set(parameter.range.lowerBound)
        case 119: set(parameter.range.upperBound)
        case 51, 117: onReset()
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

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        field.abortEditing()
        refreshField()
        window?.makeFirstResponder(self)
        return true
    }
}

/// A labeled slider with an editable value; the one slider of the editor. Double-click resets,
/// arrow keys nudge it once it has focus.
struct ParameterSlider: NSViewRepresentable {
    let parameter: AdjustmentParameter
    let value: Double
    let defaultValue: Double
    let isSet: Bool
    let onChange: (Double) -> Void
    let onReset: () -> Void
    /// Called while the row is dragged: `active`, and whether ⌥ is held.
    var onDrag: (_ active: Bool, _ option: Bool) -> Void = { _, _ in }

    @Environment(\.sliderFocus) private var sliderFocus

    func makeNSView(context: Context) -> ParameterSliderView { ParameterSliderView(parameter: parameter) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ParameterSliderView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: 24)
    }

    func updateNSView(_ view: ParameterSliderView, context: Context) {
        view.parameter = parameter
        view.defaultValue = defaultValue
        view.isSet = isSet
        view.onChange = onChange
        view.onReset = onReset
        view.onDrag = onDrag
        view.update(value: value)
        if let sliderFocus, sliderFocus.key == parameter.key, view.lastFocusNonce != sliderFocus.nonce {
            view.lastFocusNonce = sliderFocus.nonce
            // The flyout may still be opening: wait for the view to be in a window.
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }
}
