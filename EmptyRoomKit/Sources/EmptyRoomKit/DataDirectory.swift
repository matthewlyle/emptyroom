import Foundation

/// Where EmptyRoom keeps caches and settings. Debug builds honour `EMPTYROOM_DATA_DIR` so each
/// agent's runs stay out of the owner's data; release builds ignore it.
public struct DataDirectory: Sendable {
    public let caches: URL
    public let settings: URL
    /// The user's own presets, one Lightroom `.xmp` each.
    public let presets: URL
    /// The default LUT folder; Settings can point elsewhere.
    public let luts: URL

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        #if DEBUG
        if let override = environment["EMPTYROOM_DATA_DIR"], !override.isEmpty {
            let root = URL(filePath: override, directoryHint: .isDirectory)
            caches = root.appending(path: "Caches", directoryHint: .isDirectory)
            settings = root.appending(path: "Settings", directoryHint: .isDirectory)
            presets = root.appending(path: "Presets", directoryHint: .isDirectory)
            luts = root.appending(path: "LUTs", directoryHint: .isDirectory)
            return
        }
        #endif
        let fm = FileManager.default
        caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "EmptyRoom", directoryHint: .isDirectory)
        settings = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "EmptyRoom", directoryHint: .isDirectory)
        presets = settings.appending(path: "Presets", directoryHint: .isDirectory)
        luts = settings.appending(path: "LUTs", directoryHint: .isDirectory)
    }

    /// Creates both folders if needed.
    public func create() throws {
        for url in [caches, settings] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
