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
            float y = dot(e, float3(0.2126, 0.7152, 0.0722));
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

    /// Calibration's shadow tint: green (negative) to magenta (positive), fading out by luma 0.35.
    float4 erShadowTint(sample_t s, float amount) {
        float4 u = unpremultiply(s);
        float3 e = float3(erToSRGB(u.r), erToSRGB(u.g), erToSRGB(u.b));
        float y = clamp(dot(clamp(e, 0.0, 1.0), float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
        float w = 1.0 - smoothstep(0.0, 0.35, y);
        float d = amount / 100.0 * 0.06 * w;
        float3 o = float3(e.r + d * 0.5, e.g - d, e.b + d * 0.5);
        return premultiply(float4(erFromSRGB(o.r), erFromSRGB(o.g), erFromSRGB(o.b), u.a));
    }

    /// Luminance of `image`, chroma of `blurred`.
    float4 erChromaSmooth(sample_t image, sample_t blurred) {
        const float3 w = float3(0.2126, 0.7152, 0.0722);
        float3 a = image.rgb, b = blurred.rgb;
        return float4(b + (dot(a, w) - dot(b, w)), image.a);
    }
}
}
