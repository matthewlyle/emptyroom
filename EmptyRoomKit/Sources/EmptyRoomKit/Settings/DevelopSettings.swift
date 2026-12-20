import Foundation

/// A set of develop parameters under Lightroom's own names (`Exposure2012`, `Contrast2012`, …).
/// Missing keys mean "default". The renderer reads only the keys it supports.
public struct DevelopSettings: Codable, Equatable, Sendable {
    public var values: [String: JSONValue]

    public init(_ values: [String: JSONValue] = [:]) {
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        values = try decoder.singleValueContainer().decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }

    public func number(_ key: String) -> Double? {
        if case .number(let v) = values[key] { return v }
        return nil
    }

    /// A Lightroom flag: `True` in an XMP, or 1.
    public func flag(_ key: String) -> Bool {
        switch values[key] {
        case .bool(let b): b
        case .number(let n): n != 0
        default: false
        }
    }

    public func string(_ key: String) -> String? {
        if case .string(let v) = values[key] { return v }
        return nil
    }

    /// Applies `other` on top of these settings: keys it sets overwrite, every other key is kept.
    public mutating func merge(_ other: DevelopSettings) {
        values.merge(other.values) { _, new in new }
    }

    public func merging(_ other: DevelopSettings) -> DevelopSettings {
        var copy = self
        copy.merge(other)
        return copy
    }

    public static let `default` = DevelopSettings()
}
