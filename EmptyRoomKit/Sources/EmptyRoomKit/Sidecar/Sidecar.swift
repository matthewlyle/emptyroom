import Foundation

/// One entry in a photo's history: the full settings after the step, not a diff.
public struct HistoryStep: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var date: Date
    public var settings: DevelopSettings
    /// Notes shown with the step, e.g. what an import left out. Absent from the file when empty.
    public var info: [String]?

    public init(id: UUID = UUID(), label: String, date: Date, settings: DevelopSettings, info: [String]? = nil) {
        self.id = id
        self.label = label
        self.date = date
        self.settings = settings
        self.info = info?.isEmpty == false ? info : nil
    }
}

/// A named state the user saved.
public struct Snapshot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var date: Date
    public var settings: DevelopSettings

    public init(id: UUID = UUID(), name: String, date: Date, settings: DevelopSettings) {
        self.id = id
        self.name = name
        self.date = date
        self.settings = settings
    }
}

/// The contents of a `<raw>.emptyroom` file: current settings, linear history with a cursor, and
/// snapshots. `history[0]` is always the unedited photo, so undo has somewhere to land.
public struct Sidecar: Codable, Equatable, Sendable {
    public static let currentFormat = 2

    public var format: Int
    public private(set) var current: DevelopSettings
    public private(set) var history: [HistoryStep]
    public private(set) var cursor: Int
    public private(set) var snapshots: [Snapshot]
    /// True when this was read from a format 1 file that held settings with no native equivalent.
    /// Not stored.
    public private(set) var droppedOlderSettings = false

    private enum CodingKeys: String, CodingKey { case format, current, history, cursor, snapshots }

    /// A photo with no edits yet.
    public init(date: Date = Date()) {
        format = Self.currentFormat
        current = .default
        history = [HistoryStep(label: "Original", date: date, settings: .default)]
        cursor = 0
        snapshots = []
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(Int.self, forKey: .format)
        current = try c.decode(DevelopSettings.self, forKey: .current)
        history = try c.decode([HistoryStep].self, forKey: .history)
        cursor = try c.decode(Int.self, forKey: .cursor)
        snapshots = try c.decodeIfPresent([Snapshot].self, forKey: .snapshots) ?? []
        guard history.indices.contains(cursor) else {
            throw DecodingError.dataCorruptedError(forKey: .cursor, in: c, debugDescription: "cursor \(cursor) outside history of \(history.count)")
        }
        if format < 2 {
            var dropped = false
            func migrate(_ settings: DevelopSettings) -> DevelopSettings {
                let m = SidecarMigration.migrate(settings)
                dropped = dropped || m.dropped
                return m.settings
            }
            current = migrate(current)
            for i in history.indices { history[i].settings = migrate(history[i].settings) }
            for i in snapshots.indices { snapshots[i].settings = migrate(snapshots[i].settings) }
            format = Self.currentFormat
            droppedOlderSettings = dropped
        }
    }

    public var canUndo: Bool { cursor > 0 }
    public var canRedo: Bool { cursor < history.count - 1 }

    /// Records `settings` as a new step after the cursor, dropping any redo steps. With
    /// `replacingCurrent` the step at the cursor is rewritten instead (one drag, one step); it
    /// never rewrites the original or a step that has redo steps after it.
    public mutating func record(_ settings: DevelopSettings, label: String, date: Date, replacingCurrent: Bool = false, info: [String]? = nil) {
        if replacingCurrent, cursor > 0, cursor == history.count - 1 {
            history[cursor].label = label
            history[cursor].date = date
            history[cursor].settings = settings
        } else {
            history.removeSubrange((cursor + 1)...)
            history.append(HistoryStep(label: label, date: date, settings: settings, info: info))
            cursor = history.count - 1
        }
        current = settings
    }

    public mutating func undo() { jump(to: cursor - 1) }
    public mutating func redo() { jump(to: cursor + 1) }

    /// Shows the state of step `index`. Later steps stay as redo steps until an edit drops them.
    public mutating func jump(to index: Int) {
        guard history.indices.contains(index) else { return }
        cursor = index
        current = history[index].settings
    }

    public mutating func addSnapshot(name: String, date: Date) {
        snapshots.append(Snapshot(name: name, date: date, settings: current))
    }

    public mutating func removeSnapshot(_ id: Snapshot.ID) {
        snapshots.removeAll { $0.id == id }
    }

    /// Applying a snapshot is itself a history step.
    public mutating func applySnapshot(_ id: Snapshot.ID, date: Date) {
        guard let s = snapshots.first(where: { $0.id == id }), s.settings != current else { return }
        record(s.settings, label: "Snapshot: \(s.name)", date: date)
    }
}
