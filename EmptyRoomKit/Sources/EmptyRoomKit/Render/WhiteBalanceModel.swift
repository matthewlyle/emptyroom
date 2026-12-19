import CoreImage
import Foundation
import simd

/// A fast stand-in for re-decoding the raw at another white balance, used while a white balance
/// slider is being dragged (the decode costs ~25 ms whatever the scale; a frame is 16.7 ms).
///
/// White balance is a per-channel gain in camera space, so in the working space it is close to a
/// 3x3 matrix. This fits that matrix, relative to the as-shot decode, from a few small decodes of
/// the photo at a grid of temperatures and tints. The result is approximate: the editor shows it
/// while dragging and renders the real decode once the drag settles.
struct WhiteBalanceModel: Sendable {
    private let temperatures: [Float]
    private let tints: [Float]
    private let byTemperature: [simd_double3x3]
    private let byTint: [simd_double3x3]

    /// The matrix to apply to the as-shot decode to approximate a decode at this white balance.
    func matrix(temperature: Float, tint: Float) -> simd_double3x3 {
        Self.interpolate(byTemperature, at: log(temperature), over: temperatures.map(log))
            * Self.interpolate(byTint, at: tint, over: tints)
    }

    static func build(url: URL, context: CIContext, space: CGColorSpace,
                      asShot: (temperature: Float, tint: Float)) -> WhiteBalanceModel? {
        guard let filter = CIRAWFilter(imageURL: url) else { return nil }
        filter.scaleFactor = 0.125
        func sample(_ temperature: Float, _ tint: Float) -> [SIMD3<Double>]? {
            filter.neutralTemperature = temperature
            filter.neutralTint = tint
            guard let image = filter.outputImage else { return nil }
            let w = Int(image.extent.width), h = Int(image.extent.height)
            var pixels = [Float16](repeating: 0, count: w * h * 4)
            pixels.withUnsafeMutableBytes {
                context.render(image, toBitmap: $0.baseAddress!, rowBytes: w * 8, bounds: image.extent,
                               format: .RGBAh, colorSpace: space)
            }
            var out: [SIMD3<Double>] = []
            for y in stride(from: 0, to: h, by: 5) {
                for x in stride(from: 0, to: w, by: 5) {
                    let i = (y * w + x) * 4
                    out.append(SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])))
                }
            }
            return out
        }
        guard let base = sample(asShot.temperature, asShot.tint) else { return nil }

        func fit(_ target: [SIMD3<Double>]) -> simd_double3x3? {
            // Least squares M = (sum y xT)(sum x xT)^-1 over unclipped, non-black pixels.
            var xx = simd_double3x3(), yx = simd_double3x3()
            var count = 0
            for (x, y) in zip(base, target) where x.max() < 0.9 && y.max() < 0.9 && x.min() > 0.002 && y.min() > 0.002 {
                xx += simd_double3x3(columns: (x * x.x, x * x.y, x * x.z))
                yx += simd_double3x3(columns: (y * x.x, y * x.y, y * x.z))
                count += 1
            }
            guard count > 100, abs(xx.determinant) > 1e-12 else { return nil }
            return yx * xx.inverse
        }

        let temperatures = Array(Set((0..<17).map { 2000 * pow(25, Float($0) / 16) } + [asShot.temperature])).sorted()
        let tints = Array(Set(stride(from: Float(-150), through: 150, by: 50) + [asShot.tint])).sorted()
        var byTemperature: [simd_double3x3] = [], byTint: [simd_double3x3] = []
        for t in temperatures {
            guard let s = t == asShot.temperature ? base : sample(t, asShot.tint), let m = fit(s) else { return nil }
            byTemperature.append(m)
        }
        for n in tints {
            guard let s = n == asShot.tint ? base : sample(asShot.temperature, n), let m = fit(s) else { return nil }
            byTint.append(m)
        }
        return WhiteBalanceModel(temperatures: temperatures, tints: tints, byTemperature: byTemperature, byTint: byTint)
    }

    private static func interpolate(_ matrices: [simd_double3x3], at x: Float, over xs: [Float]) -> simd_double3x3 {
        if x <= xs[0] { return matrices[0] }
        guard let hi = xs.firstIndex(where: { $0 >= x }) else { return matrices[matrices.count - 1] }
        let f = Double((x - xs[hi - 1]) / (xs[hi] - xs[hi - 1]))
        return matrices[hi - 1] * (1 - f) + matrices[hi] * f
    }
}
