import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EmptyRoomKit

/// Measures EmptyRoom against Lightroom exports of the kit built by `Tools/lightroom-kit.sh`.
/// Driven by `Tools/lightroom-compare.sh` through environment variables; skipped without them:
///   EMPTYROOM_LR_MODE     `compare` (kit vs. exports) or `fake` (writes EmptyRoom's own renders
///                         into the exports folder, to prove the compare reads ≈ 0)
///   EMPTYROOM_LR_KIT      the kit folder (raws, presets.json, sweeps.json)
///   EMPTYROOM_LR_EXPORTS  the exports folder to read or, in `fake` mode, to fill
///   EMPTYROOM_LR_CASES    `Tools/lightroom-cases.json`
///   EMPTYROOM_LR_OUT      folder for results.csv and contact-sheet.png (one per branch: the script picks it)
///
/// Every case but `default` is scored by its **effect**: what it changes from `default`, EmptyRoom
/// against Lightroom, so the no-edit mismatch does not count. Plain tools use the ΔE2000 between
/// EmptyRoom's case, shifted by Lightroom's `default`, and Lightroom's case. Vignette compares the
/// brightness-by-distance-from-centre change (L units); sharpening, noise reduction and texture the
/// percent change in a 1:1 centre crop's high-frequency energy (noise reduction: of the noise in its flat areas); grain the strength and size of that
/// change, never pixel by pixel. A case whose Lightroom change is under `minChange` (not the detail measures, which score the gap between the two percent changes) is unmeasurable.
struct LightroomCompareTests {
    static let env = ProcessInfo.processInfo.environment
    static let mode = env["EMPTYROOM_LR_MODE"]

    /// Both sides are shrunk to the render at this scale of the raw: the same size and color space.
    static let renderScale = 0.125
    static let space = CGColorSpace(name: CGColorSpace.displayP3)!

    struct CaseFile: Decodable {
        struct Entry: Decodable { var name: String; var tool: String; var settings: DevelopSettings }
        var cases: [Entry]
    }

    /// Keys that change no pixels (or that the render already handles through another key).
    static let ignoredKeys: Set<String> = [
        "Version", "ProcessVersion", "HasSettings", "CameraProfile", "ToneCurveName2012", "WhiteBalance",
        "PresetType", "CameraProfileDigest", "Look", "LookTable", "UprightVersion",
        "CropConstrainToWarp",
    ]
    /// Slider keys plus the keys a group reads outside its sliders: curves, black & white, the LUT, the crop frame.
    static let registeredKeys: Set<String> = {
        var keys = Set(CropFrame.keys)
        for group in AdjustmentGroups.all {
            keys.formUnion(group.parameters.map(\.key))
            keys.formUnion(group.curveKeys)
        }
        return keys
    }()

    /// What keeps a case from being measured: the keys the render does not read, and a white
    /// balance preset ("Auto", "Daylight", …) it does not compute. Empty when the case is built.
    static func unsupported(_ settings: DevelopSettings) -> [String] {
        var names = settings.values.keys.filter {
            !registeredKeys.contains($0) && !ignoredKeys.contains($0) && !$0.hasPrefix("Enable")
        }.sorted()
        if let wb = settings.string("WhiteBalance"), wb != "As Shot", wb != "Custom" { names.append("WhiteBalance=\(wb)") }
        return names
    }

    /// Lightroom changes smaller than this (ΔE, or L units for the tool-specific measures) can't be scored.
    static let minChange = 0.3
    static func isGrayscale(_ settings: DevelopSettings) -> Bool {
        if case .bool(true)? = settings.values[ColorMixerGroup.grayscale] { return true }
        return false
    }

    /// Photos named `owner-*` are held back: never fitted to, only reported.
    static func isHeldBack(_ photo: String) -> Bool { photo.hasPrefix("owner-") }

    struct Result: Equatable {
        var total: Double
        var p95: Double
        /// What the verdict uses: the effect, or the total for `default`.
        var score: Double
        var oursChange: Double
        var lrChange: Double
        var measure: String
        var tooSmall: Bool
    }

    enum Status: Equatable {
        case compared(Result)
        case notBuilt, noExport
        case error(String)
    }

    struct Row {
        var photo: String
        var name: String
        var tool: String
        var status: Status
        var unsupported: [String] = []
        var ours: CGImage?
        var export: URL?
    }

