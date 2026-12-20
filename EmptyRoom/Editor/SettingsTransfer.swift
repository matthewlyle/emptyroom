import EmptyRoomKit
import Foundation
import Observation
import SwiftUI

extension FocusedValues {
    @Entry var settingsTransfer: SettingsTransfer?
}

/// Copy and paste of settings between photos, and edits that go to every selected photo: the
/// copied groups, the last choice of groups, and the batch ⌘Z takes back from all photos at once.
@MainActor @Observable
final class SettingsTransfer {
    struct Copied {
        let settings: DevelopSettings
        let groups: Set<String>
    }

    private static let groupsKey = "copySettingsGroups"

    private(set) var copied: Copied?
    var showingCopySheet = false
    @ObservationIgnored private var batch: BatchEdit?
    @ObservationIgnored weak var browser: BrowserModel?

    /// Groups ticked the last time settings were copied; everything but Crop at first.
    var lastGroups: Set<String> {
        get {
            let valid = Set(AdjustmentGroups.all.map(\.id))
            return UserDefaults.standard.stringArray(forKey: Self.groupsKey).map { Set($0).intersection(valid) } ?? PresetGroups.defaultSelection
        }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.groupsKey) }
    }

    func copy(_ session: EditSession, groups: Set<String>) {
        lastGroups = groups
        copied = Copied(settings: PresetGroups.filter(session.settings, groups: groups), groups: groups)
    }

    /// ⌘⌥C: copies with the last choice, no sheet.
    func copyWithLastGroups(_ session: EditSession) { copy(session, groups: lastGroups) }

    /// The selected photos other than the open one.
    private var others: [URL] {
        guard let browser else { return [] }
        return browser.photos.map(\.url).filter { browser.selection.contains($0) && $0 != browser.selectedPhoto }
    }

    func paste(into session: EditSession) {
        guard let copied else { return }
        batch = BatchEdit.apply(to: session, others: others) { $0.pasteSettings(copied.settings, groups: copied.groups) }
    }

    func applyPreset(_ entry: PresetEntry, to session: EditSession) {
        batch = BatchEdit.apply(to: session, others: others) { $0.applyPreset(id: entry.id, name: entry.name, settings: entry.settings) }
    }

    func undo(_ session: EditSession) {
        if var b = batch, b.canUndo(session) { b.undo(session); batch = b } else { session.undo() }
    }

    func redo(_ session: EditSession) {
        if var b = batch, b.canRedo(session) { b.redo(session); batch = b } else { session.redo() }
    }
}
