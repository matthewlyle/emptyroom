import CoreGraphics

/// Display-encoded histogram of an image: 256 bins each for red, green and blue, each scaled so its
/// tallest bin is 1.
public struct Histogram: Sendable {
    public let red: [Float], green: [Float], blue: [Float]

    public init?(_ image: CGImage, maxSide: Int = 256) {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let (w, h) = (max(Int(Double(image.width) * scale), 1), max(Int(Double(image.height) * scale), 1))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: PhotoRenderer.displayColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var bins = [[Float]](repeating: [Float](repeating: 0, count: 256), count: 3)
        for p in stride(from: 0, to: data.count, by: 4) {
            for c in 0..<3 { bins[c][Int(data[p + c])] += 1 }
        }
        func normalized(_ b: [Float]) -> [Float] {
            // Ignore the end bins when scaling so clipped pixels don't flatten the rest.
            let top = b[1..<255].max() ?? 0
            return b.map { top > 0 ? min($0 / top, 1) : 0 }
        }
        (red, green, blue) = (normalized(bins[0]), normalized(bins[1]), normalized(bins[2]))
    }
}
