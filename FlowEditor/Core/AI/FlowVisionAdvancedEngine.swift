import AVFoundation
import CoreML
import CoreVideo
import Foundation
import simd
import UIKit
import Vision

struct FlowVisionMotionVector: Codable, Equatable, Identifiable {
    var id: String { "\(x)-\(y)" }
    let x: Int
    let y: Int
    let dx: Double
    let dy: Double
    var magnitude: Double { hypot(dx, dy) }
}

struct FlowVisionRegistrationResult: Codable, Equatable {
    enum Kind: String, Codable { case translation, homography }
    let kind: Kind
    let transform: [Double]
}

struct FlowVisionTrackedRectangle: Codable, Equatable, Identifiable {
    var id: Int { frameIndex }
    let frameIndex: Int
    let timeSeconds: Double
    let boundingBox: FlowVisionRect
    let confidence: Double
}

struct FlowVisionTrajectoryPoint: Codable, Equatable {
    let timeSeconds: Double
    let x: Double
    let y: Double
}

struct FlowVisionTrajectory: Codable, Equatable, Identifiable {
    var id: Int { index }
    let index: Int
    let points: [FlowVisionTrajectoryPoint]
    let equationCoefficients: [Double]
}

struct FlowVisionCoreMLPrediction: Codable, Equatable, Identifiable {
    var id: Int { index }
    let index: Int
    let label: String
    let confidence: Double
}

enum FlowVisionAdvancedError: LocalizedError {
    case invalidImageDimensions
    case noAlignment
    case modelUnavailable
    case unsupportedLensSmudge
    case invalidVideo
    case invalidTrackingSeed

    var errorDescription: String? {
        switch self {
        case .invalidImageDimensions: return "Both images must have valid, matching dimensions."
        case .noAlignment: return "Vision could not align these images."
        case .modelUnavailable: return "The selected Core ML model could not be loaded by Vision."
        case .unsupportedLensSmudge: return "Lens-smudge detection requires iOS 26 and supported hardware (A14 Bionic or later, or M1 or later)."
        case .invalidVideo: return "The selected video could not be analysed."
        case .invalidTrackingSeed: return "Choose a tracking region fully inside the video frame."
        }
    }
}

