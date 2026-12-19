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
