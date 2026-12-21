#include <CoreImage/CoreImage.h>
using namespace metal;

extern "C" {
namespace coreimage {
    float4 erIdentity(sample_t s) { return s; }
}
}

extern "C" {
namespace coreimage {
    /// The scene-referred shaper every tone and color kernel edits through, defined once:
    /// log2(1 + x / a) / D on linear working-space light x, odd in x. It is a log around mid-gray
    /// (about 11.5 stops from 0 to 5 stops over 0.18, one stop is about 1/11.5 of the axis, and
    /// 0.18 lands near 0.57 whatever the edit) with a linear toe so 0 maps to 0. It is not a display
    /// encoding: the one step to the display or export space is the output transform, after every
    /// edit. Keep the constants in step with `WorkingSpace.shaper` in Swift.
    constant float kA = 0.001953125;
    constant float kD = 11.5275;
    static float erShape(float x) { return copysign(log2(1.0 + abs(x) / kA) / kD, x); }
    static float erUnshape(float s) { return copysign(kA * (exp2(abs(s) * kD) - 1.0), s); }
    /// Oklab (Björn Ottosson, 2020) of linear working-space light: the mixer, vibrance, saturation
    /// and grading edit in it so a hue or chroma move leaves L alone. The matrices are Oklab's M1
    /// composed with the Display P3 to XYZ matrix (rows normalized so white is exactly L = 1, a = b = 0)
    /// and Oklab's M2. Keep them in step with `WorkingSpace.oklab` in Swift. Extended range: the cube
    /// root is odd, so values above 1 and below 0 round-trip.
    static float erCbrt(float x) { return copysign(pow(abs(x), 1.0 / 3.0), x); }
    static float3 erToOklab(float3 c) {
        float3 l = float3(
            erCbrt(dot(c, float3(0.481379855, 0.462118372, 0.056501773))),
            erCbrt(dot(c, float3(0.228831942, 0.653216819, 0.117951239))),
            erCbrt(dot(c, float3(0.083945754, 0.224165269, 0.691888977))));
        return float3(
            dot(l, float3(0.210454255, 0.793617785, -0.004072047)),
            dot(l, float3(1.977998495, -2.428592205, 0.450593710)),
            dot(l, float3(0.025904037, 0.782771766, -0.808675766)));
    }
    static float3 erFromOklab(float3 o) {
        float3 l = float3(
            o.x + 0.396337792 * o.y + 0.215803758 * o.z,
            o.x - 0.105561342 * o.y - 0.063854175 * o.z,
            o.x - 0.089484182 * o.y - 1.291485538 * o.z);
        l = l * l * l;
        return float3(
            dot(l, float3(3.127768957, -2.257135766, 0.129366809)),
            dot(l, float3(-1.091009016, 2.413331714, -0.322322698)),
            dot(l, float3(-0.026010809, -0.508041322, 1.534052131)));
    }
    /// One channel through its row of the 1D curve texture (`n` texels wide, 3 channels in RGB,
    /// spanning 0…`top` on the shaped axis), linearly interpolated; outside it the curve continues
    /// with slope 1.
    static float erCurve(sampler lut, float n, float top, float c, int channel) {
        float x = clamp(c, 0.0, top) / top;
        float4 t = lut.sample(samplerTransform(lut, float2(x * (n - 1.0) + 0.5, 0.5)));
        float y = t[channel];
        return c < 0.0 ? y + c : (c > top ? y + (c - top) : y);
    }
    /// Tone curve on shaped values, working space in and out.
    float4 erToneCurve(sampler image, sampler lut, float n, float top) {
        float4 s = unpremultiply(image.sample(image.coord()));
        float3 e = float3(erShape(s.r), erShape(s.g), erShape(s.b));
        float3 o = float3(erCurve(lut, n, top, e.r, 0), erCurve(lut, n, top, e.g, 1), erCurve(lut, n, top, e.b, 2));
        return premultiply(float4(erUnshape(o.r), erUnshape(o.g), erUnshape(o.b), s.a));
    }
}
}

