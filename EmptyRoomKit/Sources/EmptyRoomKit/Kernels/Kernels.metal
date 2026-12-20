#include <CoreImage/CoreImage.h>
using namespace metal;

extern "C" {
namespace coreimage {
    float4 erIdentity(sample_t s) { return s; }
}
}

extern "C" {
namespace coreimage {
    static float erToSRGB(float c) {
        float a = abs(c);
        float v = a <= 0.0031308 ? 12.92 * a : 1.055 * pow(a, 1.0 / 2.4) - 0.055;
        return copysign(v, c);
    }
    static float erFromSRGB(float c) {
        float a = abs(c);
        float v = a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4);
        return copysign(v, c);
    }
    /// One channel through its row of the 1D curve texture (`n` texels wide, 3 channels in RGB),
    /// linearly interpolated; outside 0…1 the curve continues with slope 1.
    static float erCurve(sampler lut, float n, float c, int channel) {
        float x = clamp(c, 0.0, 1.0);
        float4 t = lut.sample(samplerTransform(lut, float2(x * (n - 1.0) + 0.5, 0.5)));
        float y = t[channel];
        return c < 0.0 ? y + c : (c > 1.0 ? y + (c - 1.0) : y);
    }
    /// Tone curve on sRGB-encoded values, working space in and out.
    float4 erToneCurve(sampler image, sampler lut, float n) {
        float4 s = unpremultiply(image.sample(image.coord()));
        float3 e = float3(erToSRGB(s.r), erToSRGB(s.g), erToSRGB(s.b));
        float3 o = float3(erCurve(lut, n, e.r, 0), erCurve(lut, n, e.g, 1), erCurve(lut, n, e.b, 2));
        return premultiply(float4(erFromSRGB(o.r), erFromSRGB(o.g), erFromSRGB(o.b), s.a));
    }
}
}

extern "C" {
namespace coreimage {
    /// Band centers in degrees of hue: red, orange, yellow, green, aqua, blue, purple, magenta.
    /// A pixel belongs to the two bands around its hue, by a smoothstep, so the weights sum to 1
    /// and change smoothly across every band edge.
    static void erBandWeights(float h, thread float *w) {
        const float c[9] = {0.0, 30.0, 60.0, 120.0, 180.0, 240.0, 275.0, 315.0, 360.0};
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
    static float3 erHSVToRGB(float h, float s, float v) {
        float hh = h / 60.0;
        float3 k = float3(5.0, 3.0, 1.0) + hh;
        k = k - 6.0 * floor(k / 6.0);
        return v - v * s * clamp(min(k, 4.0 - k), 0.0, 1.0);
    }
    /// Color mixer on sRGB-encoded values, working space in and out. `hue*`, `sat*`, `lum*`, `gray*`
    /// hold the 8 band amounts (−100…100) as two float4 each. Hue ±100 moves a band ±30°, saturation
    /// scales by 1 + amount, luminance (±0.6 stop) and gray weights are stops weighted by the pixel's saturation.
    /// `grayscale` > 0.5 converts to black and white with the gray weights.
    float4 erColorMixer(
        sample_t s, float4 hueA, float4 hueB, float4 satA, float4 satB, float4 lumA, float4 lumB,
        float4 grayA, float4 grayB, float grayscale
    ) {
        float4 u = unpremultiply(s);
        float3 e = float3(erToSRGB(u.r), erToSRGB(u.g), erToSRGB(u.b));
        float3 c = clamp(e, 0.0, 1.0);
        float mx = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b)), d = mx - mn;
        float sat = mx > 0.0 ? d / mx : 0.0;
        float h = 0.0;
        if (d > 0.0) {
            if (mx == c.r) h = (c.g - c.b) / d;
            else if (mx == c.g) h = 2.0 + (c.b - c.r) / d;
            else h = 4.0 + (c.r - c.g) / d;
            h = h * 60.0;
            if (h < 0.0) h += 360.0;
        }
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
        float3 o;
        if (grayscale > 0.5) {
            // Lightroom's gray is Rec. 709 luminance of the linear light, then sRGB-encoded.
            float y = erToSRGB(max(dot(u.rgb, float3(0.2126, 0.7152, 0.0722)), 0.0));
            o = float3(y * exp2(dg / 100.0 * sat * 1.5));
        } else {
            float nh = h + dh / 100.0 * 30.0;
            nh = nh - 360.0 * floor(nh / 360.0);
            float ns = clamp(sat * (1.0 + ds / 100.0), 0.0, 1.0);
            float3 rgb = erHSVToRGB(nh, ns, mx) * exp2(dl / 100.0 * 0.6 * ns);
            o = e + (rgb - c);
        }
        return premultiply(float4(erFromSRGB(o.r), erFromSRGB(o.g), erFromSRGB(o.b), u.a));
    }
}
}

