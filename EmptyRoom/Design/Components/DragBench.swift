#if DEBUG
import AppKit
import QuartzCore

/// Per-drag timing samples, in seconds: what the render and the main-thread draw cost per frame.
nonisolated enum DragProfile {
    enum Kind: Int { case render, draw }
    nonisolated(unsafe) private static var samples: [[Double]] = [[], []]
    private static let lock = NSLock()
    static func record(_ kind: Kind, _ seconds: Double) {
        lock.lock(); samples[kind.rawValue].append(seconds); lock.unlock()
    }
    static var renders: Int { lock.lock(); defer { lock.unlock() }; return samples[Kind.render.rawValue].count }
    static func reset() { lock.lock(); samples = [[], []]; lock.unlock() }
    static func summary(_ kind: Kind) -> String {
        lock.lock(); let all = samples[kind.rawValue].sorted(); lock.unlock()
        guard !all.isEmpty else { return "n=0" }
        func ms(_ q: Double) -> String { String(format: "%.2f", all[min(all.count - 1, Int(Double(all.count) * q))] * 1000) }
        return "n=\(all.count) p50 \(ms(0.5)) p95 \(ms(0.95)) max \(ms(1)) ms"
    }
}

/// The slider-drag speed run: a 5 s drag of the editor's real `ParameterSlider` row for `-dragBench <setting>`
/// (e.g. `exposure`), as synthetic mouse events one per display frame through the window's event path, counting
/// the display frames the main thread missed.
@MainActor
enum DragBench {
    /// `-dragBench <setting>`: the slider the run drags, then the app quits.
    static var key: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-dragBench"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private static func slider(in view: NSView, key: String) -> ParameterSliderView? {
        if let row = view as? ParameterSliderView, row.parameter.key == key { return row }
        for sub in view.subviews { if let found = slider(in: sub, key: key) { return found } }
        return nil
    }

    private final class Ticker: NSObject {
        var onTick: (CADisplayLink) -> Void = { _ in }
        @objc func tick(_ link: CADisplayLink) { onTick(link) }
    }

    static func run(key: String, window: NSWindow?) async -> String {
        guard let window, let view = window.contentView, let row = slider(in: view, key: key), row.window != nil else { return "no \(key) row to drag" }
        let center = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let duration = 5.0
        let ticker = Ticker()
        let link = view.displayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
        var stamps: [CFTimeInterval] = []
        var seen = (min: row.value, max: row.value)
        // Main-thread busy time per run-loop pass (from waking to going back to sleep).
        var busy: [Double] = []
        var woke = CACurrentMediaTime()
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, activity in
            if activity == .afterWaiting { woke = CACurrentMediaTime() } else { busy.append(CACurrentMediaTime() - woke) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        DragProfile.reset()
        var interval = 1.0 / 60

        func event(_ type: NSEvent.EventType, x: CGFloat) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: center.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        }

        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var started: CFTimeInterval?
            ticker.onTick = { link in
                if stamps.isEmpty { interval = link.targetTimestamp - link.timestamp }
                stamps.append(link.timestamp)
                let t = link.timestamp - (started ?? link.timestamp)
                if started == nil {
                    started = link.timestamp
                    if let down = event(.leftMouseDown, x: center.x) { window.sendEvent(down) }
                    return
                }
                if t >= duration {
                    if let up = event(.leftMouseUp, x: center.x) { window.sendEvent(up) }
                    link.invalidate()
                    done.resume()
                    return
                }
                seen = (min(seen.min, row.value), max(seen.max, row.value))
                let x = center.x + 80 * sin(2 * .pi * t / 1.6)
                if let drag = event(.leftMouseDragged, x: x) { window.sendEvent(drag) }
            }
            link.add(to: .main, forMode: .common)
        }

        var dropped = 0
        for (a, b) in zip(stamps, stamps.dropFirst()) {
            let missed = Int(((b - a) / interval).rounded()) - 1
            if missed > 0 { dropped += missed }
        }
        busy.sort()
        let busyText = busy.isEmpty ? "n=0" : String(format: "p50 %.2f p95 %.2f max %.2f ms; over 8.3 ms: %d, over 16.7 ms: %d", busy[busy.count / 2] * 1000, busy[Int(Double(busy.count) * 0.95)] * 1000, busy[busy.count - 1] * 1000, busy.filter { $0 > 1 / 120.0 }.count, busy.filter { $0 > 1 / 60.0 }.count)
        let hz = Int((1 / interval).rounded())
        let result = "\(key): \(stamps.count) frames in \(String(format: "%.1f", (stamps.last ?? 0) - (stamps.first ?? 0))) s at \(hz) Hz, \(dropped) dropped, value \(String(format: "%.2f", seen.min)) to \(String(format: "%.2f", seen.max))"
            + "\n  main-thread pass: \(busyText)\n  render (off main): \(DragProfile.summary(.render))\n  draw (main): \(DragProfile.summary(.draw))"
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_DATA_DIR"] ?? "/tmp"
        try? result.appending("\n").write(toFile: "\(dir)/drag-bench-\(key).txt", atomically: true, encoding: .utf8)
        return result
    }
}
#endif
