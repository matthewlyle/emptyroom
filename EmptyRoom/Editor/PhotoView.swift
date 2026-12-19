import AppKit
import CoreImage
import EmptyRoomKit
import MetalKit
import OSLog
import SwiftUI

struct PhotoView: NSViewRepresentable {
    let url: URL?
    let settings: DevelopSettings

    func makeNSView(context: Context) -> PhotoMetalView { PhotoMetalView() }

    func updateNSView(_ view: PhotoMetalView, context: Context) {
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
    /// What is on screen: a bitmap and the factor from its pixels to full-resolution photo pixels.
    private var image: CIImage?
    private var imageToPhoto = 1.0
    private var renderedScale = 0.0
    private var task: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    /// Settings change while a render is running: the running loop picks up the latest, never a queue.
    private var rendering = false
    private var rerender = false
    private let signposter = OSSignposter(subsystem: "gg.mld.emptyroom", category: "editor")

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
        image = nil; viewport = nil; renderedScale = 0
        let renderer = renderer
        task = Task { [weak self] in
            // Embedded preview first, so there is never a blank frame.
            async let size = Task.detached { renderer.fullSize(at: url) }.value
            async let preview = Task.detached { renderer.embeddedPreview(at: url) }.value
            guard let full = await size, !Task.isCancelled else { return }
            self?.viewport = PhotoViewport(imageSize: full, viewSize: self?.pixelSize ?? .zero)
            if let preview = await preview, !Task.isCancelled {
                self?.set(CIImage(cgImage: preview), photoWidth: full.width)
            }
            await self?.renderForCurrentZoom()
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
            let result = await Task.detached {
                renderer.render(at: url, settings: settings, scale: scale, draft: draft)
            }.value
            signposter.endInterval("render", interval)
            // Newer settings arrived while rendering: skip showing this one.
            guard !rerender, !Task.isCancelled, let result, self.url == url else { continue }
            renderedScale = result.isDraft ? 0 : scale
            set(CIImage(cgImage: result.image), photoWidth: viewport.imageSize.width)
            if result.isDraft { scheduleRefine() }
        } while rerender
    }

    private func scheduleRefine() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await self?.renderForCurrentZoom()
        }
    }

    private func set(_ ci: CIImage, photoWidth: Double) {
        image = ci
        imageToPhoto = photoWidth / ci.extent.width
        needsDisplay = true
    }

    private var pixelSize: CGSize { convertToBacking(bounds).size }

    // MARK: Drawing

    override func draw(_ rect: NSRect) {
        guard let drawable = currentDrawable, let buffer = queue.makeCommandBuffer() else { return }
        let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        if viewport?.viewSize != size { viewport?.resize(to: size) }
        var out = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        if let image, let viewport {
            let z = viewport.zoom * imageToPhoto
            let t = CGAffineTransform(translationX: -viewport.center.x / imageToPhoto, y: -viewport.center.y / imageToPhoto)
                .concatenating(CGAffineTransform(scaleX: z, y: z))
                .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
            out = image.transformed(by: t).composited(over: out).cropped(to: CGRect(origin: .zero, size: size))
        }
        let dest = CIRenderDestination(mtlTexture: drawable.texture, commandBuffer: buffer)
        dest.colorSpace = PhotoRenderer.displayColorSpace
        _ = try? ciContext.startTask(toRender: out, to: dest)
        buffer.present(drawable)
        buffer.commit()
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

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            viewport?.toggleFitAndActualSize(at: pixelPoint(event))
            changed()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let s = window?.backingScaleFactor ?? 1
        viewport?.pan(by: CGSize(width: event.deltaX * s, height: -event.deltaY * s))
        changed()
    }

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
