import CoreImage
import Foundation

/// Loads the Core Image kernels in `Kernels/*.metal`, which the MetalCIKernels plugin builds into
/// `CIKernels.metallib`. Add a kernel by adding a `coreimage` function there
/// and a static accessor here.
enum MetalKernels {
    private static let library: Data = {
        guard let url = Bundle.module.url(forResource: "CIKernels", withExtension: "metallib"),
              let data = try? Data(contentsOf: url)
        else { fatalError("EmptyRoomKit is missing its CIKernels.metallib") }
        return data
    }()

    static func colorKernel(_ name: String) -> CIColorKernel {
        do { return try CIColorKernel(functionName: name, fromMetalLibraryData: library) }
        catch { fatalError("Metal kernel \(name) did not load: \(error)") }
    }

    static func kernel(_ name: String) -> CIKernel {
        do { return try CIKernel(functionName: name, fromMetalLibraryData: library) }
        catch { fatalError("Metal kernel \(name) did not load: \(error)") }
    }

    /// `erToneCurve(image, lut, n, top)`: each channel through a 1D curve texture spanning 0…`top` on the shaper axis.
    static let toneCurve = kernel("erToneCurve")

    /// `erColorMixer(image, hue×2, sat×2, lum×2, gray×2, grayscale)`: the 8-band color mixer and black & white.
    static let colorMixer = colorKernel("erColorMixer")

    /// `erColorGrade(image, shadow, mid, high, global, pivot, k)`: three-way color grading.
    static let colorGrade = colorKernel("erColorGrade")

    /// `erShadowTint(image, amount)`: calibration's green/magenta tint in the shadows.

    /// `erChromaSmooth(image, blurred)`: the first's luminance with the second's chroma.
    static let chromaSmooth = colorKernel("erChromaSmooth")

    /// `erLutIn` and `erLutOut`: the working space to a LUT's input encoding and lattice coordinates, and
    /// the cube's result back, blended by opacity.
    static let lutIn = colorKernel("erLutIn")
    static let lutOut = colorKernel("erLutOut")
    /// `erGamutMap(image, to×3, from×3)`: CSS Color 4 gamut mapping into an output gamut.
    static let gamutMap = colorKernel("erGamutMap")

    static let vignette = colorKernel("erVignette")
    static let grain = colorKernel("erGrain")

    /// Smoke kernel for the build and golden path: returns its input unchanged.
    static let identity = colorKernel("erIdentity")
}
