import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// Renders a raw to a Display P3 bitmap. The view only displays what this returns.
public final class PhotoRenderer: @unchecked Sendable {
    public static let shared = PhotoRenderer()
    public static let workingColorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    public static let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!

    /// Render scales the editor asks for, as fractions of full resolution. 1 is only used at 1:1.
    public static let scaleSteps: [Double] = [0.125, 0.25, 0.5, 1]

    private let context: CIContext
    /// The raw decoder for the last photo rendered: sliders re-render the same photo many times a second.
    private let lock = NSLock()
    /// The developed raw as a float bitmap for one (photo, scale, white balance): moving a
    /// later-stage slider reuses it instead of decoding the raw again.
    /// `base` is the key without the decoder's detail amounts, which `amounts` holds, so a drag draft can tell
    /// a detail-only change from a new decode.
    private var developed: (key: String, base: String, amounts: [Float], image: CIImage)?
    /// Fitted once per photo in the background, by `asShotWhiteBalance`.
    private var whiteBalanceModels: [URL: WhiteBalanceModel] = [:]
    private var cached: (url: URL, filter: CIRAWFilter, asShot: (temperature: Float, tint: Float))?
    /// The decoder's own detail settings for the cached photo; settings override them, absent keys restore them.
    private var detailDefaults = DetailGroup.Defaults?.none
    private var cameraCrop: CameraCrop?