extern "C" {
namespace coreimage {
    /// Band centers in degrees of OkLCh hue: red, orange, yellow, green, aqua, blue, purple, magenta
    /// (red, yellow, green, aqua, blue and magenta are the Display P3 primaries and secondaries).
    /// A pixel belongs to the two bands around its hue, by a smoothstep, so the weights sum to 1
    /// and change smoothly across every band edge. Keep in step with `ColorMixerGroup.centers`.
    static void erBandWeights(float h, thread float *w) {
        const float c[9] = {29.0, 65.0, 110.0, 146.0, 193.0, 264.0, 298.0, 331.0, 389.0};
        if (h < c[0]) h += 360.0;
        for (int i = 0; i < 8; i++) w[i] = 0.0;
        for (int i = 0; i < 8; i++) {
            if (h >= c[i] && h < c[i + 1]) {
                float t = (h - c[i]) / (c[i + 1] - c[i]);
                t = t * t * (3.0 - 2.0 * t);
                w[i] += 1.0 - t;
                w[(i + 1) % 8] += t;
            }
        }
    }
    /// Color mixer on linear working-space light, in OkLCh. `hue*`, `sat*`, `lum*`, `gray*` hold the
    /// 8 band amounts (−100…100) as two float4 each. Hue ±100 moves a band's h ±30°, saturation
    /// scales C by 1 + amount, luminance moves L by up to ±0.6 stop's worth (a factor exp2(0.2) on L),
    /// and gray weights are stops; both are weighted by the pixel's chroma so grays stay put.
    /// `grayscale` > 0.5 converts to black and white with the gray weights.
    float4 erColorMixer(
        sample_t s, float4 hueA, float4 hueB, float4 satA, float4 satB, float4 lumA, float4 lumB,
        float4 grayA, float4 grayB, float grayscale, float3 lumaW
    ) {
        float4 u = unpremultiply(s);
        float3 lab = erToOklab(u.rgb);
        float chroma = length(lab.yz);
        float h = atan2(lab.z, lab.y) * 57.29577951;
        if (h < 0.0) h += 360.0;
        float weight = clamp(chroma / 0.12, 0.0, 1.0);
        float w[8];
        erBandWeights(h, w);
        float hue[8] = {hueA.x, hueA.y, hueA.z, hueA.w, hueB.x, hueB.y, hueB.z, hueB.w};
        float sa[8] = {satA.x, satA.y, satA.z, satA.w, satB.x, satB.y, satB.z, satB.w};
        float lu[8] = {lumA.x, lumA.y, lumA.z, lumA.w, lumB.x, lumB.y, lumB.z, lumB.w};
        float gr[8] = {grayA.x, grayA.y, grayA.z, grayA.w, grayB.x, grayB.y, grayB.z, grayB.w};
        float dh = 0.0, ds = 0.0, dl = 0.0, dg = 0.0;
        for (int i = 0; i < 8; i++) {
            dh += w[i] * hue[i]; ds += w[i] * sa[i]; dl += w[i] * lu[i]; dg += w[i] * gr[i];
        }
        if (grayscale > 0.5) {
            // Gray is the working space's luminance of the linear light; the gray weights are stops.
            float y = max(dot(u.rgb, lumaW), 0.0);
            return premultiply(float4(float3(y * exp2(dg / 100.0 * weight * 1.5)), u.a));
        }
        float nh = (h + dh / 100.0 * 30.0) * 0.017453293;
        float nc = chroma * max(1.0 + ds / 100.0, 0.0);
        float nl = lab.x * exp2(dl / 100.0 * 0.2 * weight);
        return premultiply(float4(erFromOklab(float3(nl, nc * cos(nh), nc * sin(nh))), u.a));
    }

    /// Vibrance and saturation on linear working-space light, in Oklab: saturation scales C by
    /// 1 + amount (−1 is gray at the input's L); vibrance scales it by 1 + amount × (1 − C / 0.25)³,
    /// so low-chroma colors move most and saturated ones barely.
    float4 erPresenceColor(sample_t s, float vibrance, float saturation) {
        float4 u = unpremultiply(s);
        float3 lab = erToOklab(u.rgb);
        float chroma = length(lab.yz);
        float k = 1.0 - clamp(chroma / 0.25, 0.0, 1.0);
        float scale = max(1.0 + vibrance * k * k * k, 0.0) * max(1.0 + saturation, 0.0);
        return premultiply(float4(erFromOklab(float3(lab.x, lab.y * scale, lab.z * scale)), u.a));
    }
}
}

