import Foundation
import Testing
@testable import EmptyRoomKit

struct CameraCropTests {
    @Test func rx100FourThreesFrameIsCentredOnTheSensor() throws {
        let kit = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "EmptyRoom Lightroom Kit")
        let photo = kit.appending(path: "owner-rx100-DSC05431__default.ARW")
        try #require(FileManager.default.fileExists(atPath: photo.path))
        let crop = try #require(CameraCrop(at: photo))
        let rect = crop.rect(in: CGRect(x: 0, y: 0, width: 5472, height: 3648))
        #expect(rect == CGRect(x: 304, y: 0, width: 4864, height: 3648))
        #expect(crop.size(of: CGSize(width: 5472, height: 3648), settings: .default) == CGSize(width: 4864, height: 3648))
        var sensor = DevelopSettings.default
        sensor.values[CameraCrop.key] = .number(1)
        #expect(crop.size(of: CGSize(width: 5472, height: 3648), settings: sensor) == CGSize(width: 5472, height: 3648))
        #expect(crop.rect(in: CGRect(x: 0, y: 0, width: 3648, height: 5472)).size == CGSize(width: 3648, height: 4864))
    }
}
