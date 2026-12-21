import CoreGraphics
import Foundation

extension PhotoRenderer {
    /// The temperature and tint that make the photo neutral at `photoPoint`: a point in the photo
    /// as shown (after crop and orientation, full-resolution pixels, y up, as `PhotoViewport`
    /// reports it). Nil when the point is too dark or too clipped to tell.
    ///
    /// Renders small copies of the photo at trial white balances and drives the ratios of the
    /// point's linear red and blue to its green to 1 with Newton steps, so the answer holds for
    /// the real decoder, whatever it does between the two numbers and the pixels.
    public func pickWhiteBalance(
        at url: URL, settings: DevelopSettings, photoPoint: CGPoint
    ) -> (temperature: Double, tint: Double)? {
        guard let asShot = asShotWhiteBalance(at: url) else { return nil }
        let group = WhiteBalanceGroup()
        var geometry: [String: JSONValue] = [:]
        for key in CropFrame.keys + [CropOrientation.key, CameraCrop.key] { geometry[key] = settings.values[key] }
        let scale = 0.25
        let (tMin, tMax) = (group.parameters[0].range.lowerBound, group.parameters[0].range.upperBound)
        let (nMin, nMax) = (group.parameters[1].range.lowerBound, group.parameters[1].range.upperBound)

        /// ln(r/g), ln(b/g) of the point at a white balance.
        func error(_ logT: Double, _ tint: Double) -> SIMD2<Double>? {
            var values = geometry
            values[WhiteBalanceGroup.mode] = .string(WhiteBalanceGroup.custom)
            values[WhiteBalanceGroup.temperature] = .number(exp(logT))
            values[WhiteBalanceGroup.tint] = .number(tint)
            guard let image = render(at: url, settings: DevelopSettings(values), scale: scale),
                  let c = Self.meanLinear(image, around: CGPoint(x: photoPoint.x * scale, y: Double(image.height) - photoPoint.y * scale), radius: 2),
                  c.x > 1e-3, c.y > 1e-3, c.z > 1e-3
            else { return nil }
            return SIMD2(log(c.x / c.y), log(c.z / c.y))
        }

        let current = group.custom(in: settings)
        var logT = log(min(max(current?.temperature ?? asShot.temperature, tMin), tMax))
        var tint = min(max(current?.tint ?? asShot.tint, nMin), nMax)
        var best: (error: Double, logT: Double, tint: Double)?
        for _ in 0..<8 {
            guard let e = error(logT, tint) else { return nil }
            let size = (e * e).sum().squareRoot()
            if best == nil || size < best!.error { best = (size, logT, tint) }
            if size < 0.002 { break }
            guard let et = error(logT + 0.03, tint), let en = error(logT, tint + 3) else { return nil }
            // Solve J·d = -e for d = (ΔlnT, Δtint).
            let a = (et - e) / 0.03, b = (en - e) / 3
            let det = a.x * b.y - b.x * a.y
            guard abs(det) > 1e-9 else { break }
            let dT = (-e.x * b.y + e.y * b.x) / det
            let dN = (-a.x * e.y + a.y * e.x) / det
            logT = min(max(logT + min(max(dT, -0.5), 0.5), log(tMin)), log(tMax))
            tint = min(max(tint + min(max(dN, -50), 50), nMin), nMax)
        }
        guard let best, best.error < 0.02 else { return nil }
        return (exp(best.logT), best.tint)
    }

    /// The mean of the (2·radius+1)² pixels around `p` (row 0 at the top), as linear Display P3.
    private static func meanLinear(_ image: CGImage, around p: CGPoint, radius: Int) -> SIMD3<Double>? {
        let w = image.width, h = image.height
        let x0 = max(Int(p.x.rounded()) - radius, 0), x1 = min(Int(p.x.rounded()) + radius, w - 1)
        let y0 = max(Int(p.y.rounded()) - radius, 0), y1 = min(Int(p.y.rounded()) + radius, h - 1)
        guard x0 <= x1, y0 <= y1 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: displayColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        func linear(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var sum = SIMD3<Double>()
        for y in y0...y1 {
            for x in x0...x1 {
                let i = (y * w + x) * 4
                sum += SIMD3(linear(px[i]), linear(px[i + 1]), linear(px[i + 2]))
            }
        }
        return sum / Double((x1 - x0 + 1) * (y1 - y0 + 1))
    }
}