extern "C" {
namespace coreimage {
    /// Color grading on sRGB-encoded values. Each tint is float4(red, green, blue offset, luminance
    /// offset), precomputed from hue/saturation/luminance. Shadows, midtones and highlights weigh
    /// in by luma around `pivot` (balance); `k` (0.05…0.5, blending) sets how wide they overlap.
    /// The weights sum to 1; `globalT` applies everywhere.
    float4 erColorGrade(sample_t s, float4 shadowT, float4 midT, float4 highT, float4 globalT, float pivot, float k) {
        float4 u = unpremultiply(s);
        float3 e = float3(erToSRGB(u.r), erToSRGB(u.g), erToSRGB(u.b));
        float y = clamp(dot(clamp(e, 0.0, 1.0), float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
        float ws, wm, wh;
        if (y < pivot) {
            float f = smoothstep(0.5 - k, 0.5 + k, y / pivot);
            ws = 1.0 - f; wm = f; wh = 0.0;
        } else {
            float f = smoothstep(0.5 - k, 0.5 + k, (y - pivot) / (1.0 - pivot));
            ws = 0.0; wm = 1.0 - f; wh = f;
        }
        float4 t = shadowT * ws + midT * wm + highT * wh + globalT;
        float3 o = e + t.rgb + t.a;
        return premultiply(float4(erFromSRGB(o.r), erFromSRGB(o.g), erFromSRGB(o.b), u.a));
    }

    /// Calibration's shadow tint: green (negative) to magenta (positive), fading out by luma 0.8.
    float4 erShadowTint(sample_t s, float amount) {
        float4 u = unpremultiply(s);
        float3 e = float3(erToSRGB(u.r), erToSRGB(u.g), erToSRGB(u.b));
        float y = clamp(dot(clamp(e, 0.0, 1.0), float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
        float w = 1.0 - smoothstep(0.0, 0.8, y);
        float d = amount / 100.0 * 0.029 * w;
        float3 o = float3(e.r + d * 0.356, e.g - d, e.b - d * 0.906);
        return premultiply(float4(erFromSRGB(o.r), erFromSRGB(o.g), erFromSRGB(o.b), u.a));
    }

    /// Luminance of `image`, chroma of `blurred`.
    float4 erChromaSmooth(sample_t image, sample_t blurred) {
        const float3 w = float3(0.2126, 0.7152, 0.0722);
        float3 a = image.rgb, b = blurred.rgb;
        return float4(b + (dot(a, w) - dot(b, w)), image.a);
    }

    static float erLuma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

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
        // Falloff fitted to Lightroom's exports (#57): gain exp(-((d - start) / width)^1.77) at
        // amount -100 (corners nearly black), blended linearly with no vignette below that.
        float start = p1.y * 0.42;
        float width = 0.12 + p1.z * 0.16;
        float t = pow(max(d - start, 0.0) / width, 1.77);
        float amount = p1.x;
        // Lightroom's corners keep a sliver of light even at -100.
        float m = abs(amount) * 0.992 * (1.0 - exp(-t));
        float g = 1.0 - m;
        float4 u = unpremultiply(s);
        float3 c = u.rgb;
        if (p2.x < 1.5) {
            // Highlight priority: Lightroom darkens before its tone curve, so bright pixels lose
            // less than a plain multiply would take (out = g x / (1 - 0.855 x (1 - g))). The higher the
            // highlight contrast, the more of their brightness highlights keep.
            float3 x = amount < 0.0 ? c : 1.0 - c;
            float3 o = g * x / (1.0 - 0.855 * x * m);
            o = mix(o, x, p2.y * clamp(x, 0.0, 1.0));
            c = amount < 0.0 ? o : 1.0 - o;
        } else {
            float3 e = float3(erToSRGB(c.r), erToSRGB(c.g), erToSRGB(c.b));
            if (p2.x < 2.5) {
                e = amount < 0.0 ? e * (1.0 - m) : e + (1.0 - e) * m;
            } else {
                e = mix(e, float3(amount < 0.0 ? 0.0 : 1.0), m);
            }
            c = float3(erFromSRGB(e.r), erFromSRGB(e.g), erFromSRGB(e.b));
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
    float4 erGrain(sample_t s, float4 geo, float4 p, destination dest) {
        float2 pos = (dest.coord() - geo.xy) / p.y;
        float smooth = erValueNoise(pos, p.w);
        float fine = erValueNoise(pos * 2.3 + 17.0, p.w + 5.0);
        float rough = erHash(floor(pos * 1.7), p.w + 11.0);
        float noise = mix(smooth * 1.6, mix(fine * 1.6, rough, 0.5), p.z);
        float4 u = unpremultiply(s);
        float3 e = float3(erToSRGB(u.r), erToSRGB(u.g), erToSRGB(u.b));
        float l = clamp(erLuma(e), 0.0, 1.0);
        float weight = 0.35 + 0.65 * 4.0 * l * (1.0 - l);
        e += noise * p.x * weight;
        return premultiply(float4(erFromSRGB(e.r), erFromSRGB(e.g), erFromSRGB(e.b), u.a));
    }
}
}
