import AppKit
import EmptyRoomKit
import Observation

/// The Import sheet's state: mounted cards, the open card's photos, what's already imported.
@MainActor @Observable
final class ImportModel {
    var isPresented = false
    var settingsPresented = false
    private(set) var cards: [Card] = []
    var card: Card? { didSet { if card != oldValue { load() } } }
    private(set) var photos: [CardPhoto] = []
    private(set) var imported: Set<String> = []
    var selection: Set<URL> = []
    private(set) var isImporting = false
    private(set) var summary: String?
    private(set) var inbox: URL
    /// The folder LUTs are listed from and added to; `LUTLibrary.shared` follows it.
    private(set) var lutFolder: URL

    @ObservationIgnored private var ledger: ImportLedger
    @ObservationIgnored private let inboxSetting: InboxSetting
    @ObservationIgnored private let lutSetting: LUTFolderSetting
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var extraCards: [Card] = []
    @ObservationIgnored private let thumbnails = NSCache<NSURL, CGImage>()
    /// Called with the Inbox day folder of the last import so the filmstrip can show it.
    @ObservationIgnored var onImported: (URL) -> Void = { _ in }

    init(dataDirectory: DataDirectory = DataDirectory()) {
        ledger = ImportLedger(directory: dataDirectory.settings)
        inboxSetting = InboxSetting(directory: dataDirectory.settings)
        inbox = inboxSetting.url
        lutSetting = LUTFolderSetting(directory: dataDirectory.settings, fallback: dataDirectory.luts)
        lutFolder = lutSetting.url
        LUTLibrary.shared.folder = lutFolder
        LUTLibrary.shared.inputMemoryFile = dataDirectory.settings.appending(path: "lut-inputs.json")
        let center = NSWorkspace.shared.notificationCenter
        for (name, mounted) in [(NSWorkspace.didMountNotification, true), (NSWorkspace.didUnmountNotification, false)] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.volumesChanged(mounted: mounted) }
            })
        }
        refreshCards()
    }

    /// A debug stand-in for a card: any folder holding `DCIM`.
    func addTestCard(_ root: URL) {
        extraCards.append(Card(root: root, name: root.lastPathComponent))
        refreshCards()
    }

    func present() {
        summary = nil
        refreshCards()
        isPresented = true
    }

    private func volumesChanged(mounted: Bool) {
        let before = Set(cards.map(\.id))
        refreshCards()
        // Inserting a card opens it.
        if mounted, let new = cards.first(where: { !before.contains($0.id) }) {
            card = new
            isPresented = true
        }
    }

    private func refreshCards() {
        cards = Card.mounted() + extraCards.filter(\.hasDCIM)
        if let card, cards.contains(card) { return }
        card = cards.first
    }

    var selectable: [CardPhoto] { photos.filter { !isImported($0) } }

    func isImported(_ photo: CardPhoto) -> Bool { imported.contains(photo.key) }

    private func load() {
        photos = []
        selection = []
        summary = nil
        guard let card else { return }
        Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { card.photos() }.value
            guard let self, self.card == card else { return }
            photos = found
            imported = Set(found.filter { ledger.contains($0) }.map(\.key))
        }
    }

    func thumbnail(for url: URL) async -> CGImage? {
        if let hit = thumbnails.object(forKey: url as NSURL) { return hit }
        let image = await Task.detached(priority: .userInitiated) { PhotoFolder.thumbnail(of: url) }.value
        if let image { thumbnails.setObject(image, forKey: url as NSURL) }
        return image
    }

    func toggle(_ photo: CardPhoto) {
        guard !isImported(photo) else { return }
        if selection.contains(photo.url) { selection.remove(photo.url) } else { selection.insert(photo.url) }
    }

    /// Why Import can't run, or nil.
    var reason: String? {
        if isImporting { return "Importing…" }
        if card == nil { return "Insert a card or connect a camera." }
        if selection.isEmpty { return selectable.isEmpty && !photos.isEmpty ? "Everything on this card is already imported." : "Select at least one photo." }
        return nil
    }

    func runImport() {
        let chosen = photos.filter { selection.contains($0.url) && !isImported($0) }
        guard !chosen.isEmpty else { return }
        isImporting = true
        let inbox = inbox
        let start = ledger
        Task { [weak self] in
            let (outcomes, ledger) = await Task.detached(priority: .userInitiated) {
                var ledger = start
                let outcomes = Importer.run(chosen, into: inbox, ledger: &ledger)
                return (outcomes, ledger)
            }.value
            guard let self else { return }
            self.ledger = ledger
            var copied: [URL] = []
            var failures: [String] = []
            for (photo, outcome) in zip(chosen, outcomes) {
                switch outcome {
                case .imported(let url): copied.append(url); imported.insert(photo.key)
                case .failed(let message): failures.append(message)
                case .skipped: break
                }
            }
            selection.subtract(chosen.filter { imported.contains($0.key) }.map(\.url))
            isImporting = false
            summary = "Imported \(copied.count) of \(chosen.count)." + (failures.isEmpty ? "" : " Failed: " + failures.joined(separator: "; "))
            if failures.isEmpty, let first = copied.first {
                isPresented = false
                onImported(first.deletingLastPathComponent())
            }
        }
    }

    func chooseInbox() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setInbox(url)
    }

    /// Debug runs: use `url` as the Inbox for this launch without saving it.
    func useInbox(_ url: URL) { inbox = url }

    func setInbox(_ url: URL) {
        try? inboxSetting.set(url)
        inbox = inboxSetting.url
    }

    func chooseLUTFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? lutSetting.set(url)
        lutFolder = lutSetting.url
        LUTLibrary.shared.folder = lutFolder
    }
}
