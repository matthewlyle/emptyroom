import Foundation
import Observation

/// Why a photo can't be edited.
public enum SidecarNotice: Equatable, Sendable {
    case newerFormat(Int)
    case unreadable(String)
    /// A format 1 file held settings EmptyRoom no longer has. The photo still edits.
    case droppedSettings

    /// Whether the photo is shown read-only.
    public var blocksEditing: Bool { self != .droppedSettings }

    public var message: String {
        switch self {
        case .newerFormat: "This photo was edited with a newer EmptyRoom. It's open read-only so those edits aren't overwritten."
        case .unreadable: "This photo's edit file couldn't be read. It's shown unedited and the file is left as it is."
        case .droppedSettings: "Some older settings (calibration, the parametric curve) are no longer supported and were dropped."
        }
    }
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
        case .loaded(let s):
            sidecar = s
            if s.droppedOlderSettings { notice = .droppedSettings }
        case .newer(let format, let current):
            sidecar = Sidecar(date: now())
            sidecar.record(current ?? .default, label: "Newer version", date: now())
            notice = .newerFormat(format)
        case .unreadable(let why):
            sidecar = Sidecar(date: now())
            notice = .unreadable(why)
        }
    }

    public var isReadOnly: Bool { notice?.blocksEditing ?? false }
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

    /// Pastes the chosen groups of copied settings as one step, `Paste Settings`.
    public func pasteSettings(_ copied: DevelopSettings, groups: Set<String>) {
        edit(PresetGroups.paste(copied, groups: groups, onto: sidecar.current), label: "Paste Settings")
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
