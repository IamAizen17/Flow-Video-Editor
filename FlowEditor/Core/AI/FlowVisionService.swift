import UIKit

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

/// Compatibility facade. New AI workflows should call FlowVisionEngine directly.
actor FlowVisionService {
    private let engine = FlowVisionEngine()

    func createPersonCutout(from image: UIImage) async throws -> UIImage {
        do {
            return try await engine.createPersonCutout(from: image)
        } catch FlowVisionEngineError.unsupportedImage {
            throw FlowVisionError.unsupportedImage
        } catch FlowVisionEngineError.noPersonDetected {
            throw FlowVisionError.noPersonDetected
        } catch FlowVisionEngineError.maskGenerationFailed {
            throw FlowVisionError.maskGenerationFailed
        } catch {
            throw FlowVisionError.outputGenerationFailed
        }
    }
}
