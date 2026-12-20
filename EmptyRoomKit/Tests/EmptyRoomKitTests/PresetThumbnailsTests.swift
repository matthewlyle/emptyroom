import Foundation
import Testing

@testable import EmptyRoomKit

struct PresetThumbnailsTests {
    @Test func cachesPerPresetAndInvalidatesWhenSettingsChange() throws {
        let photo = try #require(RawDecoderTests.fixtures.first)
        let bright = PresetEntry(id: "a", name: "Bright", settings: DevelopSettings(["Exposure2012": .number(1.5)]))
        let dark = PresetEntry(id: "b", name: "Dark", settings: DevelopSettings(["Exposure2012": .number(-1.5)]))
        let thumbs = PresetThumbnails()
        let base = DevelopSettings.default

        let first = try #require(thumbs.thumbnail(bright, photo: photo, base: base))
        #expect(max(first.width, first.height) <= PresetThumbnails.maxPixelSize)
        #expect(thumbs.thumbnail(bright, photo: photo, base: base) === first)
        #expect(thumbs.renderCount == 1)
        _ = thumbs.thumbnail(dark, photo: photo, base: base)
        #expect(thumbs.renderCount == 2)

        let edited = DevelopSettings(["Contrast2012": .number(30)])
        #expect(thumbs.cached(bright, photo: photo, base: edited) == nil)
        _ = thumbs.thumbnail(bright, photo: photo, base: edited)
        #expect(thumbs.renderCount == 3)
        #expect(thumbs.cached(dark, photo: photo, base: edited) == nil, "old base's renders are dropped")
    }
}
