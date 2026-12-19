import Foundation
import Testing

@testable import EmptyRoomKit

@MainActor
struct PresetBlendTests {
    @Test func amountScalesRelativeToBaseAndClamps() {
        let base = DevelopSettings(["Exposure2012": .number(1), "Contrast2012": .number(10)])
        let preset = DevelopSettings(["Exposure2012": .number(2), "Contrast2012": .number(90), "Clarity2012": .number(40)])
        let half = PresetBlend.apply(preset, to: base, amount: 0.5)
        #expect(half.number("Exposure2012") == 1.5)
        #expect(half.number("Contrast2012") == 50)
        #expect(half.number("Clarity2012") == 20)
        #expect(PresetBlend.apply(preset, to: base, amount: 0) == base.merging(DevelopSettings(["Clarity2012": .number(0)])))
        #expect(PresetBlend.apply(preset, to: base, amount: 1.5).number("Contrast2012") == 100)
    }

    @Test func amountUpdatesTheStepAndAnotherEditEndsIt() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let session = EditSession(photo: dir.appending(path: "a.arw"), saveDelay: .seconds(3600))
        let preset = DevelopSettings(["Contrast2012": .number(40)])
        session.applyPreset(id: "p", name: "Fade", settings: preset)
        #expect(session.sidecar.history.last?.label == "Preset: Fade")
        let steps = session.sidecar.history.count
        session.setPresetAmount(0.5)
        #expect(session.sidecar.history.count == steps)
        #expect(session.settings.number("Contrast2012") == 20)
        #expect(session.appliedPreset?.name == "Fade")
        var next = session.settings
        next.values["Exposure2012"] = .number(1)
        session.edit(next)
        #expect(session.appliedPreset == nil)
    }
}
