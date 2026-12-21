import AppKit
import CoreImage
import EmptyRoomKit
import MetalKit
import OSLog
import SwiftUI

struct PhotoView: NSViewRepresentable {
    let url: URL?
    let settings: DevelopSettings
    let targeted: TargetedAdjustment
    let clipping: ClippingModel
    let compare: CompareMode
    let picker: WhiteBalancePicker
    let onTargetedChange: (String, Double) -> Void
    let onPickWhiteBalance: (CGPoint) -> Void

    func makeNSView(context: Context) -> PhotoMetalView { PhotoMetalView() }

    func updateNSView(_ view: PhotoMetalView, context: Context) {
        view.setTargeting(targeted, onChange: onTargetedChange)
        view.onHistogram = { [clipping] in clipping.histogram = $0 }
        view.setClipping(highlights: clipping.showHighlights, shadows: clipping.showShadows, threshold: clipping.threshold)
        view.setCompare(compare)
        view.setPicker(picker, onPick: onPickWhiteBalance)
        view.show(url: url, settings: settings)
    }
}

/// Metal-backed Display P3 view. Draws bitmaps from `PhotoRenderer`; owns zoom and pan input.
final class PhotoMetalView: MTKView {
    private let renderer = PhotoRenderer.shared
    private let ciContext: CIContext
    private let queue: MTLCommandQueue

    private var url: URL?
    private var settings = DevelopSettings.default
    private var viewport: PhotoViewport?
    /// The raw's full size with its own orientation; the viewport's image is this after crop and rotation.
    private var rawSize: CGSize?
    private var cameraCrop: CameraCrop?

    /// The size the photo opens at, before the Crop tool's own crop: the camera's frame unless the whole sensor is shown.
    private func baseSize(_ full: CGSize, _ settings: DevelopSettings) -> CGSize {
        cameraCrop?.size(of: full, settings: settings) ?? full
    }
    /// What is on screen: a bitmap and the factor from its pixels to full-resolution photo pixels.
    private var image: CIImage?
    private var imageToPhoto = 1.0
    /// Multiples of SDR white the on-screen bitmap can hold: 1 for an SDR bitmap, more for an extended one (HDR above 0).
    private var imageHeadroom = 1.0
    private var renderedScale = 0.0
    private var task: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    /// Settings change while a render is running: the running loop picks up the latest, never a queue.
    private var rendering = false
    private var rerender = false
    private let signposter = OSSignposter(subsystem: "gg.mld.emptyroom", category: "editor")
    private var targeted: TargetedAdjustment?
    private var picker: WhiteBalancePicker?
    private var onPickWhiteBalance: (CGPoint) -> Void = { _ in }
    /// The rendered bitmap read as raw 8-bit values (no color conversion), for the clipping views.
    private var mask: CIImage?
    private var maskHeadroom = 1.0
    private var showHighlights = false, showShadows = false
    private var threshold: ClippingModel.Threshold?
    var onHistogram: (Histogram?) -> Void = { _ in }
    private var onTargetedChange: (String, Double) -> Void = { _, _ in }
    /// The targeted-adjustment drag in progress: the setting it changes and its running value.
    private var targetDrag: (key: String, value: Double)?
    private var compare = CompareMode.off
    /// The photo with no adjustments but the current crop, for Before; nil until rendered.
    private var beforeImage: CIImage?
    private var beforeToPhoto = 1.0
    private var beforeKey: BeforeKey?

    private struct BeforeKey: Equatable {
        let url: URL
        let settings: DevelopSettings
        let scale: Double
    }

