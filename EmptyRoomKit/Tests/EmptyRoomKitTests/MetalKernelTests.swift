import CoreImage
import Testing
@testable import EmptyRoomKit

struct MetalKernelTests {
    @Test func identityKernelLoadsAndRuns() throws {
        let input = CIImage(color: CIColor(red: 0.25, green: 0.5, blue: 0.75)).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let output = try #require(MetalKernels.identity.apply(extent: input.extent, arguments: [input]))
        var px = [Float](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
            .render(output, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        #expect(abs(px[0] - 0.25) < 0.01 && abs(px[1] - 0.5) < 0.01 && abs(px[2] - 0.75) < 0.01)
    }
}
