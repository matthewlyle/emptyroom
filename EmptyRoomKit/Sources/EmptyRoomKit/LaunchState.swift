import Foundation

/// The state a debug build opens in, from `-fixture <name>`, `-settings <json>` and
/// `-panel <name>`. Release builds never read these.
public struct LaunchState: Equatable, Sendable {
    /// Substring of a fixture file name, e.g. `ILCE-7M3` or `RX100M3`.
    public var fixture: String?
    /// A JSON object of settings, kept as written until the settings model exists.
    public var settings: [String: JSONValue]?
    /// Name of the panel to show open, e.g. `adjustments`.
    public var panel: String?
    /// The Albums folder exports default to, from `-albums <path>`.
    public var albums: String?
    /// Set when `-settings` was present but not a JSON object.
    public var settingsError: String?

    public init(fixture: String? = nil, settings: [String: JSONValue]? = nil, panel: String? = nil, settingsError: String? = nil) {
        self.fixture = fixture
        self.settings = settings
        self.panel = panel
        self.settingsError = settingsError
    }

    public init(arguments: [String]) {
        #if DEBUG
        func value(after flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        fixture = value(after: "-fixture")
        panel = value(after: "-panel")
        albums = value(after: "-albums")
        if let json = value(after: "-settings") {
            do {
                settings = try JSONDecoder().decode([String: JSONValue].self, from: Data(json.utf8))
            } catch {
                settingsError = "\(error)"
            }
        }
        #endif
    }

    /// The first raw in `directory` whose name contains `fixture`.
    public func fixtureURL(in directory: URL) -> URL? {
        guard let fixture else { return nil }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().first { $0.localizedCaseInsensitiveContains(fixture) }
            .map { directory.appending(path: $0) }
    }
}

public enum JSONValue: Codable, Equatable, Sendable {
    case number(Double)
    case string(String)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}
