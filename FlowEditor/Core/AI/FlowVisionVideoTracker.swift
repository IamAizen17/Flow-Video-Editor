import AVFoundation
import CoreMedia
import Vision

struct FlowVisionTrackPoint: Codable, Equatable, Identifiable {
    var id: Int { frameIndex }
    let frameIndex: Int
    let timeSeconds: Double
    let boundingBox: FlowVisionRect
    let confidence: Double
    let isLastFrame: Bool
}

enum FlowVisionTrackingError: LocalizedError {
    case invalidSeed
    case noInitialDetection
    case noFrames
    var errorDescription: String? {
        switch self {
        case .invalidSeed: return "Select a valid region inside the video frame."
        case .noInitialDetection: return "FLOW could not initialise tracking at the selected region."
        case .noFrames: return "No frames were available for tracking."
        }
    }
}

/// Frame-based video tracking. Samples at a bounded rate and tracks between sampled frames.
actor FlowVisionVideoTracker {
    func trackObject(
        in url: URL,
        normalizedSeed: CGRect,
        framesPerSecond: Double = 10,
        maximumFrames: Int = 900,
        minimumConfidence: Float = 0.15
    ) async throws -> [FlowVisionTrackPoint] {
        guard normalizedSeed.width > 0, normalizedSeed.height > 0,
              normalizedSeed.minX >= 0, normalizedSeed.minY >= 0,
              normalizedSeed.maxX <= 1, normalizedSeed.maxY <= 1,
              framesPerSecond.isFinite, (1...15).contains(framesPerSecond),
              (1...900).contains(maximumFrames) else {
            throw FlowVisionTrackingError.invalidSeed
        }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { throw FlowVisionTrackingError.noFrames }
        let count = min(maximumFrames, max(1, Int(ceil(seconds * framesPerSecond))))
        let effectiveFrameRate = Double(count) / seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let sequence = VNSequenceRequestHandler()
        var seed = VNDetectedObjectObservation(boundingBox: normalizedSeed)
        var output: [FlowVisionTrackPoint] = []
        output.reserveCapacity(count)

        for index in 0..<count {
            try Task.checkCancellation()
            let time = min(Double(index) / effectiveFrameRate, max(seconds - 0.001, 0))
            let frame = try generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 600), actualTime: nil)
            let request = VNTrackObjectRequest(detectedObjectObservation: seed)
            request.trackingLevel = .accurate
            try sequence.perform([request], on: frame)
            guard let observation = request.results?.first as? VNDetectedObjectObservation else { break }
            let confidence = observation.confidence
            output.append(FlowVisionTrackPoint(
                frameIndex: index,
                timeSeconds: time,
                boundingBox: FlowVisionRect(
                    x: Double(observation.boundingBox.minX),
                    y: Double(observation.boundingBox.minY),
                    width: Double(observation.boundingBox.width),
                    height: Double(observation.boundingBox.height)
                ),
                confidence: Double(confidence),
                isLastFrame: request.isLastFrame
            ))
            guard confidence >= minimumConfidence, !request.isLastFrame else { break }
            seed = VNDetectedObjectObservation(boundingBox: observation.boundingBox)
        }
        guard !output.isEmpty else { throw FlowVisionTrackingError.noInitialDetection }
        return output
    }
}
