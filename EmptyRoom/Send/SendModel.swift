import AppKit
import EmptyRoomKit
import Observation
import os

/// Send to Server: the Library folder and one send at a time, with progress and cancel.
@MainActor @Observable
final class SendModel {
    var isPresented = false
    private(set) var isSending = false
    private(set) var done = 0
    private(set) var total = 0
    /// The result, or why nothing was sent.
    private(set) var summary: String?
    private(set) var library: URL?

    @ObservationIgnored private let setting: LibrarySetting
    @ObservationIgnored private let cancelFlag = OSAllocatedUnfairLock(initialState: false)

    init(dataDirectory: DataDirectory = DataDirectory()) {
        setting = LibrarySetting(directory: dataDirectory.settings)
        library = setting.url
    }

    func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setLibrary(url)
    }

    func setLibrary(_ url: URL) {
        try? setting.set(url)
        library = setting.url
    }

    /// Debug runs: use `url` as the Library for this launch without saving it.
    func useLibrary(_ url: URL) { library = url }

    func start(_ photos: [Photo]) {
        guard !isSending, !photos.isEmpty else { return }
        done = 0
        total = photos.count
        isPresented = true
        if let problem = ServerSender.problem(library: library) {
            summary = problem
            return
        }
        guard let library else { return }
        summary = nil
        isSending = true
        cancelFlag.withLock { $0 = false }
        let flag = cancelFlag
        Task { [weak self] in
            let outcomes = await Task.detached(priority: .userInitiated) {
                ServerSender.run(photos, to: library, cancelled: { flag.withLock { $0 } }, progress: { _, _ in
                    Task { @MainActor in self?.done += 1 }
                })
            }.value
            self?.finish(outcomes)
        }
    }

    func cancel() { cancelFlag.withLock { $0 = true } }

    func dismiss() { isPresented = false }

    private func finish(_ outcomes: [ServerSender.Outcome]) {
        isSending = false
        var sent = 0, cancelled = 0
        var failures: [String] = []
        for outcome in outcomes {
            switch outcome {
            case .sent: sent += 1
            case .cancelled: cancelled += 1
            case .failed(let message): failures.append(message)
            }
        }
        var text = "Sent \(sent) of \(outcomes.count)."
        if cancelled > 0 { text += " Cancelled; \(cancelled) left where they were." }
        if !failures.isEmpty { text += " Failed, still in the Inbox: " + failures.joined(separator: "; ") }
        summary = text
    }
}