    static func verdict(_ status: Status) -> String {
        switch status {
        case .compared(let r): r.tooSmall ? "unmeasurable" : r.score <= 2 ? "pass" : r.score <= 3 ? "close" : "FAIL"
        case .notBuilt: "not built"
        case .noExport: "no export"
        case .error(let message): "error: \(message)"
        }
    }

    /// The `default` case of one photo: what every other case's change is taken from.
    struct Base {
        var ours: CGImage
        var export: URL
        var raw: URL
        var settings: DevelopSettings
    }

    @Test(.enabled(if: mode != nil))
    func compareWithLightroom() throws {
        let kit = URL(filePath: try #require(Self.env["EMPTYROOM_LR_KIT"]))
        let exports = URL(filePath: try #require(Self.env["EMPTYROOM_LR_EXPORTS"]))
        let out = URL(filePath: try #require(Self.env["EMPTYROOM_LR_OUT"]))
        let casesFile = URL(filePath: try #require(Self.env["EMPTYROOM_LR_CASES"]))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)

        var cases = try JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: casesFile)).cases
        for extra in ["presets.json", "sweeps.json"] {
            if let data = try? Data(contentsOf: kit.appending(path: extra)) {
                cases += try JSONDecoder().decode(CaseFile.self, from: data).cases
            }
        }
        let order = Dictionary(uniqueKeysWithValues: cases.enumerated().map { ($1.name, $0) })
        let byName = Dictionary(uniqueKeysWithValues: cases.map { ($0.name, $0) })

        let raws = try FileManager.default.contentsOfDirectory(at: kit, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.uppercased() == "ARW" && !$0.lastPathComponent.contains("rx100") && !$0.lastPathComponent.contains("RX100") }
            .compactMap { url -> (URL, String, Self.CaseFile.Entry)? in
                let stem = url.deletingPathExtension().lastPathComponent
                guard let split = stem.range(of: "__", options: .backwards),
                      let entry = byName[String(stem[split.upperBound...])] else { return nil }
                return (url, String(stem[..<split.lowerBound]), entry)
            }
            .sorted { ($0.2.name == $1.2.name ? $0.1 < $1.1 : order[$0.2.name]! < order[$1.2.name]!) }
        try #require(!raws.isEmpty, "no <fixture>__<case>.ARW files in \(kit.path): run Tools/lightroom-kit.sh")

        let exportFiles = (try? FileManager.default.contentsOfDirectory(at: exports, includingPropertiesForKeys: nil)) ?? []
        func export(for raw: URL) -> URL? {
            let stem = raw.deletingPathExtension().lastPathComponent.lowercased()
            return exportFiles.first {
                $0.deletingPathExtension().lastPathComponent.lowercased() == stem
                    && ["tif", "tiff", "jpg", "jpeg", "png"].contains($0.pathExtension.lowercased())
            }
        }

        var rows: [Row] = []
        var bases: [String: Base] = [:]
        for (raw, photo, entry) in raws {
            var row = Row(photo: photo, name: entry.name, tool: entry.tool, status: .notBuilt)
            defer { rows.append(row) }
            row.unsupported = Self.unsupported(entry.settings)
            guard row.unsupported.isEmpty else { continue }
            guard let ours = PhotoRenderer.shared.render(at: raw, settings: entry.settings, scale: Self.renderScale) else {
                row.status = .error("render failed")
                continue
            }
            if Self.mode == "fake" {
                try Self.writeTIFF(ours, to: exports.appending(path: raw.deletingPathExtension().lastPathComponent + ".tif"))
            }
            row.ours = ours
            row.export = Self.mode == "fake"
                ? exports.appending(path: raw.deletingPathExtension().lastPathComponent + ".tif") : export(for: raw)
            guard let theirs = row.export else { row.status = .noExport; continue }
            if entry.name == "default" { bases[photo] = Base(ours: ours, export: theirs, raw: raw, settings: entry.settings) }
            row.status = Self.measure(
                ours, against: theirs, base: entry.name == "default" ? nil : bases[photo], raw: raw, settings: entry.settings,
                tool: entry.tool)
        }

        try Self.report(rows, out: out)

        let measured = rows.compactMap { row -> Double? in
            if case .compared(let r) = row.status { return r.score }
            return nil
        }
        if Self.mode == "fake" {
            #expect(!rows.contains { if case .error = $0.status { true } else { false } }, "see the table")
            #expect(!measured.isEmpty)
            #expect((measured.max() ?? 99) < 0.1, "EmptyRoom against its own renders must read ≈ 0")
        }
    }

    // MARK: Measuring

    /// RGBA 16-bit Display P3 pixels of `image` resized to `width × height`.
    static func pixels(_ image: CGImage, width: Int, height: Int) -> [UInt16] {
        var data = [UInt16](repeating: 0, count: width * height * 4)
        data.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress, width: width, height: height, bitsPerComponent: 16, bytesPerRow: width * 8,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }

    static func loadImage(_ url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    static func writeTIFF(_ image: CGImage, to url: URL) throws {
        let (w, h) = (image.width, image.height)
        var data = pixels(image, width: w, height: h)
        let wide: CGImage? = data.withUnsafeMutableBytes { buf in
            CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 8, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)?
                .makeImage()
        }
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try #require(wide), nil)
        try #require(CGImageDestinationFinalize(dest))
    }

    static func labs(_ p: [UInt16]) -> [SIMD3<Double>] {
        (0..<(p.count / 4)).map { n in
            let i = n * 4
            let l = lab(p[i], p[i + 1], p[i + 2])
            return SIMD3(l.0, l.1, l.2)
        }
    }

    static func de(_ p: SIMD3<Double>, _ q: SIMD3<Double>) -> Double {
        deltaE2000((p.x, p.y, p.z), (q.x, q.y, q.z))
    }

    static func meanAndP95(_ values: [Double]) -> (Double, Double) {
        let sorted = values.sorted()
        return (values.reduce(0, +) / Double(values.count), sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))])
    }

    static func measure(
        _ ours: CGImage, against url: URL, base: Base?, raw: URL, settings: DevelopSettings, tool: String
    ) -> Status {
        guard let theirs = loadImage(url) else { return .error("cannot read \(url.lastPathComponent)") }
        let (w, h) = (ours.width, ours.height)
        let aspect = (Double(theirs.width) / Double(theirs.height)) / (Double(w) / Double(h))
        guard abs(aspect - 1) < 0.02 else {
            return .error("size \(theirs.width)x\(theirs.height) vs \(w)x\(h)")
        }
        let oc = labs(pixels(ours, width: w, height: h)), lc = labs(pixels(theirs, width: w, height: h))
        let (total, p95) = meanAndP95((0..<(w * h)).map { de(oc[$0], lc[$0]) })
        var result = Result(
            total: total, p95: p95, score: total, oursChange: 0, lrChange: 0, measure: "ΔE", tooSmall: false)
        guard let base, let lrBase = loadImage(base.export) else { return .compared(result) }
        let od = labs(pixels(base.ours, width: w, height: h)), ld = labs(pixels(lrBase, width: w, height: h))
        // A preset mixes tools, so it is scored by its whole effect, never by one tool's measure.
        let keys = tool == "Presets" ? [] : Array(settings.values.keys)
        let fake = mode == "fake"

        if tool == "Crop" {
            // The crop moves no colors: put Lightroom's own default through EmptyRoom's crop and
            // compare it with Lightroom's crop, so only the window (size, place, angle) is scored.
            guard let cropped = cropped(lrBase, like: base.ours, settings: settings, width: w, height: h) else {
                return .error("crop of Lightroom's default failed")
            }
            let cc = labs(pixels(cropped, width: w, height: h))
            result.score = meanAndP95((0..<(w * h)).map { de(cc[$0], lc[$0]) }).0
            result.oursChange = meanAndP95((0..<(w * h)).map { de(oc[$0], od[$0]) }).0
            result.lrChange = meanAndP95((0..<(w * h)).map { de(lc[$0], ld[$0]) }).0
            result.measure = "crop window ΔE"
        } else if keys.contains(where: { $0.hasPrefix("PostCropVignette") }) {
            func profile(_ l: [SIMD3<Double>]) -> [Double] {
                var sum = [Double](repeating: 0, count: 10), count = [Double](repeating: 0, count: 10)
                let (cx, cy) = (Double(w) / 2, Double(h) / 2), far = hypot(cx, cy)
                for y in 0..<h { for x in 0..<w {
                    let bin = min(9, Int(hypot(Double(x) - cx, Double(y) - cy) / far * 10))
                    sum[bin] += l[y * w + x].x; count[bin] += 1
                } }
                return (0..<10).map { sum[$0] / max(1, count[$0]) }
            }
            let (po, pod, pl, pld) = (profile(oc), profile(od), profile(lc), profile(ld))
            let co = (0..<10).map { po[$0] - pod[$0] }, cl = (0..<10).map { pl[$0] - pld[$0] }
            result.score = (0..<10).map { abs(co[$0] - cl[$0]) }.reduce(0, +) / 10
            result.oursChange = co.map(abs).max()!
            result.lrChange = cl.map(abs).max()!
            result.measure = "vignette L"
        } else if let kind = detailKind(keys) {
            guard let oursFull = PhotoRenderer.shared.render(at: raw, settings: settings, scale: 1),
                  let oursBase = PhotoRenderer.shared.render(at: base.raw, settings: base.settings, scale: 1)
            else { return .error("full-size render failed") }
            guard let lrFull = fake ? oursFull : loadImage(url), let lrBaseFull = fake ? oursBase : loadImage(base.export),
                  let so = detailStats(oursFull, base: oursBase), let sb = detailStats(oursBase, base: oursBase),
                  let sl = detailStats(lrFull, base: lrBaseFull), let slb = detailStats(lrBaseFull, base: lrBaseFull),
                  (oursFull.width, oursFull.height) == (lrFull.width, lrFull.height)
            else { return .error("size mismatch at 1:1") }
            // Percent change of the measured energy from `default`: the same slider is a few percent
            // of a busy photo's energy and most of a flat one's, so absolute units hide small tools.
            func change(_ now: DetailStats, _ was: DetailStats) -> Double {
                kind.picks.map { 100 * (($0(now) - $0(was)) / max($0(was), 1e-6)) }.reduce(0, +) / Double(kind.picks.count)
            }
            let (dOurs, dLr) = (change(so, sb), change(sl, slb))
            result.score = abs(dOurs - dLr) * detailScale
            result.oursChange = abs(dOurs)
            result.lrChange = abs(dLr)
            result.measure = kind.name + " %"
            if kind.name == "grain" {
                // Size: how much of the high-frequency energy sits at the coarser scale.
                let (sizeOurs, sizeLr) = (so.ratio - sb.ratio, sl.ratio - slb.ratio)
                result.score += 10 * abs(sizeOurs - sizeLr)
                result.measure = String(format: "grain %% size %.2f/%.2f", sizeOurs, sizeLr)
            }
            // A percent change is scored as the gap between the two sides, so a tool Lightroom leaves
            // unchanged still scores (EmptyRoom changing it is the gap): never unmeasurable.
            return .compared(result)
        } else {
            // A gray render has no chroma to carry the default's color error, so only lightness is
            // moved by the effect; a and b are compared as rendered (both should be zero).
            let gray = Self.isGrayscale(settings)
            let adjusted = (0..<(w * h)).map { i -> SIMD3<Double> in
                var a = oc[i] - od[i] + ld[i]
                if gray { a.y = oc[i].y; a.z = oc[i].z }
                return a
            }
            result.score = meanAndP95((0..<(w * h)).map { de(adjusted[$0], lc[$0]) }).0
            result.oursChange = meanAndP95((0..<(w * h)).map { de(oc[$0], od[$0]) }).0
            result.lrChange = meanAndP95((0..<(w * h)).map { de(lc[$0], ld[$0]) }).0
            result.measure = "effect ΔE"
        }
        result.tooSmall = result.lrChange < minChange
        return .compared(result)
    }

