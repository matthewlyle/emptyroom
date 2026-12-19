import Foundation

/// Reads the Lua table literal inside a `.lrtemplate` file: `name = value` entries, bare lists,
/// strings, numbers, booleans and `--` comments. Tables with only bare entries become arrays.
struct LuaTable {
    struct SyntaxError: Error, CustomStringConvertible {
        var description: String
    }

    private let bytes: [UInt8]
    private var i = 0

    static func parse(_ text: String) throws -> JSONValue {
        var p = LuaTable(bytes: Array(text.utf8))
        // Some files start with stray non-ASCII bytes (a BOM, a stray Ω); Lightroom ignores them.
        while let c = p.peek, c >= 0x80 { p.i += 1 }
        p.skipSpace()
        // `s = { … }` or `return { … }`: skip the prefix.
        if p.peek != UInt8(ascii: "{") {
            _ = try p.identifier()
            p.skipSpace()
            if p.peek == UInt8(ascii: "=") { p.i += 1 }
        }
        let value = try p.value()
        p.skipSpace()
        return value
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private var peek: UInt8? { i < bytes.count ? bytes[i] : nil }

    private mutating func skipSpace() {
        while let c = peek {
            if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D { i += 1 }
            else if c == UInt8(ascii: "-"), i + 1 < bytes.count, bytes[i + 1] == UInt8(ascii: "-") {
                while let d = peek, d != 0x0A { i += 1 }
            } else { break }
        }
    }

    private func isIdentifier(_ c: UInt8) -> Bool {
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == UInt8(ascii: "_")
    }

    private mutating func identifier() throws -> String {
        let start = i
        while let c = peek, isIdentifier(c) { i += 1 }
        guard i > start else { throw SyntaxError(description: "unexpected byte at \(i)") }
        return String(decoding: bytes[start..<i], as: UTF8.self)
    }

    private mutating func string() throws -> String {
        let quote = bytes[i]
        i += 1
        var out: [UInt8] = []
        while let c = peek {
            i += 1
            if c == quote { return String(decoding: out, as: UTF8.self) }
            if c == UInt8(ascii: "\\"), let n = peek {
                i += 1
                switch n {
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "r"): out.append(0x0D)
                default: out.append(n)
                }
            } else { out.append(c) }
        }
        throw SyntaxError(description: "unterminated string")
    }

    private mutating func value() throws -> JSONValue {
        skipSpace()
        guard let c = peek else { throw SyntaxError(description: "unexpected end") }
        if c == UInt8(ascii: "{") { return try table() }
        if c == UInt8(ascii: "\"") || c == UInt8(ascii: "'") { return .string(try string()) }
        if c == UInt8(ascii: "-") || c == UInt8(ascii: "+") || c == UInt8(ascii: ".") || (c >= 48 && c <= 57) {
            let start = i
            i += 1
            while let d = peek, isIdentifier(d) || d == UInt8(ascii: ".") || ((d == UInt8(ascii: "-") || d == UInt8(ascii: "+")) && (bytes[i - 1] | 0x20) == UInt8(ascii: "e")) { i += 1 }
            let text = String(decoding: bytes[start..<i], as: UTF8.self)
            guard let n = Double(text) else { throw SyntaxError(description: "bad number \(text)") }
            return .number(n)
        }
        switch try identifier() {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "nil": return .null
        case let word: throw SyntaxError(description: "unexpected \(word)")
        }
    }

    private mutating func table() throws -> JSONValue {
        i += 1  // {
        var object: [String: JSONValue] = [:]
        var list: [JSONValue] = []
        while true {
            skipSpace()
            guard let c = peek else { throw SyntaxError(description: "unterminated table") }
            if c == UInt8(ascii: "}") { i += 1; break }
            if c == UInt8(ascii: ",") || c == UInt8(ascii: ";") { i += 1; continue }
            if let key = try entryKey() {
                object[key] = try value()
            } else {
                list.append(try value())
            }
        }
        return object.isEmpty ? .array(list) : .object(object)
    }

    /// Consumes `name =` or `["name"] =` and returns the name; nil (nothing consumed) for a bare entry.
    private mutating func entryKey() throws -> String? {
        let start = i
        var key: String?
        if peek == UInt8(ascii: "[") {
            i += 1
            skipSpace()
            if peek == UInt8(ascii: "\"") || peek == UInt8(ascii: "'") { key = try string() }
            else if case .number(let n) = try value() { key = String(Int(n)) }
            skipSpace()
            guard peek == UInt8(ascii: "]") else { throw SyntaxError(description: "expected ] at \(i)") }
            i += 1
        } else if let c = peek, isIdentifier(c), !(c >= 48 && c <= 57) {
            key = try identifier()
        }
        skipSpace()
        if let key, peek == UInt8(ascii: "="), i + 1 < bytes.count, bytes[i + 1] != UInt8(ascii: "=") {
            i += 1
            return key
        }
        i = start
        return nil
    }
}
