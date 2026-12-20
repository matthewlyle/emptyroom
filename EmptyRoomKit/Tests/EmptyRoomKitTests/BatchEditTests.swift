import Foundation
import Testing
@testable import EmptyRoomKit

@MainActor
struct BatchEditTests {
    func photo() -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "be-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "a.ARW")
    }

    @Test func pasteReplacesChosenGroupsOnly() {
        let copied = DevelopSettings(["contrast": .number(30)])
        let target = DevelopSettings(["exposure": .number(1), "contrast": .number(-10), "sharpening": .number(40)])
        let out = PresetGroups.paste(copied, groups: ["light"], onto: target)
        #expect(out.number("contrast") == 30)
        #expect(out.number("exposure") == nil)  // light group, not set in the copy: back to default
        #expect(out.number("sharpening") == 40)  // detail group untouched
    }

    @Test func pasteIsOneStepPerPhotoAndUndoRedoReachEveryPhoto() {
        let a = photo(), b = photo(), c = photo()
        let open = EditSession(photo: a)
        let copied = DevelopSettings(["contrast": .number(30)])
        var batch = BatchEdit.apply(to: open, others: [a, b, c]) { $0.pasteSettings(copied, groups: ["light"]) }!
        for url in [b, c] {
            let s = EditSession(photo: url)
            #expect(s.sidecar.history.count == 2)
            #expect(s.sidecar.history.last?.label == "Paste Settings")
            #expect(s.settings.number("contrast") == 30)
        }
        #expect(open.sidecar.history.count == 2)

        batch.undo(open)
        for url in [b, c] { #expect(EditSession(photo: url).settings.number("contrast") == nil) }
        #expect(open.settings.number("contrast") == nil)

        batch.redo(open)
        for url in [b, c] { #expect(EditSession(photo: url).settings.number("contrast") == 30) }
        #expect(open.settings.number("contrast") == 30)
    }
}
