import Foundation
import Observation

/// Why a photo can't be edited.
public enum SidecarNotice: Equatable, Sendable {
    case newerFormat(Int)
    case unreadable(String)

    public var message: String {
        switch self {
        case .newerFormat: "This photo was edited with a newer EmptyRoom. It's open read-only so those edits aren't overwritten."
        case .unreadable: "This photo's edit file couldn't be read. It's shown unedited and the file is left as it is."
        }
    }
}

/// A preset applied as the latest history step, kept so Amount can rescale it.
public struct AppliedPreset: Equatable, Sendable {
    public let id: String
    public let name: String
    public let preset: DevelopSettings
    /// The settings before the preset.
    public let base: DevelopSettings
    public var amount: Double
    public let result: DevelopSettings
}

/// One open photo's edits: the sidecar on disk, undo/redo, snapshots and saving.
///
/// Edits arrive through `edit(_:)`. Changes to the same sliders less than `coalesceWindow` apart
/// are one history step (one drag), and writes are throttled to one per `saveDelay`; `flush()`
/// writes immediately and is called when leaving the photo and on quit.
@MainActor @Observable
public final class EditSession {
    public let photo: URL
    public private(set) var sidecar: Sidecar
    public private(set) var notice: SidecarNotice?
    public private(set) var saveError: String?
    /// False for a throwaway session (the Debug Design Lab): starts empty and never writes a sidecar.
    public let persists: Bool

    private var applied: AppliedPreset?

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let coalesceWindow: TimeInterval
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// The open drag: the settings before it began, the keys it has touched and when it last moved.
    @ObservationIgnored private var drag: (base: DevelopSettings, keys: Set<String>, last: Date)?

    public init(
        photo: URL, now: @escaping () -> Date = Date.init,
        coalesceWindow: TimeInterval = 1, saveDelay: Duration = .milliseconds(500), persists: Bool = true
    ) {
        self.photo = photo
        self.now = now
        self.coalesceWindow = coalesceWindow
        self.saveDelay = saveDelay
        self.persists = persists
        guard persists else {
            sidecar = Sidecar(date: now())
            return
        }
        switch SidecarFile.load(for: photo) {
        case .none:
            sidecar = Sidecar(date: now())
            if let imported = LightroomImport.load(for: photo) {
                sidecar.record(imported.settings, label: LightroomImport.label, date: now(), info: imported.info)
            }
        case .loaded(let s): sidecar = s
        case .newer(let format, let current):
            sidecar = Sidecar(date: now())
            sidecar.record(current ?? .default, label: "Newer version", date: now())
            notice = .newerFormat(format)
        case .unreadable(let why):
            sidecar = Sidecar(date: now())
            notice = .unreadable(why)
        }
    }

    public var isReadOnly: Bool { notice != nil }
    public var settings: DevelopSettings { sidecar.current }
    public var canUndo: Bool { !isReadOnly && sidecar.canUndo }
    public var canRedo: Bool { !isReadOnly && sidecar.canRedo }

    /// Sets the photo's settings to `new`. A change that touches only the sliders of the step still
    /// being dragged updates that step; anything else is a new step.
    public func edit(_ new: DevelopSettings, label: String? = nil) {
        guard !isReadOnly else { return }
        let old = sidecar.current
        let changed = HistoryLabel.changedKeys(from: old, to: new)
        guard !changed.isEmpty else { return }
        let date = now()
        if label == nil, let d = drag, date.timeIntervalSince(d.last) < coalesceWindow,
           changed.isSubset(of: d.keys), sidecar.cursor == sidecar.history.count - 1, sidecar.canUndo {
            sidecar.record(new, label: HistoryLabel.describe(from: d.base, to: new), date: date, replacingCurrent: true)
            drag = (d.base, d.keys, date)
        } else {
            sidecar.record(new, label: label ?? HistoryLabel.describe(from: old, to: new), date: date)
            drag = label == nil ? (old, changed, date) : nil
        }
        markDirty()
    }

    /// The preset whose step is the current one and whose result is still showing; any other edit, undo or jump ends it.
    public var appliedPreset: AppliedPreset? {
        guard let a = applied, !isReadOnly, a.result == sidecar.current, sidecar.cursor == sidecar.history.count - 1 else { return nil }
        return a
    }

    /// Applies a preset on top of the current settings as one step, `Preset: <name>`. `amount` is 1 for 100%.
    public func applyPreset(id: String, name: String, settings preset: DevelopSettings, amount: Double = 1) {
        guard !isReadOnly else { return }
        let base = sidecar.current
        let result = PresetBlend.apply(preset, to: base, amount: amount)
        guard result != base else { return }
        drag = nil
        sidecar.record(result, label: "Preset: \(name)", date: now())
        applied = AppliedPreset(id: id, name: name, preset: preset, base: base, amount: amount, result: result)
        markDirty()
    }

    /// Pastes the chosen groups of copied settings as one step, `Paste Settings`.
    public func pasteSettings(_ copied: DevelopSettings, groups: Set<String>) {
        edit(PresetGroups.paste(copied, groups: groups, onto: sidecar.current), label: "Paste Settings")
    }

    /// Rescales the applied preset, updating its step instead of adding one.
    public func setPresetAmount(_ amount: Double) {
        guard let a = appliedPreset else { return }
        let result = PresetBlend.apply(a.preset, to: a.base, amount: amount)
        applied = AppliedPreset(id: a.id, name: a.name, preset: a.preset, base: a.base, amount: amount, result: result)
        guard result != sidecar.current else { return }
        sidecar.record(result, label: "Preset: \(a.name)", date: now(), replacingCurrent: true)
        markDirty()
    }

    public func undo() { move { $0.undo() } }
    public func redo() { move { $0.redo() } }
    public func jump(to index: Int) { move { $0.jump(to: index) } }

    public func addSnapshot(name: String) {
        guard !isReadOnly else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sidecar.addSnapshot(name: trimmed, date: now())
        markDirty()
    }

    public func removeSnapshot(_ id: Snapshot.ID) {
        guard !isReadOnly else { return }
        sidecar.removeSnapshot(id)
        markDirty()
    }

    public func applySnapshot(_ id: Snapshot.ID) {
        guard !isReadOnly else { return }
        drag = nil
        sidecar.applySnapshot(id, date: now())
        markDirty()
    }

    /// Writes any unsaved change now.
    public func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, !isReadOnly else { return }
        do {
            try SidecarFile.save(sidecar, for: photo)
            dirty = false
            saveError = nil
        } catch {
            saveError = "\(error)"
        }
    }

    private func move(_ change: (inout Sidecar) -> Void) {
        guard !isReadOnly else { return }
        drag = nil
        let before = sidecar
        change(&sidecar)
        if sidecar != before { markDirty() }
    }

    private func markDirty() {
        guard persists else { return }
        dirty = true
        guard saveTask == nil else { return }
        saveTask = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }
}