extern "C" {
namespace coreimage {
    /// Color grading in Oklab on linear working-space light. Each tint is float4(a offset, b offset,
    /// 0, L offset), precomputed from hue/saturation/luminance. Shadows, midtones and highlights weigh
    /// in by Oklab L around `pivot` (balance); `k` (0.05…0.5, blending) sets how wide they overlap.
    /// The weights sum to 1; `globalT` applies everywhere.
    float4 erColorGrade(sample_t s, float4 shadowT, float4 midT, float4 highT, float4 globalT, float pivot, float k) {
        float4 u = unpremultiply(s);
        float3 lab = erToOklab(u.rgb);
        float y = clamp(lab.x, 0.0, 1.0);
        float ws, wm, wh;
        if (y < pivot) {
            float f = smoothstep(0.5 - k, 0.5 + k, y / pivot);
            ws = 1.0 - f; wm = f; wh = 0.0;
        } else {
            float f = smoothstep(0.5 - k, 0.5 + k, (y - pivot) / (1.0 - pivot));
            ws = 0.0; wm = 1.0 - f; wh = f;
        }
        float4 t = shadowT * ws + midT * wm + highT * wh + globalT;
        return premultiply(float4(erFromOklab(lab + float3(t.w, t.x, t.y)), u.a));
    }

    /// Post-crop vignette. `geo` = image x, y, width, height in pixels. `p1` = amount (−1…1),
    /// midpoint, feather, roundness (−1…1). `p2` = style (1 highlight priority, 2 color priority,
    /// 3 paint overlay), highlight contrast (0…1).
    float4 erVignette(sample_t s, float4 geo, float4 p1, float4 p2, destination dest) {
        float2 half2 = geo.zw * 0.5;
        float2 p = (dest.coord() - geo.xy - half2) / half2;
        float round = p1.w;
        float2 q = p;
        if (round > 0.0) q = mix(p, p * half2 / max(half2.x, half2.y), round);
        float n = round < 0.0 ? 2.0 + (-round) * 6.0 : 2.0;
        float2 a = pow(abs(q), n);
        float d = pow(a.x + a.y, 1.0 / n) / pow(2.0, 1.0 / n);
        // Falloff: gain exp(-((d - start) / width)^1.77) at amount -100 (corners nearly black),
        // blended linearly with no vignette below that.
        float start = p1.y * 0.42;
        float width = 0.12 + p1.z * 0.16;
        float t = pow(max(d - start, 0.0) / width, 1.77);
        float amount = p1.x;
        // Corners keep a sliver of light even at -100.
        float m = abs(amount) * 0.992 * (1.0 - exp(-t));
        float g = 1.0 - m;
        float4 u = unpremultiply(s);
        float3 c = u.rgb;
        if (p2.x < 1.5) {
            // Highlight priority: darkens before the tone curve, so bright pixels lose
            // less than a plain multiply would take (out = g x / (1 - 0.855 x (1 - g))). The higher the
            // highlight contrast, the more of their brightness highlights keep.
            float3 x = amount < 0.0 ? c : 1.0 - c;
            float3 o = g * x / (1.0 - 0.855 * x * m);
            o = mix(o, x, p2.y * clamp(x, 0.0, 1.0));
            c = amount < 0.0 ? o : 1.0 - o;
        } else {
            float3 e = float3(erShape(c.r), erShape(c.g), erShape(c.b));
            // Toward black (the shaper's bottom stop) or white (1.0 linear), in stops.
            float3 target = float3(amount < 0.0 ? 0.0 : erShape(1.0));
            e = mix(e, target, m);
            c = float3(erUnshape(e.r), erUnshape(e.g), erUnshape(e.b));
        }
        return premultiply(float4(c, u.a));
    }

    static float erHash(float2 cell, float seed) {
        float3 p3 = fract(float3(cell.xyx) * 0.1031 + seed);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z) * 2.0 - 1.0;
    }
    static float erValueNoise(float2 p, float seed) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(erHash(i, seed), erHash(i + float2(1, 0), seed), f.x),
                   mix(erHash(i + float2(0, 1), seed), erHash(i + float2(1, 1), seed), f.x), f.y);
    }

    /// Film grain. `geo` = image x, y, width, height in pixels. `p` = strength (0…1, in encoded
    /// value), cell size in pixels, roughness (0…1), seed. Positions are taken relative to the
    /// image, so the pattern is the same at any render scale.
    float4 erGrain(sample_t s, float4 geo, float4 p, float3 lumaW, destination dest) {
        float2 pos = (dest.coord() - geo.xy) / p.y;
        float smooth = erValueNoise(pos, p.w);
        float fine = erValueNoise(pos * 2.3 + 17.0, p.w + 5.0);
        float rough = erHash(floor(pos * 1.7), p.w + 11.0);
        float noise = mix(smooth * 1.6, mix(fine * 1.6, rough, 0.5), p.z);
        float4 u = unpremultiply(s);
        float3 e = float3(erShape(u.r), erShape(u.g), erShape(u.b));
        float l = clamp(erShape(dot(max(u.rgb, 0.0), lumaW)), 0.0, 1.0);
        float weight = 0.35 + 0.65 * 4.0 * l * (1.0 - l);
        e += noise * p.x * weight;
        return premultiply(float4(erUnshape(e.r), erUnshape(e.g), erUnshape(e.b), u.a));
    }
}
}

