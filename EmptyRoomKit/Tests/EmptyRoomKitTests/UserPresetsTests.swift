import Foundation
import Testing
@testable import EmptyRoomKit

struct UserPresetsTests {
    func store() -> UserPresets {
        UserPresets(folder: FileManager.default.temporaryDirectory.appending(path: "ur-\(UUID().uuidString)"))
    }

    static let edit = DevelopSettings([
        "Contrast2012": .number(-20), "Sharpness": .number(15.5), "CropLeft": .number(0.1),
        "ToneCurvePV2012": .array([.array([.number(0), .number(26)]), .array([.number(255), .number(215)])]),
        "ConvertToGrayscale": .bool(false), "WhiteBalance": .string("Custom"),
    ])

    @Test func saveExcludesCropByDefaultAndRoundTripsThroughXMP() throws {
        let s = store()
        let entry = try s.save(name: "A & B <1>", settings: Self.edit, groups: PresetGroups.defaultSelection)
        #expect(entry.settings.values["CropLeft"] == nil)
        let back = try LightroomPreset.parse(contentsOf: s.url(for: entry))
        #expect(back.name == "A & B <1>")
        #expect(back.settings == entry.settings)
        #expect(back.settings.number("Contrast2012") == -20)
        #expect(back.settings.number("Sharpness") == 15.5)
        #expect(back.settings.values["PresetType"] == nil)
        #expect(s.load().map(\.name) == ["A & B <1>"])
    }

    @Test func groupSelectionLimitsKeys() throws {
        let cut = PresetGroups.filter(Self.edit, groups: ["light", "crop"])
        #expect(Set(cut.values.keys) == ["Contrast2012", "CropLeft"])
    }

    @Test func importFindsFilesInFoldersAndConvertsLrtemplate() throws {
        let s = store()
        let src = FileManager.default.temporaryDirectory.appending(path: "src-\(UUID().uuidString)/sub")
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try #"s = { title = "Moody", value = { settings = { Contrast2012 = 30 } } }"#
            .write(to: src.appending(path: "m.lrtemplate"), atomically: true, encoding: .utf8)
        try "junk".write(to: src.appending(path: "bad.xmp"), atomically: true, encoding: .utf8)
        let plan = s.plan(importing: [src.deletingLastPathComponent()])
        #expect(plan.fresh.map(\.preset.name) == ["Moody"])
        #expect(plan.failed.count == 1)
        try s.commit(plan, duplicates: .replace)
        #expect(s.load().first?.settings.number("Contrast2012") == 30)
    }

    @Test func duplicatesReplaceOrKeepBoth() throws {
        let s = store()
        try s.save(name: "Moody", settings: DevelopSettings(["Contrast2012": .number(1)]), groups: ["light"])
        let f = FileManager.default.temporaryDirectory.appending(path: "d-\(UUID().uuidString).lrtemplate")
        try #"s = { title = "moody", value = { settings = { Contrast2012 = 9 } } }"#.write(to: f, atomically: true, encoding: .utf8)
        let plan = s.plan(importing: [f])
        #expect(plan.duplicates.count == 1 && plan.fresh.isEmpty)
        try s.commit(plan, duplicates: .keepBoth)
        #expect(s.load().map(\.name).sorted() == ["Moody", "moody 2"])
        try s.commit(plan, duplicates: .replace)
        #expect(s.load().count == 2)
        #expect(s.load().first { $0.name == "moody" }?.settings.number("Contrast2012") == 9)
    }

    @Test func renameAndDeleteWithUndo() throws {
        let s = store()
        let e = try s.save(name: "One", settings: Self.edit, groups: ["light"])
        try s.rename(e, to: "Two")
        let renamed = try #require(s.load().first)
        #expect(renamed.name == "Two" && s.load().count == 1)
        let gone = try s.delete(renamed)
        #expect(s.load().isEmpty)
        try s.restore(gone)
        #expect(s.load().first?.name == "Two")
    }
}