    public init() {
        context = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
            .cacheIntermediates: false,
        ])
    }

    /// The smallest step that still has at least one rendered pixel per displayed pixel.
    public static func scale(forZoom zoom: Double) -> Double {
        scaleSteps.first { $0 >= zoom } ?? 1
    }

    /// Full-resolution size with orientation applied. Cheap: nothing is rendered.
    public func fullSize(at url: URL) -> CGSize? {
        guard let image = CIRAWFilter(imageURL: url)?.outputImage else { return nil }
        return image.extent.size
    }

    /// The JPEG embedded in the raw, oriented, as a Display P3 bitmap. Fast; used until the render lands.
    public func embeddedPreview(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The camera's white balance, which "As Shot" renders with and the sliders reset to.
    public func asShotWhiteBalance(at url: URL) -> (temperature: Double, tint: Double)? {
        lock.lock()
        let decoded = decoder(for: url)
        let hasModel = whiteBalanceModels[url] != nil
        lock.unlock()
        guard let (_, asShot) = decoded else { return nil }
        if !hasModel,
           let model = WhiteBalanceModel.build(
            url: url, context: context, space: Self.workingColorSpace, asShot: asShot) {
            lock.lock()
            whiteBalanceModels[url] = model
            lock.unlock()
        }
        return (Double(asShot.temperature), Double(asShot.tint))
    }

    /// The decoder's detail settings for this photo, which the Detail sliders reset to.
    public func detailDefaults(at url: URL) -> DetailGroup.Defaults? {
        lock.lock()
        defer { lock.unlock() }
        guard decoder(for: url) != nil else { return nil }
        return detailDefaults
    }

    /// Caller holds `lock`.
    private func decoder(for url: URL) -> (CIRAWFilter, (temperature: Float, tint: Float))? {
        if cached?.url != url {
            cached = CIRAWFilter(imageURL: url).map { (url, $0, ($0.neutralTemperature, $0.neutralTint)) }
            detailDefaults = cached.map { DetailGroup.Defaults($0.filter) }
            cameraCrop = CameraCrop(at: url)
        }
        return cached.map { ($0.filter, $0.asShot) }
    }

    /// Content headroom (multiples of SDR white) at HDR 100: what the decode keeps plus Exposure room.
    public static let contentHeadroom = 4.0

    /// The headroom the HDR slider asks for in `settings`: 1 (SDR) at 0, up to `contentHeadroom`.
    public static func headroom(of settings: DevelopSettings) -> Double {
        1 + (contentHeadroom - 1) * (settings.number("hdr") ?? 0) / 100
    }

    /// Renders the raw at `scale` (1 = full resolution) with `settings`, as an SDR bitmap in `output`.
    /// With HDR above 0 the range above white is tone-mapped into SDR, not clipped.
    public func render(
        at url: URL, settings: DevelopSettings, scale: Double, output: OutputGamut = .displayP3
    ) -> CGImage? {
        render(at: url, settings: settings, scale: scale, draft: false, output: output)?.image
    }

    /// Like `render`, but when white balance changed and the raw would have to be decoded again,
    /// approximates the new white balance from the as-shot decode instead, so a drag fits one
    /// frame. `isDraft` says the result is that approximation: the caller refines it once the
    /// drag settles. Falls back to the real decode while the approximation is still being built.
    public func render(
        at url: URL, settings: DevelopSettings, scale: Double, draft: Bool, output: OutputGamut = .displayP3
    ) -> (image: CGImage, isDraft: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        guard let (staged, isDraft) = stage(at: url, settings: settings, scale: scale, draft: draft) else { return nil }
        var image = staged
        let headroom = Self.headroom(of: settings)
        if headroom > 1 { image = Self.toneMapped(image, from: headroom, to: 1) }
        return context.createCGImage(
            output.mapped(image), from: image.extent, format: .RGBA8, colorSpace: output.colorSpace)
            .map { ($0, isDraft) }
    }

    /// Like `render(…draft:)` for an EDR display: half-float extended linear Display P3 that keeps
    /// the light above SDR white, up to `headroom(of: settings)`. The view maps it to the screen.
    public func renderExtended(
        at url: URL, settings: DevelopSettings, scale: Double, draft: Bool
    ) -> (image: CGImage, histogram: Histogram?, isDraft: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        guard let (image, isDraft) = stage(at: url, settings: settings, scale: scale, draft: draft) else { return nil }
        // The gamut map reads 1.0 as the gamut's edge: map relative to the headroom, then scale back.
        let h = CGFloat(Self.headroom(of: settings))
        let scaled = image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1 / h, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1 / h, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 1 / h, w: 0),
        ])
        let mapped = OutputGamut.displayP3.mapped(scaled).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: h, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: h, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: h, w: 0),
        ])
        guard let bitmap = context.createCGImage(
            mapped, from: image.extent, format: .RGBAh, colorSpace: Self.workingColorSpace)
        else { return nil }
        // The histogram reads what an SDR screen shows (tone-mapped, then clamped), from a small copy.
        let side = Double(max(bitmap.width, bitmap.height))
        let small = Self.toneMapped(CIImage(cgImage: bitmap, options: [.colorSpace: Self.workingColorSpace]), from: h, to: 1)
            .transformed(by: CGAffineTransform(scaleX: min(1, 256 / side), y: min(1, 256 / side)))
        let histogram = context.createCGImage(small, from: small.extent, format: .RGBA8, colorSpace: Self.displayColorSpace)
            .flatMap { Histogram($0) }
        return (bitmap, histogram, isDraft)
    }

    /// Compresses `image`, whose brightest light is `source` times SDR white, to `target` times.
    public static func toneMapped(_ image: CIImage, from source: Double, to target: Double) -> CIImage {
        guard target < source else { return image }
        return image.applyingFilter("CIToneMapHeadroom", parameters: [
            "inputSourceHeadroom": source, "inputTargetHeadroom": target,
        ])
    }

    /// The edited image in extended linear Display P3, light above 1.0 scaled by the HDR slider.
    private func stage(
        at url: URL, settings: DevelopSettings, scale: Double, draft: Bool
    ) -> (CIImage, Bool)? {
        guard let (filter, asShot) = decoder(for: url) else { return nil }
        filter.scaleFactor = Float(scale)
        // Keep what the raw holds above SDR white; Highlights and Whites work on it.
        filter.extendedDynamicRangeAmount = 2
        // Every stage owns the keys it reads; reset the raw stage's before applying.
        filter.neutralTemperature = asShot.temperature
        filter.neutralTint = asShot.tint
        for group in AdjustmentGroups.all { group.configure(filter, settings: settings) }
        let (temperature, tint) = (filter.neutralTemperature, filter.neutralTint)
        guard let detailDefaults else { return nil }
        let amounts = detailDefaults.amounts(for: settings)
        let noise = amounts.map { String($0) }.joined(separator: ",")
        let base = "\(url.path)|\(scale)|\(temperature)|\(tint)"
        let key = "\(base)|\(noise)"
        var image: CIImage
        var isDraft = false
        if let developed, developed.key == key {
            image = developed.image
        } else if draft, let developed, developed.base == base {
            // Only the decoder's detail amounts moved: approximate them on the cached decode.
            image = Self.approximateDetail(developed.image, from: developed.amounts, to: amounts, scale: scale)
            isDraft = true
        } else if draft, let model = whiteBalanceModels[url] {
            // Decode as shot (once per scale), then shift it by the fitted matrix.
            filter.neutralTemperature = asShot.temperature
            filter.neutralTint = asShot.tint
            let asShotBase = "\(url.path)|\(scale)|\(asShot.temperature)|\(asShot.tint)"
            guard let decoded = develop(filter, key: "\(asShotBase)|\(noise)", base: asShotBase, amounts: amounts) else { return nil }
            let m = model.matrix(temperature: temperature, tint: tint)
            image = decoded.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: m[0][0], y: m[1][0], z: m[2][0], w: 0),
                "inputGVector": CIVector(x: m[0][1], y: m[1][1], z: m[2][1], w: 0),
                "inputBVector": CIVector(x: m[0][2], y: m[1][2], z: m[2][2], w: 0),
            ])
            isDraft = true
        } else {
            guard let developed = develop(filter, key: key, base: base, amounts: amounts) else { return nil }
            image = developed
        }
        if let cameraCrop, !CameraCrop.showsSensor(settings) {
            let rect = cameraCrop.rect(in: image.extent)
            image = image.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        }
        let renderContext = RenderContext(scale: scale)
        for group in AdjustmentGroups.all { image = group.apply(to: image, settings: settings, context: renderContext) }
        if let hdr = settings.number("hdr"), hdr > 0 {
            image = MetalKernels.headroomAmount.apply(extent: image.extent, arguments: [image, Float(hdr / 100)]) ?? image
        }
        return (image, isDraft)
    }

    /// The developed raw for `key`, from the cache or decoded now. Caller holds `lock`.
    private func develop(_ filter: CIRAWFilter, key: String, base: String, amounts: [Float]) -> CIImage? {
        if let developed, developed.key == key { return developed.image }
        DetailGroup.apply(amounts, to: filter)
        guard let raw = filter.outputImage,
              let bitmap = context.createCGImage(
                raw, from: raw.extent, format: .RGBAh, colorSpace: Self.workingColorSpace)
        else { return nil }
        let image = CIImage(cgImage: bitmap, options: [.colorSpace: Self.workingColorSpace])
        developed = (key, base, amounts, image)
        return image
    }

    /// A stand-in for re-decoding with other detail amounts, good enough while a slider is being dragged:
    /// one 3x3 convolution that sharpens for more sharpness/detail and softens for less sharpness or more
    /// noise reduction, a fraction of a frame at preview scale. Amounts are `[sharpness, detail, luminance
    /// noise, color noise, moiré]`; color noise and moiré only show in the settled render, which replaces this.
    static func approximateDetail(_ image: CIImage, from old: [Float], to new: [Float], scale: Double) -> CIImage {
        let sharpen = Double(new[0] - old[0]) + 0.5 * Double(new[1] - old[1])
        let noise = Double(new[2] - old[2]) + 0.5 * Double(new[3] - old[3])
        // 1.0 of sharpness is the decoder's default; positive s sharpens, negative blurs.
        let s = min(max(sharpen * 0.6 - max(noise, 0) * 0.5, -1.2), 2)
        guard abs(s) > 0.01 else { return image }
        // (1 + s) * identity - s * box blur.
        let side = -s / 9, center = 1 + s + side
        let weights = CIVector(values: [side, side, side, side, center, side, side, side, side].map { CGFloat($0) }, count: 9)
        return image
            .applyingFilter("CIConvolution3X3", parameters: ["inputWeights": weights, "inputBias": 0])
            .cropped(to: image.extent)
    }
}
