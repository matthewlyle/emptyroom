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

    public static let `default` = DevelopSettings()
}
