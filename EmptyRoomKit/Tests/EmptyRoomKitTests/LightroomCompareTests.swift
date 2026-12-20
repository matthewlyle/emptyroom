import CoreGraphics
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
///   EMPTYROOM_LR_OUT      folder for results.csv and contact-sheet.png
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
        "HasCrop", "CropConstrainToWarp",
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

    enum Status: Equatable {
        case compared(mean: Double, p95: Double)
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
        case .compared(let mean, _): mean <= 2 ? "pass" : mean <= 3 ? "close" : "FAIL"
        case .notBuilt: "not built"
        case .noExport: "no export"
        case .error(let message): "error: \(message)"
        }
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
            .filter { $0.pathExtension.uppercased() == "ARW" }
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
            row.status = Self.measure(ours, against: theirs)
        }

        try Self.report(rows, out: out)

        let measured = rows.compactMap { row -> Double? in
            if case .compared(let mean, _) = row.status { return mean }
            return nil
        }
        #expect(!rows.contains { if case .error = $0.status { true } else { false } }, "see the table")
        if Self.mode == "fake" {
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

    static func measure(_ ours: CGImage, against url: URL) -> Status {
        guard let theirs = loadImage(url) else { return .error("cannot read \(url.lastPathComponent)") }
        let (w, h) = (ours.width, ours.height)
        let aspect = (Double(theirs.width) / Double(theirs.height)) / (Double(w) / Double(h))
        guard abs(aspect - 1) < 0.02 else {
            return .error("size \(theirs.width)x\(theirs.height) vs \(w)x\(h)")
        }
        let a = pixels(ours, width: w, height: h), b = pixels(theirs, width: w, height: h)
        // Histogram of ΔE in 0.01 steps up to 100 for the 95th percentile.
        var histogram = [Int](repeating: 0, count: 10_001)
        var sum = 0.0
        for p in 0..<(w * h) {
            let i = p * 4
            let d = deltaE2000(lab(a[i], a[i + 1], a[i + 2]), lab(b[i], b[i + 1], b[i + 2]))
            sum += d
            histogram[min(10_000, Int(d * 100))] += 1
        }
        let target = Int(Double(w * h) * 0.95)
        var seen = 0, bin = 0
        while bin < 10_000, seen + histogram[bin] < target { seen += histogram[bin]; bin += 1 }
        return .compared(mean: sum / Double(w * h), p95: Double(bin) / 100)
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
        if stem.hasPrefix("DSC-RX100M3") { return "RX100 III" }
        return stem.replacingOccurrences(of: "owner-", with: "")
    }

    static func report(_ rows: [Row], out: URL) throws {
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
        let nameWidth = max(4, rows.map { $0.name.count }.max() ?? 4)
        print("lrcompare \(pad("case", nameWidth))  \(pad("tool", 14)) \(pad("photo", 16)) \(pad("mean", 6)) \(pad("p95", 6)) verdict")
        var csv = "case,tool,photo,mean,p95,verdict\n"
        for row in rows {
            var mean = "", p95 = ""
            if case .compared(let m, let p) = row.status { mean = String(format: "%.2f", m); p95 = String(format: "%.2f", p) }
            let verdict = verdict(row.status)
            print("lrcompare \(pad(row.name, nameWidth))  \(pad(row.tool, 14)) \(pad(photoLabel(row.photo), 16)) \(pad(mean, 6)) \(pad(p95, 6)) \(verdict)")
            csv += "\(row.name),\(row.tool),\(row.photo),\(mean),\(p95),\(verdict)\n"
        }
        try csv.write(to: out.appending(path: "results.csv"), atomically: true, encoding: .utf8)
        var counts: [String: Int] = [:]
        for row in rows { counts[verdict(row.status).split(separator: ":")[0].description, default: 0] += 1 }
        print("lrcompare summary: " + ["pass", "close", "FAIL", "not built", "no export", "error"]
            .map { "\(counts[$0] ?? 0) \($0)" }.joined(separator: ", "))
        var ignored: [String: [String]] = [:]
        for row in rows where !row.unsupported.isEmpty {
            ignored[row.name, default: []] = row.unsupported
        }
        for name in ignored.keys.sorted() {
            print("lrcompare not built: \(name) ignores \(ignored[name]!.joined(separator: ", "))")
        }

        let worst = rows.compactMap { row -> (Row, Double, Double)? in
            if case .compared(let m, let p) = row.status { return (row, m, p) }
            return nil
        }.sorted { $0.1 > $1.1 }.prefix(8)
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
        for (i, (row, mean, p95)) in worst.enumerated() {
            let x = gap + (i % columns) * (tileW + gap)
            let top = gap + (i / columns) * (tileH + gap)  // from the top edge
            let y = height - top - tileH
            let label = "\(row.name)  \(photoLabel(row.photo))  mean \(String(format: "%.2f", mean))  p95 \(String(format: "%.2f", p95))  EmptyRoom | Lightroom"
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
