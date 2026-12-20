#if DEBUG
import AppKit
import QuartzCore

/// The slider-drag speed run: a 5 s drag of the Exposure row, as synthetic mouse events one per
/// display frame through the window's event path, counting the display frames the main thread missed.
@MainActor
enum LabBench {
    static var launchStyle: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-labBench"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private final class Ticker: NSObject {
        var onTick: (CADisplayLink) -> Void = { _ in }
        @objc func tick(_ link: CADisplayLink) { onTick(link) }
    }

    static func run(model: LabModel, window: NSWindow?) async -> String {
        guard let window, let view = window.contentView, let frame = model.benchRowFrame else { return "no Exposure row to drag" }
        let style = model.slider.code
        let center = view.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        let duration = 5.0
        let ticker = Ticker()
        let link = view.displayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
        var stamps: [CFTimeInterval] = []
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
        let hz = Int((1 / interval).rounded())
        let result = "\(style): \(stamps.count) frames in \(String(format: "%.1f", (stamps.last ?? 0) - (stamps.first ?? 0))) s at \(hz) Hz, \(dropped) dropped"
        let dir = ProcessInfo.processInfo.environment["EMPTYROOM_DATA_DIR"] ?? "/tmp"
        try? result.appending("\n").write(toFile: "\(dir)/lab-bench-\(style).txt", atomically: true, encoding: .utf8)
        return result
    }
}
#endif
