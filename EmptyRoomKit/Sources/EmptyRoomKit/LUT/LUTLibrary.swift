import Foundation

/// The user's LUT folder: `.cube` files, listed by file name. A photo's settings hold the file name,
/// so moving the folder keeps edits working as long as the files come along.
public final class LUTLibrary: @unchecked Sendable {
    public static let shared = LUTLibrary()

    private let lock = NSLock()
    private var _folder: URL?
    private var parsed: (key: String, lut: CubeLUT)?
    private var built: (key: String, value: (dimension: Int, data: Data))?

    public init(folder: URL? = nil) { _folder = folder }

    public var folder: URL? {
        get { lock.withLock { _folder } }
        set { lock.withLock { _folder = newValue; parsed = nil; built = nil } }
    }

    /// File names of the folder's `.cube` files, sorted the way Finder does.
    public func names() -> [String] {
        guard let folder else { return [] }
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension.lowercased() == "cube" }.map(\.lastPathComponent)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public static func displayName(_ file: String) -> String { (file as NSString).deletingPathExtension }

    /// Reads and checks one file. Throws `CubeLUTError`, or the file error when it can't be read.
    public static func read(_ url: URL) throws -> CubeLUT {
        try CubeLUT.parse(String(contentsOf: url, encoding: .utf8))
    }

    /// The lattice for `name` at `opacity` (0...1), or nil when the file is missing or unusable.
    /// The last one is kept, so a render that repeats it costs nothing.
    func cube(named name: String, opacity: Double) -> (dimension: Int, data: Data)? {
        guard let folder else { return nil }
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let fileKey = "\(url.path)|\(stamp)"
        let key = "\(fileKey)|\(opacity)"
        lock.lock()
        if let built, built.key == key { defer { lock.unlock() }; return built.value }
        let cached = parsed?.key == fileKey ? parsed?.lut : nil
        lock.unlock()
        guard let lut = cached ?? (try? Self.read(url)) else { return nil }
        let value = lut.cubeData(opacity: opacity)
        lock.withLock {
            parsed = (fileKey, lut)
            built = (key, value)
        }
        return value
    }

    public struct AddResult: Equatable, Sendable {
        public var added: [String] = []
        /// Files that couldn't be used, each with the reason.
        public var failed: [Failure] = []

        public struct Failure: Equatable, Sendable {
            public let file: String
            public let reason: String
        }
    }

    /// Copies the `.cube` files in `urls` (folders are searched) into the LUT folder. A file that
    /// doesn't load is reported and not copied; a name already taken gets ` 2`, ` 3`, …
    public func add(_ urls: [URL]) -> AddResult {
        var result = AddResult()
        guard let folder else {
            result.failed.append(.init(file: "", reason: "There’s no LUT folder to add to."))
            return result
        }
        var files: [URL] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
                files += inside.filter { $0.pathExtension.lowercased() == "cube" }.sorted { $0.path < $1.path }
            } else {
                files.append(url)
            }
        }
        for file in files {
            let name = file.lastPathComponent
            guard file.pathExtension.lowercased() == "cube" else {
                result.failed.append(.init(file: name, reason: "Only .cube files can be added."))
                continue
            }
            do {
                _ = try Self.read(file)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let base = file.deletingPathExtension().lastPathComponent
                var target = folder.appending(path: name, directoryHint: .notDirectory)
                var n = 1
                while FileManager.default.fileExists(atPath: target.path) {
                    n += 1
                    target = folder.appending(path: "\(base) \(n).cube", directoryHint: .notDirectory)
                }
                try FileManager.default.copyItem(at: file, to: target)
                result.added.append(target.lastPathComponent)
            } catch let error as CubeLUTError {
                result.failed.append(.init(file: name, reason: error.description))
            } catch {
                result.failed.append(.init(file: name, reason: error.localizedDescription))
            }
        }
        return result
    }
}

/// The LUT folder chosen in Settings, in a one-line file next to the Inbox setting.
public struct LUTFolderSetting: Sendable {
    let file: URL
    let fallback: URL

    public init(directory: URL, fallback: URL) {
        file = directory.appending(path: "lut-path.txt")
        self.fallback = fallback
    }

    public var url: URL {
        let text = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? URL(filePath: text!, directoryHint: .isDirectory) : fallback
    }

    public func set(_ url: URL) throws {
        try url.path.write(to: file, atomically: true, encoding: .utf8)
    }
}
