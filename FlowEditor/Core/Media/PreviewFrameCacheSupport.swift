import CoreGraphics
import CoreVideo
import UIKit

struct PreviewCachedMediaPixelBuffer {
    let pixelBuffer: CVPixelBuffer
    let preferredTransform: CGAffineTransform
}

final class PreviewImageEncodingBox: @unchecked Sendable {
    let image: UIImage

    init(_ image: UIImage) {
        self.image = image
    }
}
