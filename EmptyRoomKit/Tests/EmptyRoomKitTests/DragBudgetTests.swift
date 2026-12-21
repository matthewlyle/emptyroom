import Foundation
import os
import Testing
@testable import EmptyRoomKit

/// Slider-drag budget (`.agents/workflow.md`): over a 5 s drag, frames render within the display's
/// refresh interval. Drags Contrast and Highlights back to back at the fit scale an editor
/// window asks for, with a signpost per frame (`gg.mld.emptyroom`, "dragFrame"). Opt in with
/// `EMPTYROOM_DRAG_BUDGET=1`; it prints the frame times and the frames over 60 and 120 Hz.
struct DragBudgetTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EMPTYROOM_DRAG_BUDGET"] == "1"))
    func fiveSecondDragHoldsRefreshRate() throws {
        let fixture = try #require(RawDecoderTests.fixtures.first { $0.lastPathComponent.contains("ILCE-7M2__DSC1066") })
        let renderer = PhotoRenderer()
        let signposter = OSSignposter(subsystem: "gg.mld.emptyroom", category: "drag")
        let scale = PhotoRenderer.scale(forZoom: 0.25)
        _ = renderer.render(at: fixture, settings: DevelopSettings(), scale: scale)  // decode once, as opening does
        let clock = ContinuousClock()
        var times = [Double]()
        let start = clock.now
        var frame = 0
        while clock.now - start < .seconds(5) {
            let t = Double(frame) * 0.05
            let settings = DevelopSettings([
                "contrast": .number((100 * sin(t)).rounded()),
                "highlights": .number((100 * cos(t * 0.7)).rounded()),
            ])
            let id = signposter.makeSignpostID()
            let interval = signposter.beginInterval("dragFrame", id: id)
            let began = clock.now
            let image = renderer.render(at: fixture, settings: settings, scale: scale)
            _ = image.flatMap { Histogram($0) }
            let took = clock.now - began
            signposter.endInterval("dragFrame", interval)
            times.append(Double(took.components.attoseconds) / 1e15 + Double(took.components.seconds) * 1000)
            frame += 1
        }
        let sorted = times.sorted()
        let over60 = times.filter { $0 > 1000.0 / 60 }.count, over120 = times.filter { $0 > 1000.0 / 120 }.count
        let slow = times.enumerated().filter { $0.element > 1000.0 / 60 }.map { "#\($0.offset)=\(Int($0.element))ms" }
        print("DRAG-BUDGET slow frames: \(slow)")
        print("DRAG-BUDGET frames=\(times.count) median=\(sorted[sorted.count / 2])ms p95=\(sorted[sorted.count * 95 / 100])ms max=\(sorted.last!)ms over16.7ms=\(over60) over8.3ms=\(over120) size=\(scale)")
        #expect(over60 == 0)
    }
}
