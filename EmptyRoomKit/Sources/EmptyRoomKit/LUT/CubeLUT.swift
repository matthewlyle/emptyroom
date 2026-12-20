import Foundation

/// Why a `.cube` file can't be used. `description` is what the user sees.
public enum CubeLUTError: Error, Equatable, CustomStringConvertible, Sendable {
    case noSize
    case bothSizes
    case badSize(String)
    case tooLarge(kind: String, size: Int, limit: Int)
    case unsupportedDomain
    case badLine(Int, String)
    case wrongCount(expected: Int, found: Int)

    public var description: String {
        switch self {
        case .noSize: "No LUT_1D_SIZE or LUT_3D_SIZE line, so this isn’t a .cube LUT."
        case .bothSizes: "The file has both LUT_1D_SIZE and LUT_3D_SIZE; only one is supported."
        case .badSize(let text): "“\(text)” isn’t a valid LUT size."
        case .tooLarge(let kind, let size, let limit): "The \(kind) LUT is \(size) points per side; the most supported is \(limit)."
        case .unsupportedDomain: "DOMAIN_MIN and DOMAIN_MAX other than 0 and 1 aren’t supported."
        case .badLine(let line, let text): "Line \(line) isn’t three numbers: “\(text)”."
        case .wrongCount(let expected, let found): "Expected \(expected) rows of values but found \(found)."
        }
    }
}

/// A parsed Adobe/Resolve `.cube` file: a 1D curve per channel or a 3D lattice, in the display-encoded
/// color the file's author graded in. Values are RGB triples, red varying fastest in a 3D table.
public struct CubeLUT: Equatable, Sendable {
    public enum Kind: Sendable { case oneD, threeD }

    public static let max3DSize = 64
    public static let max1DSize = 65536

    public let kind: Kind
    public let size: Int
    public let table: [Float]

    public init(kind: Kind, size: Int, table: [Float]) {
        self.kind = kind
        self.size = size
        self.table = table
    }

    public static func parse(_ text: String) throws -> CubeLUT {
        var oneD: Int?, threeD: Int?
        var table: [Float] = []
        var lineNumber = 0
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            lineNumber += 1
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            switch words[0] {
            case "TITLE": continue
            case "LUT_1D_SIZE", "LUT_3D_SIZE":
                guard words.count == 2, let n = Int(words[1]), n >= 2 else { throw CubeLUTError.badSize(words.dropFirst().joined(separator: " ")) }
                let is1D = words[0] == "LUT_1D_SIZE"
                if is1D { oneD = n } else { threeD = n }
                if oneD != nil, threeD != nil { throw CubeLUTError.bothSizes }
                let limit = is1D ? max1DSize : max3DSize
                if n > limit { throw CubeLUTError.tooLarge(kind: is1D ? "1D" : "3D", size: n, limit: limit) }
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let want: Float = words[0] == "DOMAIN_MIN" ? 0 : 1
                let values = words.dropFirst().compactMap(Float.init)
                guard values.count == 3, words.count == 4, values.allSatisfy({ $0 == want }) else { throw CubeLUTError.unsupportedDomain }
            default:
                guard oneD != nil || threeD != nil else { throw CubeLUTError.noSize }
                let values = words.compactMap(Float.init)
                guard words.count == 3, values.count == 3, values.allSatisfy(\.isFinite) else {
                    throw CubeLUTError.badLine(lineNumber, String(line.prefix(40)))
                }
                table += values
            }
        }
        guard let size = oneD ?? threeD else { throw CubeLUTError.noSize }
        let kind: Kind = oneD != nil ? .oneD : .threeD
        let expected = kind == .oneD ? size : size * size * size
        guard table.count == expected * 3 else { throw CubeLUTError.wrongCount(expected: expected, found: table.count / 3) }
        return CubeLUT(kind: kind, size: size, table: table)
    }

    /// The lattice Core Image's color cube filter takes: RGBA Float32, red fastest, each entry
    /// moved `opacity` of the way from the unchanged color to the LUT's result. A 1D LUT is expanded
    /// to a 3D lattice by running each channel through its own curve.
    public func cubeData(opacity: Double) -> (dimension: Int, data: Data) {
        let n = kind == .threeD ? size : min(size, Self.max3DSize)
        let k = Float(min(max(opacity, 0), 1))
        var out = [Float](repeating: 1, count: n * n * n * 4)
        let last = Float(n - 1)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let i = ((b * n + g) * n + r) * 4
                    let input = (Float(r) / last, Float(g) / last, Float(b) / last)
                    let mapped: (Float, Float, Float)
                    if kind == .threeD {
                        let j = ((b * n + g) * n + r) * 3
                        mapped = (table[j], table[j + 1], table[j + 2])
                    } else {
                        mapped = (curve(0, input.0), curve(1, input.1), curve(2, input.2))
                    }
                    out[i] = input.0 + (mapped.0 - input.0) * k
                    out[i + 1] = input.1 + (mapped.1 - input.1) * k
                    out[i + 2] = input.2 + (mapped.2 - input.2) * k
                }
            }
        }
        return (n, out.withUnsafeBufferPointer { Data(buffer: $0) })
    }

    private func curve(_ channel: Int, _ x: Float) -> Float {
        let p = min(max(x, 0), 1) * Float(size - 1)
        let i = min(Int(p), size - 2)
        let t = p - Float(i)
        return table[i * 3 + channel] * (1 - t) + table[(i + 1) * 3 + channel] * t
    }
}
