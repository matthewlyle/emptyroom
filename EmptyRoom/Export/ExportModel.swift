import EmptyRoomKit
import Foundation
import Observation

/// Runs exports in the background and publishes progress for the toolbar. One batch at a time.
@MainActor @Observable
final class ExportModel {
    /// The one model the window and the quit prompt share.
    static let shared = ExportModel()

    struct Progress: Equatable {
        var done: Int
        var total: Int
        var failures: [String] = []
        var finished = false
        var cancelled = false
    }

    private(set) var progress: Progress?
    var preferences: ExportPreferences
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var task: Task<Void, Never>?

    init(dataDirectory: DataDirectory = DataDirectory()) {
        directory = dataDirectory.settings
        preferences = ExportPreferences.load(from: dataDirectory.settings)
    }

    var isRunning: Bool { progress.map { !$0.finished } ?? false }

    /// Saves the sheet's choices so the next export starts from them.
    func remember(_ preferences: ExportPreferences) {
        self.preferences = preferences
        try? preferences.save(to: directory)
    }

    func start(_ items: [ExportPlan.Item], options: ExportOptions) {
        guard !items.isEmpty, !isRunning else { return }
        progress = Progress(done: 0, total: items.count)
        task = Task { [weak self] in
            let renderer = PhotoRenderer()
            for item in items {
                if Task.isCancelled { break }
                let result = await Task.detached(priority: .userInitiated) { () -> String? in
                    let settings: DevelopSettings
                    switch SidecarFile.load(for: item.photo) {
                    case .loaded(let sidecar): settings = sidecar.current
                    case .newer(_, let current): settings = current ?? .default
                    case .none, .unreadable: settings = .default
                    }
                    do {
                        try JPEGExporter.export(
                            photo: item.photo, settings: settings, options: options,
                            to: item.destination, renderer: renderer)
                        return nil
                    } catch {
                        return item.photo.lastPathComponent
                    }
                }.value
                guard let self else { return }
                progress?.done += 1
                if let result { progress?.failures.append(result) }
            }
            self?.progress?.cancelled = Task.isCancelled
            self?.progress?.finished = true
        }
    }

    func cancel() { task?.cancel() }

    func dismissResult() {
        if progress?.finished == true { progress = nil }
    }
}
