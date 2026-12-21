import CoreImage
import Foundation

public enum RawDecodeError: Error {
    case unsupported(URL)
}

/// Decodes a raw file with Apple's raw engine.
public enum RawDecoder {
    public static func image(at url: URL) throws -> CIImage {
        guard let filter = CIRAWFilter(imageURL: url) else { throw RawDecodeError.unsupported(url) }
        filter.extendedDynamicRangeAmount = 2
        guard let image = filter.outputImage else {
            throw RawDecodeError.unsupported(url)
        }
        return image
    }
}
