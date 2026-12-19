import CoreGraphics
import Testing
@testable import EmptyRoomKit

struct PhotoViewportTests {
    let image = CGSize(width: 6000, height: 4000)
    let view = CGSize(width: 1500, height: 1000)

    @Test func startsFitted() {
        let v = PhotoViewport(imageSize: image, viewSize: view)
        #expect(v.zoom == 0.25 && v.isFit)
    }

    @Test func toggleGoesToActualSizeAtClickedPoint() {
        var v = PhotoViewport(imageSize: image, viewSize: view)
        let p = CGPoint(x: 1125, y: 750) // photo point (4500, 3000)
        let before = v.photoPoint(at: p)
        v.toggleFitAndActualSize(at: p)
        #expect(v.zoom == 1)
        #expect(v.photoPoint(at: p) == before)
        v.toggleFitAndActualSize(at: p)
        #expect(v.isFit)
    }

    @Test func panStaysInsideThePhoto() {
        var v = PhotoViewport(imageSize: image, viewSize: view)
        v.toggleFitAndActualSize(at: CGPoint(x: 750, y: 500))
        v.pan(by: CGSize(width: 1e6, height: -1e6))
        #expect(v.center == CGPoint(x: 750, y: 3500))
    }

    @Test func zoomOutStopsAtFit() {
        var v = PhotoViewport(imageSize: image, viewSize: view)
        v.zoom(by: 0.1, at: .zero)
        #expect(v.isFit)
    }

    @Test func renderScaleMatchesZoom() {
        #expect(PhotoRenderer.scale(forZoom: 0.2) == 0.25)
        #expect(PhotoRenderer.scale(forZoom: 0.5) == 0.5)
        #expect(PhotoRenderer.scale(forZoom: 1) == 1)
        #expect(PhotoRenderer.scale(forZoom: 4) == 1)
    }
}
