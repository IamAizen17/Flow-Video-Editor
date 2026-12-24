import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UIKit
import Vision

enum FlowVisionError: LocalizedError, Equatable {
    case unsupportedImage
    case noPersonDetected
    case maskGenerationFailed
    case outputGenerationFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedImage: return "This image format could not be processed."
        case .noPersonDetected: return "No person was detected in this image."
        case .maskGenerationFailed: return "FLOW could not create a subject mask."
        case .outputGenerationFailed: return "FLOW could not create the cutout image."
        }
    }
}

/// On-device image understanding backed by Vision. Independent of SwiftUI and project mutation.
actor FlowVisionService {
    private let imageContext = CIContext(options: [.cacheIntermediates: false])

    func createPersonCutout(from image: UIImage) async throws -> UIImage {
        try Task.checkCancellation()
        guard let cgImage = image.cgImage else { throw FlowVisionError.unsupportedImage }

        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        try handler.perform([request])
        try Task.checkCancellation()

        guard let observation = request.results?.first else {
            throw FlowVisionError.noPersonDetected
        }

        let orientedSource = CIImage(cgImage: cgImage).oriented(forExifOrientation: Int32(orientation.rawValue))
        let source = orientedSource.transformed(by: CGAffineTransform(
            translationX: -orientedSource.extent.minX,
            y: -orientedSource.extent.minY
        ))
        let rawMask = CIImage(cvPixelBuffer: observation.pixelBuffer)
        guard rawMask.extent.width > 0, rawMask.extent.height > 0 else {
            throw FlowVisionError.maskGenerationFailed
        }

        let mask = rawMask.transformed(by: CGAffineTransform(
            scaleX: source.extent.width / rawMask.extent.width,
            y: source.extent.height / rawMask.extent.height
        )).cropped(to: source.extent)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = source
        blend.backgroundImage = CIImage(color: .clear).cropped(to: source.extent)
        blend.maskImage = mask

        guard let output = blend.outputImage,
              let rendered = imageContext.createCGImage(output, from: source.extent) else {
            throw FlowVisionError.outputGenerationFailed
        }

        return UIImage(cgImage: rendered, scale: image.scale, orientation: .up)
    }

    private static func cgOrientation(for orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .down: return .down
        case .downMirrored: return .downMirrored
        case .left: return .left
        case .leftMirrored: return .leftMirrored
        case .right: return .right
        case .rightMirrored: return .rightMirrored
        case .upMirrored: return .upMirrored
        case .up, .unknown: return .up
        @unknown default: return .up
        }
    }
}