extern "C" {
namespace coreimage {
    /// HDR slider: light above SDR white (1.0) scaled by `amount`; at or below 1.0 untouched.
    float4 erHeadroomAmount(sample_t s, float amount) {
        float3 c = unpremultiply(s).rgb;
        float3 o = select(1.0 + (c - 1.0) * amount, c, c <= 1.0);
        return premultiply(float4(o, s.a));
    }
}
}

extern "C" {
namespace coreimage {
    static float3 erMul(float3 r0, float3 r1, float3 r2, float3 v) { return float3(dot(r0, v), dot(r1, v), dot(r2, v)); }
    static float erSRGBEncode(float x) {
        float a = abs(x);
        return copysign(a <= 0.0031308 ? 12.92 * a : 1.055 * pow(a, 1.0 / 2.4) - 0.055, x);
    }
    static float erSRGBDecode(float e) {
        float a = abs(e);
        return copysign(a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4), e);
    }
    /// Linear light in the LUT's input space to the encoding its file expects: 0 sRGB, 1 S-Log3, 2 ACEScct.
    static float erLutEncode(float x, int transfer) {
        if (transfer == 1) {
            return x >= 0.01125 ? (420.0 + log10((x + 0.01) / 0.19) * 261.5) / 1023.0
                                : (x * (171.2102946929 - 95.0) / 0.01125 + 95.0) / 1023.0;
        }
        if (transfer == 2) {
            return x <= 0.0078125 ? 10.5402377416545 * x + 0.0729055341958355 : (log2(x) + 9.72) / 17.52;
        }
        return erSRGBEncode(x);
    }
    /// Working space to the LUT's lattice coordinates: the input encoding scaled so the file's
    /// DOMAIN_MIN…DOMAIN_MAX is 0…1 (the cube filter clamps to it).
    float4 erLutIn(sample_t s, float transfer, float3 m0, float3 m1, float3 m2, float3 dmin, float3 dmax) {
        float3 v = erMul(m0, m1, m2, s.rgb);
        float3 e = float3(erLutEncode(v.r, int(transfer)), erLutEncode(v.g, int(transfer)), erLutEncode(v.b, int(transfer)));
        return float4(clamp((e - dmin) / (dmax - dmin), 0.0, 1.0), s.a);
    }
    /// The LUT's result back to the working space, blended `k` of the way from the unchanged photo,
    /// both in the output space's encoding. Display-encoded inputs carry what the cube clamped
    /// away (out-of-domain color) through unchanged; log inputs have no such residual.
    float4 erLutOut(sample_t original, sample_t result, float transfer, float carry, float k, float outMin, float outScale,
                    float3 i0, float3 i1, float3 i2, float3 t0, float3 t1, float3 t2, float3 f0, float3 f1, float3 f2,
                    float3 dmin, float3 dmax) {
        int tf = int(transfer);
        float3 v = erMul(i0, i1, i2, original.rgb);
        float3 e = float3(erLutEncode(v.r, tf), erLutEncode(v.g, tf), erLutEncode(v.b, tf));
        float3 over = carry > 0.5 ? e - clamp(e, dmin, dmax) : float3(0.0);
        float3 lut = result.rgb * outScale + outMin + over;
        float3 o = erMul(t0, t1, t2, original.rgb);
        float3 base = float3(erSRGBEncode(o.r), erSRGBEncode(o.g), erSRGBEncode(o.b));
        float3 mixed = base + (lut - base) * k;
        float3 lin = float3(erSRGBDecode(mixed.r), erSRGBDecode(mixed.g), erSRGBDecode(mixed.b));
        return float4(erMul(f0, f1, f2, lin), original.a);
    }
}
}

