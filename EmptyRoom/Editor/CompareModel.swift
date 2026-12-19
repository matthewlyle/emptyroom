import Foundation
import Observation

enum CompareAxis: Equatable {
    /// A vertical line: Before on the left.
    case vertical
    /// A horizontal line: Before above.
    case horizontal
}

/// What the photo view draws (DESIGN.md §4.11).
enum CompareMode: Equatable {
    case off
    case before
    case split(CompareAxis, fraction: Double)
}

/// `\` held or tapped, and the split line (CMP-BA-1, CMP-BA-2).
@MainActor @Observable
final class CompareModel {
    private(set) var holding = false
    private(set) var toggled = false
    private(set) var flash: String?
    var split: CompareAxis?
    var axis = CompareAxis.vertical
    var fraction = 0.5

    private var downAt: Date?
    private var flashTask: Task<Void, Never>?

    var showsBefore: Bool { holding || toggled }

    /// The pill at the top of the photo: Before while the original shows, After for a second when it goes.
    var pill: String? { showsBefore ? "Before" : flash }

    var mode: CompareMode {
        if showsBefore { return .before }
        if let split { return .split(split, fraction: fraction) }
        return .off
    }

    func backslashDown() {
        guard downAt == nil else { return }
        downAt = .now
        holding = true
    }

    /// A press under 250 ms toggles the original; a longer one only shows it while held.
    func backslashUp() {
        guard let downAt else { return }
        self.downAt = nil
        holding = false
        guard Date.now.timeIntervalSince(downAt) < 0.25 else { return }
        toggled.toggle()
        flashTask?.cancel()
        flash = nil
        guard !toggled else { return }
        flash = "After"
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.flash = nil
        }
    }

    func toggleSplit() { split = split == nil ? axis : nil }

    func showSplit(_ new: CompareAxis) {
        axis = new
        split = new
    }
}