actor FlowVisionAdvancedEngine {
    func register(reference: CGImage, floating: CGImage, kind: FlowVisionRegistrationResult.Kind) throws -> FlowVisionRegistrationResult {
        guard reference.width == floating.width, reference.height == floating.height,
              reference.width > 0, reference.height > 0 else {
            throw FlowVisionAdvancedError.invalidImageDimensions
        }
        switch kind {
        case .translation:
            let request = VNTranslationalImageRegistrationRequest(targetedCGImage: floating, options: [:])
            try VNImageRequestHandler(cgImage: reference).perform([request])
            guard let t = request.results?.first?.alignmentTransform else { throw FlowVisionAdvancedError.noAlignment }
            return .init(kind: .translation, transform: [Double(t.a), Double(t.b), Double(t.c), Double(t.d), Double(t.tx), Double(t.ty)])
        case .homography:
            let request = VNHomographicImageRegistrationRequest(targetedCGImage: floating, options: [:])
            try VNImageRequestHandler(cgImage: reference).perform([request])
            guard let m = request.results?.first?.warpTransform else { throw FlowVisionAdvancedError.noAlignment }
            return .init(kind: .homography, transform: [
                Double(m.columns.0.x), Double(m.columns.0.y), Double(m.columns.0.z),
                Double(m.columns.1.x), Double(m.columns.1.y), Double(m.columns.1.z),
                Double(m.columns.2.x), Double(m.columns.2.y), Double(m.columns.2.z)
            ])
        }
    }

    func trackRectangle(in url: URL, seed: CGRect, framesPerSecond: Double = 5, maximumFrames: Int = 900) async throws -> [FlowVisionTrackedRectangle] {
        guard seed.minX >= 0, seed.minY >= 0, seed.maxX <= 1, seed.maxY <= 1,
              seed.width > 0, seed.height > 0 else { throw FlowVisionAdvancedError.invalidTrackingSeed }
        guard framesPerSecond.isFinite, (0.1...30).contains(framesPerSecond), (1...1800).contains(maximumFrames) else {
            throw FlowVisionAdvancedError.invalidVideo
        }
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        guard duration.isFinite, duration > 0 else { throw FlowVisionAdvancedError.invalidVideo }
        let count = min(maximumFrames, max(1, Int(ceil(duration * framesPerSecond))))
        let sampleInterval = count > 1 ? duration / Double(count - 1) : 0
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let rectangle = VNRectangleObservation(
            requestRevision: VNDetectRectanglesRequestRevision1,
            topLeft: CGPoint(x: seed.minX, y: seed.maxY),
            topRight: CGPoint(x: seed.maxX, y: seed.maxY),
            bottomRight: CGPoint(x: seed.maxX, y: seed.minY),
            bottomLeft: CGPoint(x: seed.minX, y: seed.minY)
        )
        let request = VNTrackRectangleRequest(rectangleObservation: rectangle)
        request.trackingLevel = .accurate
        let sequence = VNSequenceRequestHandler()
        var output: [FlowVisionTrackedRectangle] = []
        output.reserveCapacity(count)
        for index in 0..<count {
            try Task.checkCancellation()
            let time = min(Double(index) * sampleInterval, max(duration - 0.001, 0))
            let frame = try generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 600), actualTime: nil)
            request.isLastFrame = index == count - 1
            try sequence.perform([request], on: frame)
            guard let observation = request.results?.first as? VNRectangleObservation else { continue }
            let box = observation.boundingBox
            output.append(.init(frameIndex: index, timeSeconds: time,
                boundingBox: .init(x: Double(box.minX), y: Double(box.minY), width: Double(box.width), height: Double(box.height)),
                confidence: Double(observation.confidence)))
        }
        return output
    }

    func detectTrajectories(in url: URL, framesPerSecond: Double = 15, trajectoryLength: Int = 15, maximumFrames: Int = 900) async throws -> [FlowVisionTrajectory] {
        guard framesPerSecond.isFinite, (1...30).contains(framesPerSecond),
              (5...60).contains(trajectoryLength), (1...1800).contains(maximumFrames) else {
            throw FlowVisionAdvancedError.invalidVideo
        }
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        guard duration.isFinite, duration > 0 else { throw FlowVisionAdvancedError.invalidVideo }
        let count = min(maximumFrames, max(1, Int(ceil(duration * framesPerSecond))))
        let sampleInterval = count > 1 ? duration / Double(count - 1) : 0
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        let spacing = CMTime(seconds: max(sampleInterval, 1.0 / 30.0), preferredTimescale: 600)
        let request = VNDetectTrajectoriesRequest(frameAnalysisSpacing: spacing, trajectoryLength: trajectoryLength)
        let sequence = VNSequenceRequestHandler()
        for index in 0..<count {
            try Task.checkCancellation()
            let time = min(Double(index) * sampleInterval, max(duration - 0.001, 0))
            let frame = try generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 600), actualTime: nil)
            request.targetFrameTime = CMTime(seconds: time, preferredTimescale: 600)
            try sequence.perform([request], on: frame)
        }
        let lastSampleTime = Double(count - 1) * sampleInterval
        return (request.results ?? []).enumerated().map { index, item in
            let pointCount = item.detectedPoints.count
            let points = item.detectedPoints.enumerated().map { pointIndex, point in
                FlowVisionTrajectoryPoint(
                    timeSeconds: max(0, lastSampleTime - Double(pointCount - 1 - pointIndex) * sampleInterval),
                    x: point.x,
                    y: point.y
                )
            }
            let coefficients = item.equationCoefficients
            return FlowVisionTrajectory(
                index: index,
                points: points,
                equationCoefficients: [Double(coefficients.x), Double(coefficients.y), Double(coefficients.z)]
            )
        }
    }

    func runCoreMLModel(at url: URL, on image: UIImage) throws -> [FlowVisionCoreMLPrediction] {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let modelURL: URL
        switch url.pathExtension.lowercased() {
        case "mlmodel", "mlpackage": modelURL = try MLModel.compileModel(at: url)
        case "mlmodelc": modelURL = url
        default: throw FlowVisionAdvancedError.modelUnavailable
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let model = try MLModel(contentsOf: modelURL, configuration: configuration)
        let visionModel = try VNCoreMLModel(for: model)
        let request = VNCoreMLRequest(model: visionModel)
        request.imageCropAndScaleOption = .scaleFit
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).enumerated().map { index, observation in
            let label: String
            if let item = observation as? VNClassificationObservation {
                label = item.identifier
            } else if let item = observation as? VNRecognizedObjectObservation {
                label = item.labels.map(\.identifier).joined(separator: ", ")
            } else {
                label = String(describing: type(of: observation))
            }
            return .init(index: index, label: label, confidence: Double(observation.confidence))
        }
    }

    func lensSmudgeConfidence(for image: CGImage) async throws -> Double {
        guard #available(iOS 26.0, *) else { throw FlowVisionAdvancedError.unsupportedLensSmudge }
        let request = DetectLensSmudgeRequest(.revision1)
        let observation = try await request.perform(on: image, orientation: nil)
        return Double(observation.confidence)
    }

    func sampleOpticalFlow(from source: CGImage, to target: CGImage, gridSize: Int = 24) throws -> [FlowVisionMotionVector] {
        guard source.width == target.width, source.height == target.height, (4...96).contains(gridSize) else {
            throw FlowVisionAdvancedError.invalidImageDimensions
        }
        let request = VNGenerateOpticalFlowRequest(targetedCGImage: target, options: [:])
        request.computationAccuracy = .medium
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
        request.keepNetworkOutput = false
        try VNImageRequestHandler(cgImage: source).perform([request])
        guard let buffer = request.results?.first?.pixelBuffer else { throw FlowVisionEngineError.outputGenerationFailed }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw FlowVisionEngineError.outputGenerationFailed }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let columns = min(gridSize, width), rows = min(gridSize, height)
        var result: [FlowVisionMotionVector] = []
        result.reserveCapacity(columns * rows)
        for row in 0..<rows {
            let y = min(height - 1, Int((Double(row) + 0.5) * Double(height) / Double(rows)))
            let line = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float.self)
            for column in 0..<columns {
                let x = min(width - 1, Int((Double(column) + 0.5) * Double(width) / Double(columns)))
                result.append(.init(x: x, y: y, dx: Double(line[x * 2]), dy: Double(line[x * 2 + 1])))
            }
        }
        return result
    }
}
