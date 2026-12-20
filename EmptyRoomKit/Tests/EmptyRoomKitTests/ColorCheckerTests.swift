import Foundation
import Testing
@testable import EmptyRoomKit

/// The math is always checked. The measurement itself runs under `Tools/colorchecker.sh`
/// (`EMPTYROOM_COLORCHECKER=1`), because it needs raws that are cached, never committed.
struct ColorCheckerTests {
    @Test func d65WhiteIsNeutralAtD50() {
        let lab = ColorChecker.lab(linearP3: [1, 1, 1])
        #expect(abs(lab.0 - 100) < 0.05 && abs(lab.1) < 0.05 && abs(lab.2) < 0.05)
    }

    @Test func mediumGrayIsL50() {
        // 18.4% linear is L* ≈ 50.
        let lab = ColorChecker.lab(linearP3: [0.184187, 0.184187, 0.184187])
        #expect(abs(lab.0 - 50) < 0.1)
    }

    @Test func differenceOfIdenticalColorsIsZero() {
        let d = ColorChecker.difference(measured: (50, 20, -30), reference: (50, 20, -30))
        #expect(d.deltaE == 0 && d.dL == 0 && d.dC == 0 && d.dh == 0)
    }

    @Test func differenceSignsAndHueWrap() {
        // Lighter, more chromatic, and hue rotated across the ±180° seam.
        let d = ColorChecker.difference(measured: (55, -30, -1), reference: (50, -20, 1))
        #expect(d.dL == 5 && d.dC > 0)
        #expect(d.dh > 0 && d.dh < 10)
    }

    static let layouts: [String: ColorChecker.Layout] = {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Tools/colorchecker-charts.json")
        return (try? JSONDecoder().decode([String: ColorChecker.Layout].self, from: Data(contentsOf: url))) ?? [:]
    }()

    /// Renders each cached studio-scene raw unedited with white balance picked on the chart's neutral
    /// patch and prints one `colorchecker:` line per patch, then the mean.
    @Test func measuresChart() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["EMPTYROOM_COLORCHECKER"] == "1" else { return }
        let dir = URL(filePath: env["EMPTYROOM_COLORCHECKER_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures/colorchecker")
        #expect(!Self.layouts.isEmpty, "Tools/colorchecker-charts.json is missing or unreadable")
        for (camera, layout) in Self.layouts.sorted(by: { $0.key < $1.key }) {
            let url = dir.appending(path: layout.file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                print("colorchecker: \(camera): missing \(url.path); see Tools/colorchecker-README.md")
                Issue.record("missing \(url.path)")
                continue
            }
            try measure(camera: camera, layout: layout, url: url)
        }
    }

    private func measure(camera: String, layout: ColorChecker.Layout, url: URL) throws {
        let renderer = PhotoRenderer.shared
        func settings(_ t: Double, _ n: Double) -> DevelopSettings {
            DevelopSettings([
                WhiteBalanceGroup.mode: .string(WhiteBalanceGroup.custom),
                WhiteBalanceGroup.temperature: .number(t), WhiteBalanceGroup.tint: .number(n),
            ])
        }
        func neutralAB(_ t: Double, _ n: Double, scale: Double) throws -> (Double, Double) {
            let image = try #require(renderer.render(at: url, settings: settings(t, n), scale: scale))
            let px = GoldenTests.pixels(image)
            let c = layout.center(layout.neutral)
            let lab = try #require(ColorChecker.lab(
                of: px, width: image.width, height: image.height,
                x: c.x * scale, y: c.y * scale, half: max(1, layout.half * scale)))
            return (lab.1, lab.2)
        }

        // Pick white balance: drive the neutral patch's a*, b* to zero with a few secant steps at 1/4 scale.
        let asShot = try #require(renderer.asShotWhiteBalance(at: url))
        var (t, n) = (asShot.temperature, asShot.tint)
        for _ in 0..<6 {
            let (a, b) = try neutralAB(t, n, scale: 0.25)
            if hypot(a, b) < 0.3 { break }
            let (at, bt) = try neutralAB(t + 200, n, scale: 0.25)
            let (an, bn) = try neutralAB(t, n + 5, scale: 0.25)
            // Solve J·d = -[a, b] for d = (Δtemperature, Δtint).
            let j = (a: (at - a) / 200, b: (bt - b) / 200, c: (an - a) / 5, d: (bn - b) / 5)
            let det = j.a * j.d - j.c * j.b
            guard abs(det) > 1e-9 else { break }
            t += (-a * j.d + b * j.c) / det
            n += (-j.a * b + j.b * a) / det
            t = min(max(t, 2000), 50000); n = min(max(n, -150), 150)
        }

        let image = try #require(renderer.render(at: url, settings: settings(t, n), scale: 1))
        let px = GoldenTests.pixels(image)
        print("colorchecker: \(camera): white balance \(Int(t.rounded())) K, tint \(Int(n.rounded()))")
        print("colorchecker: camera,patch,name,L,a,b,deltaE2000,dL,dC,dh")
        var sum = 0.0
        for (i, patch) in ColorChecker.patches.enumerated() {
            let c = layout.center(i)
            let lab = try #require(ColorChecker.lab(
                of: px, width: image.width, height: image.height, x: c.x, y: c.y, half: layout.half),
                "patch \(i + 1) is outside the image")
            let d = ColorChecker.difference(measured: lab, reference: patch.lab)
            sum += d.deltaE
            print(String(format: "colorchecker: %@,%d,%@,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.1f",
                         camera, i + 1, patch.name, lab.0, lab.1, lab.2, d.deltaE, d.dL, d.dC, d.dh))
        }
        print(String(format: "colorchecker: %@,mean,,,,,%.2f,,,", camera, sum / 24))
    }
}
