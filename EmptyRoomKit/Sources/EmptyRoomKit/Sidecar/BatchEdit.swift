import Foundation

/// One edit made to the open photo and to other selected photos together, so ⌘Z can take it back
/// from all of them. Each photo has its own history; this only remembers which step in each was ours.
@MainActor
public struct BatchEdit {
    private struct Entry {
        let photo: URL
        let before: HistoryStep.ID
        let step: HistoryStep.ID
    }

    private var open: Entry
    private var others: [Entry]
    public private(set) var undone = false

    /// Runs `change` on `open` and on a fresh session for each of `others` (saved at once), and
    /// returns the batch if it changed the open photo. Read-only photos and photos the change leaves as they were are skipped.
    public static func apply(to open: EditSession, others urls: [URL], _ change: (EditSession) -> Void) -> BatchEdit? {
        var entries: [Entry] = []
        for url in urls where url != open.photo {
            let session = EditSession(photo: url)
            if let entry = run(change, on: session) { entries.append(entry) }
            session.flush()
        }
        guard let entry = run(change, on: open) else { return nil }
        return BatchEdit(open: entry, others: entries)
    }

    private static func run(_ change: (EditSession) -> Void, on session: EditSession) -> Entry? {
        guard !session.isReadOnly else { return nil }
        let before = session.sidecar.history[session.sidecar.cursor].id
        change(session)
        let step = session.sidecar.history[session.sidecar.cursor].id
        return before == step ? nil : Entry(photo: session.photo, before: before, step: step)
    }

    private static func head(_ s: EditSession) -> HistoryStep.ID { s.sidecar.history[s.sidecar.cursor].id }

    /// True while `session` is the open photo of this batch, showing the batch's step.
    public func canUndo(_ session: EditSession) -> Bool {
        !undone && session.photo == open.photo && Self.head(session) == open.step
    }

    public func canRedo(_ session: EditSession) -> Bool {
        undone && session.photo == open.photo && Self.head(session) == open.before
            && session.canRedo && session.sidecar.history[session.sidecar.cursor + 1].id == open.step
    }

    public mutating func undo(_ session: EditSession) {
        guard canUndo(session) else { return }
        session.undo()
        for e in others {
            let s = EditSession(photo: e.photo)
            if !s.isReadOnly, Self.head(s) == e.step { s.undo() }
            s.flush()
        }
        undone = true
    }

    public mutating func redo(_ session: EditSession) {
        guard canRedo(session) else { return }
        session.redo()
        for e in others {
            let s = EditSession(photo: e.photo)
            if !s.isReadOnly, Self.head(s) == e.before, s.canRedo, s.sidecar.history[s.sidecar.cursor + 1].id == e.step { s.redo() }
            s.flush()
        }
        undone = false
    }
}