extern "C" {
namespace coreimage {
    /// OkLab of linear Display P3 (Ottosson's M1 composed with the P3 to XYZ matrix) and back.
    /// Keep in step with `GamutMapping` in Swift.
    constant float3x3 kP3ToLMS = float3x3(
        float3(0.4813272912, 0.2288381014, 0.0839860178),
        float3(0.4620679117, 0.6532343999, 0.2242727893),
        float3(0.0564956028, 0.1179544132, 0.6922208389));
    constant float3x3 kLMSToP3 = float3x3(
        float3(3.1281105296, -1.0911281613, -0.0260136496),
        float3(-2.2570750190, 2.4132667622, -0.5080276491),
        float3(0.1293047886, -0.3221681710, 1.5333166822));
    static float3 erP3ToOkLab(float3 c) {
        float3 l = kP3ToLMS * c;
        l = sign(l) * pow(abs(l), float3(1.0 / 3.0));
        return float3(
            0.2104542553 * l.x + 0.7936177850 * l.y - 0.0040720468 * l.z,
            1.9779984951 * l.x - 2.4285922050 * l.y + 0.4505937099 * l.z,
            0.0259040371 * l.x + 0.7827717662 * l.y - 0.8086757660 * l.z);
    }
    static float3 erOkLabToP3(float3 o) {
        float3 l = float3(
            o.x + 0.3963377774 * o.y + 0.2158037573 * o.z,
            o.x - 0.1055613458 * o.y - 0.0638541728 * o.z,
            o.x - 0.0894841775 * o.y - 1.2914855480 * o.z);
        return kLMSToP3 * (l * l * l);
    }
    static bool erInGamut(float3 t) {
        return all(t >= float3(-0.0001)) && all(t <= float3(1.0001));
    }

    /// Gamut mapping, CSS Color 4: a colour outside the output gamut keeps its OkLab lightness and
    /// hue and loses chroma, by bisection, until it fits (or the clipped colour is within a
    /// tenth of the CSS just noticeable difference of it). Working space in and out; `to0…2` are the rows of the
    /// matrix from working space to the output gamut's linear RGB, `from0…2` its inverse.
    float4 erGamutMap(sample_t s, float3 to0, float3 to1, float3 to2, float3 from0, float3 from1, float3 from2) {
        float3x3 to = float3x3(to0, to1, to2);
        float3x3 from = float3x3(from0, from1, from2);
        // The vectors are rows; Metal's constructor takes columns.
        to = transpose(to);
        from = transpose(from);
        float4 u = unpremultiply(s);
        float3 t = to * u.rgb;
        if (erInGamut(t)) return s;
        float3 o = erP3ToOkLab(u.rgb);
        if (o.x >= 1.0) return premultiply(float4(from * float3(1.0), u.a));
        if (o.x <= 0.0) return premultiply(float4(0.0, 0.0, 0.0, u.a));
        const float jnd = 0.002, eps = 0.0002;
        float3 clipped = clamp(t, 0.0, 1.0);
        float3 clippedLab = erP3ToOkLab(from * clipped);
        if (distance(clippedLab, o) < jnd) return premultiply(float4(from * clipped, u.a));
        float c = length(o.yz);
        float2 dir = o.yz / c;
        float lo = 0.0, hi = c;
        bool loInGamut = true;
        for (int i = 0; i < 20; i++) {
            float mid = 0.5 * (lo + hi);
            float3 cand = float3(o.x, dir * mid);
            float3 ct = to * erOkLabToP3(cand);
            if (loInGamut && erInGamut(ct)) { lo = mid; continue; }
            clipped = clamp(ct, 0.0, 1.0);
            float e = distance(erP3ToOkLab(from * clipped), cand);
            if (e < jnd) {
                if (jnd - e < eps) break;
                loInGamut = false;
                lo = mid;
            } else {
                hi = mid;
            }
        }
        return premultiply(float4(from * clipped, u.a));
    }
}
}
