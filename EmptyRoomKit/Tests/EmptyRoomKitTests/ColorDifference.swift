import Foundation

/// Colour difference for tests (kept when the Lightroom compare kit was removed).
enum ColorDifference {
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
}