<<<<<<< HEAD
    /// Detail measures are percent changes of an energy; one percentage point of gap scores this much ΔE-like.
    static let detailScale = 0.1

    struct DetailKind { var name: String; var picks: [(DetailStats) -> Double] }
||||||| eef1d20
    struct DetailKind { var name: String; var coarse: Bool }
=======
    static let ciContext = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space])

    /// Lightroom's `default` export shrunk to `base`'s size like the renders, then cropped by `settings`: `width × height` out.
    static func cropped(_ lrDefault: CGImage, like base: CGImage, settings: DevelopSettings, width: Int, height: Int) -> CGImage? {
        var image = CIImage(cgImage: lrDefault)
        image = image.transformed(by: CGAffineTransform(
            scaleX: Double(base.width) / Double(lrDefault.width), y: Double(base.height) / Double(lrDefault.height)))
        let out = CropGroup().apply(to: image, settings: settings, context: RenderContext(scale: renderScale))
        guard out.extent.width.rounded() == Double(width), out.extent.height.rounded() == Double(height) else { return nil }
        return ciContext.createCGImage(out, from: out.extent, format: .RGBA16, colorSpace: space)
    }

    struct DetailKind { var name: String; var coarse: Bool }
>>>>>>> 557fa50c26931f2b535ed34ff322d0f0df1a0a4d
    static func detailKind(_ keys: [String]) -> DetailKind? {
        if keys.contains("GrainAmount") { return DetailKind(name: "grain", picks: [\.hf1]) }
        if keys.contains("Texture") { return DetailKind(name: "texture", picks: [\.hf3]) }
        if keys.contains(where: { $0.hasPrefix("Sharp") }) { return DetailKind(name: "sharpening", picks: [\.hf1]) }
        var noise: [(DetailStats) -> Double] = []
        if keys.contains("LuminanceSmoothing") { noise.append(\.flatL) }
        if keys.contains("ColorNoiseReduction") { noise.append(\.flatC) }
        return noise.isEmpty ? nil : DetailKind(name: "noise reduction", picks: noise)
    }

    /// What the 1:1 centre crop says about detail, in L units (a, b for chroma):
    /// `hf1`, `hf3` the std of luminance minus its box blur at radius 1 and 3 (all structure and noise);
    /// `ratio` = hf3 / hf1 (coarser means larger); `flatL`, `flatC` the same radius-1 residual of
    /// luminance and of chroma, over the flat pixels only, where it is noise and nothing else.
    struct DetailStats {
        var hf1: Double, hf3: Double, flatL: Double, flatC: Double
        var ratio: Double { hf3 / max(hf1, 1e-6) }
    }

    /// Box blur of radius `r` over a `w × h` plane, edges clamped.
    static func boxBlur(_ src: [Double], w: Int, h: Int, r: Int) -> [Double] {
        func pass(_ src: [Double], stride: Int, length: Int, lines: Int, step: Int) -> [Double] {
            var out = src
            for line in 0..<lines {
                let start = line * stride
                for i in 0..<length {
                    var s = 0.0
                    for k in -r...r { s += src[start + min(length - 1, max(0, i + k)) * step] }
                    out[start + i * step] = s / Double(2 * r + 1)
                }
            }
            return out
        }
        return pass(pass(src, stride: w, length: w, lines: h, step: 1), stride: 1, length: h, lines: w, step: w)
    }

    /// The flat pixels of a plane: where its radius-2 blur differs by under `flatLimit` L units
    /// from the blur 4 px to either side, across and down. Edges and texture leave out; noise stays.
    static let flatLimit = 1.5
    static func flatMask(_ l: [Double], w: Int, h: Int) -> [Bool] {
        let s = boxBlur(l, w: w, h: h, r: 2)
        var mask = [Bool](repeating: false, count: w * h)
        for y in 4..<(h - 4) { for x in 4..<(w - 4) {
            let i = y * w + x
            mask[i] = abs(s[i + 4] - s[i - 4]) + abs(s[i + 4 * w] - s[i - 4 * w]) < flatLimit
        } }
        return mask
    }

    /// The 1:1 centre crop's Lab pixels.
    static func detailPlanes(_ image: CGImage) -> (w: Int, h: Int, lab: [SIMD3<Double>])? {
        let (cw, ch) = (min(768, image.width), min(768, image.height))
        guard let crop = image.cropping(to: CGRect(
            x: (image.width - cw) / 2, y: (image.height - ch) / 2, width: cw, height: ch)) else { return nil }
        return (cw, ch, labs(pixels(crop, width: cw, height: ch)))
    }

    /// `base` is the same side's `default` render: its flat pixels are the ones measured in both images,
    /// so the noise level is read where the picture has no structure, whatever the case does to it.
    static func detailStats(_ image: CGImage, base: CGImage) -> DetailStats? {
        guard let (w, h, lab) = detailPlanes(image), let (bw, bh, baseLab) = detailPlanes(base),
              (w, h) == (bw, bh) else { return nil }
        let mask = flatMask(baseLab.map(\.x), w: w, h: h)
        func rms(_ plane: [Double], r: Int, only: [Bool]? = nil) -> Double {
            let smooth = boxBlur(plane, w: w, h: h, r: r)
            var sum = 0.0, n = 0.0
            for i in 0..<plane.count where only?[i] ?? true {
                sum += (plane[i] - smooth[i]) * (plane[i] - smooth[i]); n += 1
            }
            return sqrt(sum / max(n, 1))
        }
        let l = lab.map(\.x)
        let chroma = (lab.map(\.y), lab.map(\.z))
        return DetailStats(
            hf1: rms(l, r: 1), hf3: rms(l, r: 3), flatL: rms(l, r: 1, only: mask),
            flatC: (rms(chroma.0, r: 1, only: mask) + rms(chroma.1, r: 1, only: mask)) / 2)
    }

    /// Display P3 (16-bit encoded) to CIE Lab, D65.
    static func lab(_ r: UInt16, _ g: UInt16, _ b: UInt16) -> (Double, Double, Double) {
        let (lr, lg, lb) = (linear[Int(r >> 4)], linear[Int(g >> 4)], linear[Int(b >> 4)])
        let x = (0.4865709 * lr + 0.2656677 * lg + 0.1982173 * lb) / 0.95047
        let y = 0.2289746 * lr + 0.6917385 * lg + 0.0792869 * lb
        let z = (0.0 * lr + 0.0451134 * lg + 1.0439444 * lb) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let (fx, fy, fz) = (f(x), f(y), f(z))
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// sRGB/P3 transfer curve over 12-bit codes.
    static let linear: [Double] = (0...4095).map { i in
        let v = Double(i) / 4095
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    /// CIEDE2000 (Sharma, Wu, Dalal 2005).
    static func deltaE2000(_ p: (Double, Double, Double), _ q: (Double, Double, Double)) -> Double {
        let (l1, a1, b1) = p, (l2, a2, b2) = q
        let c1 = hypot(a1, b1), c2 = hypot(a2, b2)
        let cm7 = pow((c1 + c2) / 2, 7)
        let g = 0.5 * (1 - sqrt(cm7 / (cm7 + 6_103_515_625)))  // 25^7
        let ap1 = (1 + g) * a1, ap2 = (1 + g) * a2
        let cp1 = hypot(ap1, b1), cp2 = hypot(ap2, b2)
        func hue(_ b: Double, _ a: Double) -> Double {
            if a == 0 && b == 0 { return 0 }
            let h = atan2(b, a) * 180 / .pi
            return h < 0 ? h + 360 : h
        }
        let hp1 = hue(b1, ap1), hp2 = hue(b2, ap2)
        let dl = l2 - l1, dc = cp2 - cp1
        var dh = 0.0
        if cp1 * cp2 != 0 {
            dh = hp2 - hp1
            if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        }
        let dH = 2 * sqrt(cp1 * cp2) * sin(dh * .pi / 360)
        let lm = (l1 + l2) / 2, cm = (cp1 + cp2) / 2
        var hm = hp1 + hp2
        if cp1 * cp2 != 0 {
            hm = abs(hp1 - hp2) <= 180 ? (hp1 + hp2) / 2 : (hp1 + hp2 < 360 ? (hp1 + hp2 + 360) / 2 : (hp1 + hp2 - 360) / 2)
        }
        let t = 1 - 0.17 * cos((hm - 30) * .pi / 180) + 0.24 * cos(2 * hm * .pi / 180)
            + 0.32 * cos((3 * hm + 6) * .pi / 180) - 0.20 * cos((4 * hm - 63) * .pi / 180)
        let dTheta = 30 * exp(-pow((hm - 275) / 25, 2))
        let rc = 2 * sqrt(pow(cm, 7) / (pow(cm, 7) + 6_103_515_625))
        let sl = 1 + 0.015 * pow(lm - 50, 2) / sqrt(20 + pow(lm - 50, 2))
        let sc = 1 + 0.045 * cm, sh = 1 + 0.015 * cm * t
        let rt = -sin(2 * dTheta * .pi / 180) * rc
        let (x, y, z) = (dl / sl, dc / sc, dH / sh)
        return sqrt(x * x + y * y + z * z + rt * y * z)
    }

    // MARK: Report

    static func photoLabel(_ stem: String) -> String {
        if stem.hasPrefix("ILCE-7M2") { return "a7 II" }
        return stem.replacingOccurrences(of: "owner-", with: "")
    }

    static func report(_ rows: [Row], out: URL) throws {
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
        let nameWidth = max(4, rows.map { $0.name.count }.max() ?? 4)
        print("lrcompare \(pad("case", nameWidth))  \(pad("tool", 14)) \(pad("photo", 16)) \(pad("total", 6)) \(pad("effect", 6)) \(pad("ours", 6)) \(pad("LR", 6)) \(pad("measure", 22)) verdict")
        var csv = "case,tool,photo,group,total,p95,effect,ours_change,lr_change,measure,verdict\n"
        for row in rows {
            var cells = ["", "", "", "", "", ""]
            var measure = ""
            if case .compared(let r) = row.status {
                cells = [r.total, r.p95, r.score, r.oursChange, r.lrChange].map { String(format: "%.2f", $0) } + [""]
                measure = r.measure
            }
            let verdict = verdict(row.status)
            print("lrcompare \(pad(row.name, nameWidth))  \(pad(row.tool, 14)) \(pad(photoLabel(row.photo), 16)) \(pad(cells[0], 6)) \(pad(cells[2], 6)) \(pad(cells[3], 6)) \(pad(cells[4], 6)) \(pad(measure, 22)) \(verdict)")
            csv += "\(row.name),\(row.tool),\(row.photo),\(isHeldBack(row.photo) ? "held-back" : "fitting"),\(cells[0]),\(cells[1]),\(cells[2]),\(cells[3]),\(cells[4]),\(measure.replacingOccurrences(of: ",", with: ";")),\(verdict)\n"
        }
        try csv.write(to: out.appending(path: "results.csv"), atomically: true, encoding: .utf8)
        for (group, held) in [("fitting photos", false), ("held-back photos", true)] {
            var counts: [String: Int] = [:]
            for row in rows where isHeldBack(row.photo) == held {
                counts[verdict(row.status).split(separator: ":")[0].description, default: 0] += 1
            }
            print("lrcompare summary \(group): " + ["pass", "close", "FAIL", "unmeasurable", "not built", "no export", "error"]
                .map { "\(counts[$0] ?? 0) \($0)" }.joined(separator: ", "))
        }
        var ignored: [String: [String]] = [:]
        for row in rows where !row.unsupported.isEmpty {
            ignored[row.name, default: []] = row.unsupported
        }
        for name in ignored.keys.sorted() {
            print("lrcompare not built: \(name) ignores \(ignored[name]!.joined(separator: ", "))")
        }

        let worst = rows.compactMap { row -> (Row, Double, Double)? in
            if case .compared(let r) = row.status, !r.tooSmall { return (row, r.total, r.score) }
            return nil
        }.sorted { $0.2 > $1.2 }.prefix(8)
        if !worst.isEmpty {
            try contactSheet(Array(worst), to: out.appending(path: "contact-sheet.png"))
            print("lrcompare contact sheet: \(out.appending(path: "contact-sheet.png").path)")
        }
    }

    /// Two columns of tiles, each EmptyRoom (left) next to Lightroom (right) with the case and ΔE above.
    static func contactSheet(_ worst: [(Row, Double, Double)], to url: URL) throws {
        let imageW = 420, imageH = 280, caption = 28, gap = 12
        let tileW = imageW * 2 + gap, tileH = imageH + caption
        let columns = 2, rows = (worst.count + 1) / 2
        let width = columns * tileW + (columns + 1) * gap, height = rows * tileH + (rows + 1) * gap
        let ctx = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 0.12, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        for (i, (row, total, score)) in worst.enumerated() {
            let x = gap + (i % columns) * (tileW + gap)
            let top = gap + (i / columns) * (tileH + gap)  // from the top edge
            let y = height - top - tileH
            let label = "\(row.name)  \(photoLabel(row.photo))  total \(String(format: "%.2f", total))  effect \(String(format: "%.2f", score))  EmptyRoom | Lightroom"
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: label, attributes: [
                    kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Menlo" as CFString, 13, nil),
                    kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0.92, alpha: 1),
                ]))
            ctx.textPosition = CGPoint(x: x, y: y + imageH + 9)
            CTLineDraw(line, ctx)
            func draw(_ image: CGImage?, at dx: Int) {
                guard let image else { return }
                let scale = min(Double(imageW) / Double(image.width), Double(imageH) / Double(image.height))
                let (w, h) = (Double(image.width) * scale, Double(image.height) * scale)
                ctx.draw(image, in: CGRect(x: Double(x + dx), y: Double(y) + (Double(imageH) - h) / 2, width: w, height: h))
            }
            draw(row.ours, at: 0)
            draw(row.export.flatMap(loadImage), at: imageW + gap)
        }
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try #require(ctx.makeImage()), nil)
        try #require(CGImageDestinationFinalize(dest))
    }
}
