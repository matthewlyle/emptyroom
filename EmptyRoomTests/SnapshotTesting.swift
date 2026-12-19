import AppKit
import SwiftUI
import Testing

/// Draws a SwiftUI view offscreen at a fixed size (1x, dark aqua) and compares it with
/// `EmptyRoomTests/Snapshots/<name>.png`. Run xcodebuild with `TEST_RUNNER_EMPTYROOM_RECORD_SNAPSHOTS=1` to (re)write
/// the stored image; a missing image is a failure so it is never silently accepted.
@MainActor
func assertSnapshot<V: View>(
    of view: V, named name: String, size: CGSize,
    tolerance: Int = 2, file: StaticString = #filePath, sourceLocation: SourceLocation = #_sourceLocation
) throws {
    let url = URL(filePath: "\(file)").deletingLastPathComponent()
        .appending(path: "Snapshots/\(name).png")
    let actual = try render(view, size: size)

    if ProcessInfo.processInfo.environment["EMPTYROOM_RECORD_SNAPSHOTS"] != nil {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try actual.png().write(to: url)
        return
    }
    guard let data = try? Data(contentsOf: url), let stored = NSBitmapImageRep(data: data) else {
        Issue.record("no stored snapshot \(name).png; record with TEST_RUNNER_EMPTYROOM_RECORD_SNAPSHOTS=1 xcodebuild … test", sourceLocation: sourceLocation)
        return
    }
    guard stored.pixelsWide == actual.pixelsWide, stored.pixelsHigh == actual.pixelsHigh else {
        Issue.record("\(name): size \(actual.pixelsWide)x\(actual.pixelsHigh) differs from stored \(stored.pixelsWide)x\(stored.pixelsHigh)", sourceLocation: sourceLocation)
        return
    }
    var worst = 0
    for y in 0..<actual.pixelsHigh {
        for x in 0..<actual.pixelsWide {
            guard let a = actual.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), let b = stored.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            for (p, q) in [(a.redComponent, b.redComponent), (a.greenComponent, b.greenComponent), (a.blueComponent, b.blueComponent)] {
                worst = max(worst, Int((abs(p - q) * 255).rounded()))
            }
        }
    }
    #expect(worst <= tolerance, "\(name): largest channel difference \(worst) > \(tolerance)", sourceLocation: sourceLocation)
}

@MainActor
private func render<V: View>(_ view: V, size: CGSize) throws -> NSBitmapImageRep {
    let host = NSHostingView(rootView: view.preferredColorScheme(.dark).frame(width: size.width, height: size.height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { throw SnapshotError.noBitmap }
    host.cacheDisplay(in: host.bounds, to: rep)
    return rep
}

private extension NSBitmapImageRep {
    func png() throws -> Data {
        guard let d = representation(using: .png, properties: [:]) else { throw SnapshotError.noBitmap }
        return d
    }
}

enum SnapshotError: Error { case noBitmap }
