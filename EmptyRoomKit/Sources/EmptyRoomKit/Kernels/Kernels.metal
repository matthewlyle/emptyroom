#include <CoreImage/CoreImage.h>
using namespace metal;

extern "C" {
namespace coreimage {
    float4 erIdentity(sample_t s) { return s; }
}
}
