import CoreGraphics

/// Display-encoded histogram of an image: 256 bins each for red, green and blue, each scaled so its
/// tallest bin is 1. `luminance` is the same for the working space's luminance weights.
public struct Histogram: Sendable, Equatable {
    public let red: [Float], green: [Float], blue: [Float], luminance: [Float]
    /// Some pixel has a channel at or near 0 (shadows) or 255 (highlights), in a share worth warning about.
    public let clipsShadows: Bool, clipsHighlights: Bool

    /// Share of pixels that must clip before the histogram warns, so one hot pixel doesn't light it.
    static let warnShare = 0.001

    /// 8-bit display values counted as clipped: the overlay and the threshold view use the same cut.
    public static let shadowClip: UInt8 = 1, highlightClip: UInt8 = 254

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
        var bins = [[Float]](repeating: [Float](repeating: 0, count: 256), count: 4)
        var (shadows, highlights) = (0, 0)
        let lw = SIMD3<Float>(WorkingSpace.luminanceWeights)
        for p in stride(from: 0, to: data.count, by: 4) {
            let (r, g, b) = (data[p], data[p + 1], data[p + 2])
            bins[0][Int(r)] += 1; bins[1][Int(g)] += 1; bins[2][Int(b)] += 1
            bins[3][Int((lw.x * Float(r) + lw.y * Float(g) + lw.z * Float(b)).rounded())] += 1
            if min(r, g, b) <= Histogram.shadowClip { shadows += 1 }
            if max(r, g, b) >= Histogram.highlightClip { highlights += 1 }
        }
        let share = Histogram.warnShare * Double(w * h)
        (clipsShadows, clipsHighlights) = (Double(shadows) > share, Double(highlights) > share)
        func normalized(_ b: [Float]) -> [Float] {
            // Ignore the end bins when scaling so clipped pixels don't flatten the rest.
            let top = b[1..<255].max() ?? 0
            return b.map { top > 0 ? min($0 / top, 1) : 0 }
        }
        (red, green, blue, luminance) = (normalized(bins[0]), normalized(bins[1]), normalized(bins[2]), normalized(bins[3]))
    }
}