    init() {
        let device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue()!
        ciContext = CIContext(mtlCommandQueue: queue, options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
        ])
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgr10a2Unorm
        colorspace = PhotoRenderer.displayColorSpace
        framebufferOnly = false
        isPaused = true
        enableSetNeedsDisplay = true
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        (layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    // MARK: Loading

    func show(url newURL: URL?, settings newSettings: DevelopSettings) {
        guard newURL != url || newSettings != settings else { return }
        let sameURL = newURL == url
        url = newURL
        settings = newSettings
        debounce?.cancel()
        if sameURL {
            // A slider moved: keep drawing the last render and re-render with the new settings.
            fitCropSize()
            Task { [weak self] in await self?.renderForCurrentZoom(draft: true) }
            return
        }
        task?.cancel()
        guard let url = newURL else {
            image = nil
            viewport = nil
            needsDisplay = true
            return
        }
        setAccessibilityLabel(url.lastPathComponent)
        image = nil; viewport = nil; rawSize = nil; cameraCrop = nil; renderedScale = 0
        beforeImage = nil; beforeKey = nil
        let renderer = renderer
        task = Task { [weak self] in
            // Embedded preview first, so there is never a blank frame.
            async let size = Task.detached { renderer.fullSize(at: url) }.value
            async let preview = Task.detached { renderer.embeddedPreview(at: url) }.value
            async let camera = Task.detached { CameraCrop(at: url) }.value
            guard let full = await size, !Task.isCancelled else { return }
            guard let self else { return }
            rawSize = full
            cameraCrop = await camera
            viewport = PhotoViewport(
                imageSize: CropGroup.outputSize(of: baseSize(full, self.settings), settings: self.settings),
                viewSize: pixelSize)
            if let preview = await preview, !Task.isCancelled, let viewport {
                let cropped = CropGroup().apply(
                    to: CIImage(cgImage: preview), settings: self.settings, context: RenderContext(scale: 1))
                set(cropped, photoWidth: viewport.imageSize.width)
            }
            await self.renderForCurrentZoom()
        }
    }

    /// `draft`: a white balance drag may render at a lower scale; the full render follows once settings stop changing.
    private func renderForCurrentZoom(draft: Bool = false) async {
        if rendering { rerender = true; return }
        rendering = true
        defer { rendering = false }
        repeat {
            rerender = false
            guard let url, let viewport else { return }
            let scale = PhotoRenderer.scale(forZoom: viewport.zoom)
            let renderer = renderer, settings = settings
            let interval = signposter.beginInterval("render")
            let wantsHDR = PhotoRenderer.headroom(of: settings) > 1
            let (result, histogram) = await Task.detached { () -> ((image: CGImage, isDraft: Bool)?, Histogram?) in
                #if DEBUG
                let began = CACurrentMediaTime()
                #endif
                var hdrHistogram: Histogram?
                let result = wantsHDR
                    ? renderer.renderExtended(at: url, settings: settings, scale: scale, draft: draft).map {
                        hdrHistogram = $0.histogram
                        return ($0.image, $0.isDraft)
                    }
                    : renderer.render(at: url, settings: settings, scale: scale, draft: draft)
                #if DEBUG
                DragProfile.record(.render, CACurrentMediaTime() - began)
                #endif
                return (result, wantsHDR ? hdrHistogram : result.flatMap { Histogram($0.image) })
            }.value
            signposter.endInterval("render", interval)
            // Newer settings arrived while rendering: skip showing this one.
            guard !rerender, !Task.isCancelled, let result, self.url == url else { continue }
            renderedScale = result.isDraft ? 0 : scale
            set(CIImage(cgImage: result.image), photoWidth: Double(self.viewport?.imageSize.width ?? viewport.imageSize.width),
                headroom: wantsHDR ? PhotoRenderer.headroom(of: settings) : 1)
            if !wantsHDR { mask = CIImage(cgImage: result.image, options: [.colorSpace: NSNull()]) }
            onHistogram(histogram)
            needsDisplay = true
            if result.isDraft { scheduleRefine() }
            await renderBefore()
        } while rerender
    }

    func setCompare(_ new: CompareMode) {
        guard new != compare else { return }
        compare = new
        needsDisplay = true
        if new != .off { Task { [weak self] in await self?.renderBefore() } }
    }

    /// The settings Before shows: the crop and orientation only (no adjustments).
    private var beforeSettings: DevelopSettings {
        var values: [String: JSONValue] = [:]
        for key in CropFrame.keys + [CropOrientation.key, CameraCrop.key] { values[key] = settings.values[key] }
        return DevelopSettings(values)
    }

    /// Renders the Before image at the scale on screen, once per photo, crop and scale.
    private func renderBefore() async {
        guard compare != .off, let url, let viewport else { return }
        let scale = PhotoRenderer.scale(forZoom: viewport.zoom)
        let key = BeforeKey(url: url, settings: beforeSettings, scale: scale)
        guard key != beforeKey else { return }
        let renderer = renderer
        let cg = await Task.detached { renderer.render(at: key.url, settings: key.settings, scale: key.scale) }.value
        guard let cg, !Task.isCancelled, self.url == url, key.settings == beforeSettings else { return }
        beforeKey = key
        let ci = CIImage(cgImage: cg)
        beforeToPhoto = Double(self.viewport?.imageSize.width ?? viewport.imageSize.width) / ci.extent.width
        beforeImage = ci
        needsDisplay = true
    }

    /// A crop, rotation or flip changes the size of the photo on screen: fit the new size.
    private func fitCropSize() {
        guard let rawSize else { return }
        let size = CropGroup.outputSize(of: baseSize(rawSize, settings), settings: settings)
        guard viewport?.imageSize != size else { return }
        viewport = PhotoViewport(imageSize: size, viewSize: pixelSize)
        renderedScale = 0
        needsDisplay = true
    }

    private func scheduleRefine() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await self?.renderForCurrentZoom()
        }
    }

    private func set(_ ci: CIImage, photoWidth: Double, headroom: Double = 1) {
        image = ci
        imageHeadroom = headroom
        mask = nil
        imageToPhoto = photoWidth / ci.extent.width
        needsDisplay = true
    }

    /// Multiples of SDR white the photo is drawn with: the bitmap's headroom, capped by what the screen shows (1 on SDR).
    private var displayHeadroom: Double {
        min(imageHeadroom, Double(window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1))
    }

    private var pixelSize: CGSize { convertToBacking(bounds).size }

    // MARK: Drawing

    override func draw(_ rect: NSRect) {
        #if DEBUG
        let began = CACurrentMediaTime()
        defer { DragProfile.record(.draw, CACurrentMediaTime() - began) }
        #endif
        // An extended bitmap on a screen with headroom draws as EDR; otherwise it is tone-mapped to what the screen can show.
        let edr = displayHeadroom > 1
        let space = edr ? PhotoRenderer.workingColorSpace : PhotoRenderer.displayColorSpace
        let format: MTLPixelFormat = edr ? .rgba16Float : .bgr10a2Unorm
        if colorPixelFormat != format { colorPixelFormat = format }
        if colorspace != space { colorspace = space }
        if let metal = layer as? CAMetalLayer, metal.wantsExtendedDynamicRangeContent != edr { metal.wantsExtendedDynamicRangeContent = edr }
        guard let drawable = currentDrawable, let buffer = queue.makeCommandBuffer() else { return }
        let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        if viewport?.viewSize != size { viewport?.resize(to: size) }
        let background = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        var out = background
        if let viewport {
            func placed(_ ci: CIImage, _ toPhoto: Double) -> CIImage {
                let z = viewport.zoom * toPhoto
                let t = CGAffineTransform(translationX: -viewport.center.x / toPhoto, y: -viewport.center.y / toPhoto)
                    .concatenating(CGAffineTransform(scaleX: z, y: z))
                    .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
                return ci.transformed(by: t)
            }
            let after = shownImage.map { shown in
                placed(PhotoRenderer.toneMapped(shown, from: imageHeadroom, to: displayHeadroom), imageToPhoto)
            }
            let before = beforeImage.map { placed($0, beforeToPhoto) }
            var shown = after
            switch compare {
            case .off: break
            case .before: shown = before ?? after
            case let .split(axis, fraction):
                if let after, let before {
                    // Core Image's y axis points up: Before sits above a horizontal line.
                    let half = axis == .vertical
                        ? CGRect(x: 0, y: 0, width: size.width * fraction, height: size.height)
                        : CGRect(x: 0, y: size.height * (1 - fraction), width: size.width, height: size.height * fraction)
                    shown = before.cropped(to: half).composited(over: after)
                }
            }
            if let shown { out = shown.composited(over: background).cropped(to: CGRect(origin: .zero, size: size)) }
        }
        let dest = CIRenderDestination(mtlTexture: drawable.texture, commandBuffer: buffer)
        dest.colorSpace = space
        _ = try? ciContext.startTask(toRender: out, to: dest)
        buffer.present(drawable)
        buffer.commit()
    }

    // MARK: Clipping

    func setClipping(highlights: Bool, shadows: Bool, threshold: ClippingModel.Threshold?) {
        guard (highlights, shadows, threshold) != (showHighlights, showShadows, self.threshold) else { return }
        (showHighlights, showShadows, self.threshold) = (highlights, shadows, threshold)
        needsDisplay = true
    }

    /// The photo, or its threshold view, with the clipping overlays on top.
    private var shownImage: CIImage? {
        guard let image else { return nil }
        if imageHeadroom > 1, showHighlights || showShadows || threshold != nil, mask == nil || maskHeadroom != displayHeadroom {
            // An extended bitmap has no 8-bit values: clipping is read from what is shown (tone-mapped, then clamped).
            let shown = PhotoRenderer.toneMapped(image, from: imageHeadroom, to: displayHeadroom)
            maskHeadroom = displayHeadroom
            mask = ciContext.createCGImage(shown, from: image.extent, format: .RGBA8, colorSpace: PhotoRenderer.displayColorSpace)
                .map { CIImage(cgImage: $0, options: [.colorSpace: NSNull()]) }
        }
        guard let mask else { return image }
        if let threshold { return PhotoMetalView.thresholdView(mask, threshold) }
        var out = image
        if showShadows { out = PhotoMetalView.overlay(mask, shadows: true).composited(over: out) }
        if showHighlights { out = PhotoMetalView.overlay(mask, shadows: false).composited(over: out) }
        return out
    }

    private static func matrix(_ image: CIImage, r: [CGFloat], g: [CGFloat], b: [CGFloat], a: [CGFloat] = [0, 0, 0, 1], bias: [CGFloat]) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(values: r, count: 4), "inputGVector": CIVector(values: g, count: 4),
            "inputBVector": CIVector(values: b, count: 4), "inputAVector": CIVector(values: a, count: 4),
            "inputBiasVector": CIVector(values: bias, count: 4),
        ]).applyingFilter("CIColorClamp")
    }

    /// Per channel: 1 where the 8-bit value is a clipped one (`Histogram.highlightClip` / `shadowClip`), else 0, with a half-step ramp.
    private static func thresholdView(_ mask: CIImage, _ kind: ClippingModel.Threshold) -> CIImage {
        // highlights: 255·2c − 2(highlightClip − 0.5); shadows: 255·2c − 2(shadowClip + 0.5)
        let cut: CGFloat = kind == .highlights ? 2 * (CGFloat(Histogram.highlightClip) - 0.5) : 2 * (CGFloat(Histogram.shadowClip) + 0.5)
        return matrix(mask, r: [510, 0, 0, 0], g: [0, 510, 0, 0], b: [0, 0, 510, 0], bias: [-cut, -cut, -cut, 0])
    }

    /// `ClipColor` over the pixels where any channel is clipped, at 70%.
    private static func overlay(_ mask: CIImage, shadows: Bool) -> CIImage {
        let extreme = mask.applyingFilter(shadows ? "CIMinimumComponent" : "CIMaximumComponent")
        let gate = shadows
            ? matrix(extreme, r: [-510, 0, 0, 0], g: [0, 0, 0, 0], b: [0, 0, 0, 0], bias: [2 * (CGFloat(Histogram.shadowClip) + 0.5), 0, 0, 0])
            : matrix(extreme, r: [510, 0, 0, 0], g: [0, 0, 0, 0], b: [0, 0, 0, 0], bias: [-2 * (CGFloat(Histogram.highlightClip) - 0.5), 0, 0, 0])
        // Overlay colors in the linear working space (DESIGN.md hexes, linearized).
        let c: [CGFloat] = shadows ? [0.003, 0.231, 1] : [1, 0.044, 0.030]
        return matrix(gate, r: [0, 0, 0, 0], g: [0, 0, 0, 0], b: [0, 0, 0, 0], a: [0.7, 0, 0, 0], bias: c + [0])
    }

    // MARK: Input

    override func layout() {
        super.layout()
        guard viewport != nil else { return }
        viewport?.resize(to: pixelSize)
        needsDisplay = true
    }

    private func pixelPoint(_ event: NSEvent) -> CGPoint {
        convertToBacking(convert(event.locationInWindow, from: nil))
    }

    private func changed() {
        needsDisplay = true
        // Re-render at the matching scale once the gesture settles.
        guard let viewport, PhotoRenderer.scale(forZoom: viewport.zoom) != renderedScale else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await self?.renderForCurrentZoom()
        }
    }

    func setTargeting(_ targeted: TargetedAdjustment, onChange: @escaping (String, Double) -> Void) {
        let wasActive = self.targeted?.active ?? false
        self.targeted = targeted
        onTargetedChange = onChange
        if wasActive != targeted.active { window?.invalidateCursorRects(for: self) }
    }

    func setPicker(_ picker: WhiteBalancePicker, onPick: @escaping (CGPoint) -> Void) {
        let wasActive = self.picker?.active ?? false
        self.picker = picker
        onPickWhiteBalance = onPick
        guard wasActive != picker.active else { return }
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        if targeted?.active == true || picker?.active == true { addCursorRect(bounds, cursor: .crosshair) }
    }

    /// Display P3 color of the rendered photo under `p` (view pixels), 0…1.
    private func color(at p: CGPoint) -> (Double, Double, Double)? {
        guard let image, let viewport else { return nil }
        let size = pixelSize
        let z = viewport.zoom * imageToPhoto
        let x = (p.x - size.width / 2) / z + viewport.center.x / imageToPhoto
        let y = (p.y - size.height / 2) / z + viewport.center.y / imageToPhoto
        guard image.extent.contains(CGPoint(x: x, y: y)) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        ciContext.render(
            image, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: x.rounded(.down), y: y.rounded(.down), width: 1, height: 1),
            format: .RGBA8, colorSpace: PhotoRenderer.displayColorSpace)
        return (Double(px[0]) / 255, Double(px[1]) / 255, Double(px[2]) / 255)
    }

    override func mouseDown(with event: NSEvent) {
        if let picker, picker.active {
            picker.active = false
            if let viewport { onPickWhiteBalance(viewport.photoPoint(at: pixelPoint(event))) }
            return
        }
        if let targeted, targeted.active {
            targetDrag = nil
            if let c = color(at: pixelPoint(event)), let band = ColorMixerGroup.band(red: c.0, green: c.1, blue: c.2) {
                let key = targeted.channel.key(band)
                targetDrag = (key, settings.number(key) ?? 0)
            }
            return
        }
        if event.clickCount == 2 {
            viewport?.toggleFitAndActualSize(at: pixelPoint(event))
            changed()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if targeted?.active == true {
            // 200 points of travel cover the −100…100 range; up raises the value.
            if var drag = targetDrag {
                drag.value = min(max(drag.value - event.deltaY, -100), 100)
                targetDrag = drag
                onTargetedChange(drag.key, drag.value.rounded())
            }
            return
        }
        let s = window?.backingScaleFactor ?? 1
        viewport?.pan(by: CGSize(width: event.deltaX * s, height: -event.deltaY * s))
        changed()
    }

    override func mouseUp(with event: NSEvent) { targetDrag = nil }

    override func scrollWheel(with event: NSEvent) {
        let s = window?.backingScaleFactor ?? 1
        let k = event.hasPreciseScrollingDeltas ? s : s * 8
        viewport?.pan(by: CGSize(width: event.scrollingDeltaX * k, height: event.scrollingDeltaY * k))
        changed()
    }

    override func magnify(with event: NSEvent) {
        viewport?.zoom(by: 1 + event.magnification, at: pixelPoint(event))
        changed()
    }

    private func zoomAtCenter(by factor: Double) {
        viewport?.zoom(by: factor, at: CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2))
        changed()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch (event.charactersIgnoringModifiers, flags) {
        case ("z", []):
            let p = window.map { convertToBacking(convert($0.mouseLocationOutsideOfEventStream, from: nil)) }
                ?? CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2)
            viewport?.toggleFitAndActualSize(at: p)
            changed()
        case ("+", .command), ("=", .command): zoomAtCenter(by: 1.25)
        case ("-", .command): zoomAtCenter(by: 0.8)
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, let c = event.charactersIgnoringModifiers, ["+", "=", "-"].contains(c) else {
            return super.performKeyEquivalent(with: event)
        }
        keyDown(with: event)
        return true
    }
}
