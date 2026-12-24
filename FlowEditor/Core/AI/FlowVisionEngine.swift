import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import CoreVideo
import simd
import UIKit
import Vision

enum FlowVisionEngineError: LocalizedError, Equatable {
    case unsupportedImage
    case noPersonDetected
    case noForegroundDetected
    case maskGenerationFailed
    case outputGenerationFailed
    case invalidVideo
    case noFrames
    case unsupportedRequest

    var errorDescription: String? {
        switch self {
        case .unsupportedImage: return "This image format could not be processed."
        case .noPersonDetected: return "No person was detected in this image."
        case .noForegroundDetected: return "No foreground subject was detected."
        case .maskGenerationFailed: return "FLOW could not create a subject mask."
        case .outputGenerationFailed: return "FLOW could not create the output image."
        case .invalidVideo: return "This video could not be read."
        case .noFrames: return "No video frames were available for analysis."
        case .unsupportedRequest: return "This Vision operation is not supported on this device or system version."
        }
    }
}

/// Serialises Vision work and returns data/results without mutating projects or UI state.
actor FlowVisionEngine {
    private let imageContext = CIContext(options: [.cacheIntermediates: false])

    func createPersonCutout(from image: UIImage, quality: VNGeneratePersonSegmentationRequest.QualityLevel = .accurate) throws -> UIImage {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = quality
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try handler.perform([request])
        guard let observation = request.results?.first else { throw FlowVisionEngineError.noPersonDetected }
        let source = CIImage(cgImage: cgImage).oriented(forExifOrientation: Int32(orientation.rawValue))
        let normalizedSource = source.transformed(by: CGAffineTransform(translationX: -source.extent.minX, y: -source.extent.minY))
        let rawMask = CIImage(cvPixelBuffer: observation.pixelBuffer)
        guard rawMask.extent.width > 0, rawMask.extent.height > 0 else { throw FlowVisionEngineError.maskGenerationFailed }
        let mask = rawMask.transformed(by: CGAffineTransform(
            scaleX: normalizedSource.extent.width / rawMask.extent.width,
            y: normalizedSource.extent.height / rawMask.extent.height
        )).cropped(to: normalizedSource.extent)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = normalizedSource
        blend.backgroundImage = CIImage(color: .clear).cropped(to: normalizedSource.extent)
        blend.maskImage = mask
        guard let output = blend.outputImage,
              let rendered = imageContext.createCGImage(output, from: normalizedSource.extent) else {
            throw FlowVisionEngineError.outputGenerationFailed
        }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: .up)
    }

    func createForegroundCutout(from image: UIImage) throws -> UIImage {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
            throw FlowVisionEngineError.noForegroundDetected
        }
        let maskedBuffer = try observation.generateMaskedImage(
            ofInstances: observation.allInstances,
            from: handler,
            croppedToInstancesExtent: false
        )
        let rendered = imageContext.createCGImage(CIImage(cvPixelBuffer: maskedBuffer), from: CIImage(cvPixelBuffer: maskedBuffer).extent)
        guard let rendered else { throw FlowVisionEngineError.outputGenerationFailed }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: .up)
    }

    func createPersonInstanceCutouts(from image: UIImage) throws -> [UIImage] {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        let request = VNGeneratePersonInstanceMaskRequest()
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
            throw FlowVisionEngineError.noPersonDetected
        }
        return try observation.allInstances.enumerated().map { _, instance in
            let buffer = try observation.generateMaskedImage(
                ofInstances: IndexSet(integer: instance),
                from: handler,
                croppedToInstancesExtent: false
            )
            let ciImage = CIImage(cvPixelBuffer: buffer)
            guard let output = imageContext.createCGImage(ciImage, from: ciImage.extent) else {
                throw FlowVisionEngineError.outputGenerationFailed
            }
            return UIImage(cgImage: output, scale: image.scale, orientation: .up)
        }
    }

    func createForegroundInstanceCutouts(from image: UIImage) throws -> [UIImage] {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
            throw FlowVisionEngineError.noForegroundDetected
        }
        return try observation.allInstances.enumerated().map { _, instance in
            let buffer = try observation.generateMaskedImage(
                ofInstances: IndexSet(integer: instance),
                from: handler,
                croppedToInstancesExtent: false
            )
            let ciImage = CIImage(cvPixelBuffer: buffer)
            guard let output = imageContext.createCGImage(ciImage, from: ciImage.extent) else {
                throw FlowVisionEngineError.outputGenerationFailed
            }
            return UIImage(cgImage: output, scale: image.scale, orientation: .up)
        }
    }

    func analyzeImage(_ image: UIImage, modules: Set<FlowVisionAnalysisModule> = FlowVisionAnalysisModule.all) throws -> FlowVisionAnalysisResult {
        guard let cgImage = image.cgImage else { throw FlowVisionEngineError.unsupportedImage }
        let orientation = Self.cgOrientation(for: image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        var result = FlowVisionAnalysisResult(
            createdAt: Date(),
            imageWidth: cgImage.width,
            imageHeight: cgImage.height
        )

        if modules.contains(.textRecognition) {
            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            textRequest.usesLanguageCorrection = true
            try handler.perform([textRequest])
            result.text = (textRequest.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return FlowVisionTextItem(
                    text: candidate.string,
                    confidence: Double(candidate.confidence),
                    boundingBox: Self.rect(observation.boundingBox)
                )
            }
        }

        if modules.contains(.classification) {
            let classificationRequest = VNClassifyImageRequest()
            try handler.perform([classificationRequest])
            result.classifications = (classificationRequest.results ?? [])
                .prefix(12)
                .map { FlowVisionClassification(identifier: $0.identifier, confidence: Double($0.confidence)) }
        }

        if modules.contains(.faces) {
            let faceRequest = VNDetectFaceLandmarksRequest()
            try handler.perform([faceRequest])
            result.faces = (faceRequest.results ?? []).enumerated().map { index, face in
                FlowVisionFace(
                    id: index,
                    boundingBox: Self.rect(face.boundingBox),
                    confidence: Double(face.confidence),
                    roll: face.roll.map { Double(truncating: $0) },
                    yaw: face.yaw.map { Double(truncating: $0) },
                    landmarks: Self.faceLandmarks(face)
                )
            }
            let faceQualityRequest = VNDetectFaceCaptureQualityRequest()
            faceQualityRequest.inputFaceObservations = faceRequest.results ?? []
            if !(faceRequest.results ?? []).isEmpty {
                try handler.perform([faceQualityRequest])
                result.faceCaptureQuality = (faceQualityRequest.results ?? []).compactMap { $0.faceCaptureQuality.map { Double($0) } }
            }
        }

        if modules.contains(.humanRectangles) {
            let humanRequest = VNDetectHumanRectanglesRequest()
            try handler.perform([humanRequest])
            result.humanRectangles = (humanRequest.results ?? []).map { Self.rect($0.boundingBox) }
        }

        if modules.contains(.barcodes) {
            let barcodeRequest = VNDetectBarcodesRequest()
            try handler.perform([barcodeRequest])
            result.barcodes = (barcodeRequest.results ?? []).map {
                FlowVisionBarcode(
                    payload: $0.payloadStringValue,
                    symbology: $0.symbology.rawValue,
                    confidence: Double($0.confidence),
                    boundingBox: Self.rect($0.boundingBox)
                )
            }
        }

        if modules.contains(.rectangles) {
            let rectangleRequest = VNDetectRectanglesRequest()
            rectangleRequest.maximumObservations = 32
            try handler.perform([rectangleRequest])
            result.rectangles = (rectangleRequest.results ?? []).enumerated().map { index, item in
                let corners = [item.topLeft, item.topRight, item.bottomRight, item.bottomLeft].enumerated().map { pointIndex, point in
                    FlowVisionPoint(name: "corner-\(pointIndex)", x: Double(point.x), y: Double(point.y), confidence: Double(item.confidence))
                }
                return FlowVisionShape(id: index, boundingBox: Self.rect(item.boundingBox), confidence: Double(item.confidence), corners: corners)
            }
        }

        if modules.contains(.bodyPose) {
            let bodyRequest = VNDetectHumanBodyPoseRequest()
            try handler.perform([bodyRequest])
            result.bodyPose = (bodyRequest.results ?? []).map { Self.points($0) }
        }

        if modules.contains(.handPose) {
            let handRequest = VNDetectHumanHandPoseRequest()
            handRequest.maximumHandCount = 4
            try handler.perform([handRequest])
            result.handPose = (handRequest.results ?? []).map { Self.points($0) }
        }

        if modules.contains(.contours) {
            let contourRequest = VNDetectContoursRequest()
            contourRequest.maximumImageDimension = 1024
            try handler.perform([contourRequest])
            if let observation = contourRequest.results?.first {
                result.contourCount = observation.contourCount
                result.contours = observation.topLevelContours.enumerated().flatMap { index, contour in
                    Self.contourModels(contour, startingAt: index)
                }
            }
        }

        if modules.contains(.horizon) {
            let horizonRequest = VNDetectHorizonRequest()
            try handler.perform([horizonRequest])
            result.horizonAngle = horizonRequest.results?.first.map { Double($0.angle) }
        }

        if modules.contains(.documents) {
            let documentRequest = VNDetectDocumentSegmentationRequest()
            try handler.perform([documentRequest])
            result.documentRectangles = (documentRequest.results ?? []).enumerated().map { index, item in
                let corners = [item.topLeft, item.topRight, item.bottomRight, item.bottomLeft].enumerated().map { pointIndex, point in
                    FlowVisionPoint(name: "document-corner-\\(pointIndex)", x: Double(point.x), y: Double(point.y), confidence: Double(item.confidence))
                }
                return FlowVisionShape(id: index, boundingBox: Self.rect(item.boundingBox), confidence: Double(item.confidence), corners: corners)
            }
        }

        if modules.contains(.animalPose) {
            let animalRequest = VNDetectAnimalBodyPoseRequest()
            try handler.perform([animalRequest])
            result.animalPose = (animalRequest.results ?? []).map { Self.points($0) }
        }

        if modules.contains(.bodyPose3D) {
            if #available(iOS 17.0, *) {
                let pose3DRequest = VNDetectHumanBodyPose3DRequest()
                try handler.perform([pose3DRequest])
                result.bodyPose3D = (pose3DRequest.results ?? []).flatMap { observation in
                    observation.availableJointNames.compactMap { name in
                        guard let point = try? observation.recognizedPoint(name) else { return nil }
                        let position = (try? observation.cameraRelativePosition(name))?.columns.3 ?? point.localPosition.columns.3
                        return FlowVisionPoint3D(
                            name: String(describing: name),
                            x: Double(position.x),
                            y: Double(position.y),
                            z: Double(position.z),
                            )
                    }
                }
            }
        }

        if modules.contains(.saliency) {
            let attentionRequest = VNGenerateAttentionBasedSaliencyImageRequest()
            try handler.perform([attentionRequest])
            result.attentionRegions = (attentionRequest.results?.first?.salientObjects ?? []).map { Self.rect($0.boundingBox) }

            let objectnessRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
            try handler.perform([objectnessRequest])
            result.objectnessRegions = (objectnessRequest.results?.first?.salientObjects ?? []).map { Self.rect($0.boundingBox) }
        }

        if modules.contains(.aesthetics) {
            if #available(iOS 18.0, *) {
                let aestheticsRequest = VNCalculateImageAestheticsScoresRequest()
                try handler.perform([aestheticsRequest])
                result.aestheticsScore = aestheticsRequest.results?.first.map { Double($0.overallScore) }
            }
        }

        return result
    }

    func analyzeVideo(at url: URL, framesPerSecond: Double = 1, maximumFrames: Int = 180, modules: Set<FlowVisionAnalysisModule> = FlowVisionAnalysisModule.all) async throws -> FlowVisionVideoReport {
        guard framesPerSecond.isFinite, (0.1...5).contains(framesPerSecond), (1...180).contains(maximumFrames) else {
            throw FlowVisionEngineError.invalidVideo
        }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { throw FlowVisionEngineError.invalidVideo }
        let frameCount = min(maximumFrames, max(1, Int(ceil(seconds * framesPerSecond))))
        let sampleInterval = seconds / Double(frameCount)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        var frames: [FlowVisionVideoFrameResult] = []
        frames.reserveCapacity(frameCount)

        for index in 0..<frameCount {
            try Task.checkCancellation()
            let time = min(Double(index) * sampleInterval, max(seconds - 0.001, 0))
            let cgImage = try generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 600), actualTime: nil)
            let frame = UIImage(cgImage: cgImage)
            let analysis = try analyzeImage(frame, modules: modules)
            frames.append(FlowVisionVideoFrameResult(frameIndex: index, timeSeconds: time, analysis: analysis))
        }
        guard !frames.isEmpty else { throw FlowVisionEngineError.noFrames }
        return FlowVisionVideoReport(
            sourceName: url.lastPathComponent,
            durationSeconds: seconds,
            samplingRate: Double(frameCount) / seconds,
            frames: frames
        )
    }

    func compareVisualSimilarity(_ first: UIImage, _ second: UIImage) throws -> Float {
        guard let firstImage = first.cgImage, let secondImage = second.cgImage else {
            throw FlowVisionEngineError.unsupportedImage
        }
        let firstRequest = VNGenerateImageFeaturePrintRequest()
        let secondRequest = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: firstImage).perform([firstRequest])
        try VNImageRequestHandler(cgImage: secondImage).perform([secondRequest])
        guard let firstPrint = firstRequest.results?.first, let secondPrint = secondRequest.results?.first else {
            throw FlowVisionEngineError.outputGenerationFailed
        }
        var distance: Float = 0
        try firstPrint.computeDistance(&distance, to: secondPrint)
        return distance
    }

    func generateOpticalFlow(from source: CGImage, to target: CGImage) throws -> CVPixelBuffer {
        guard source.width == target.width, source.height == target.height else {
            throw FlowVisionEngineError.unsupportedImage
        }
        let request = VNGenerateOpticalFlowRequest(targetedCGImage: target, options: [:])
        request.computationAccuracy = .medium
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
        try VNImageRequestHandler(cgImage: source).perform([request])
        guard let observation = request.results?.first else {
            throw FlowVisionEngineError.outputGenerationFailed
        }
        return observation.pixelBuffer
    }


    private static func faceLandmarks(_ observation: VNFaceObservation) -> [FlowVisionFaceLandmark] {
        guard let landmarks = observation.landmarks else { return [] }
        let regions: [(String, VNFaceLandmarkRegion2D?)] = [
            ("faceContour", landmarks.faceContour),
            ("leftEye", landmarks.leftEye),
            ("rightEye", landmarks.rightEye),
            ("leftEyebrow", landmarks.leftEyebrow),
            ("rightEyebrow", landmarks.rightEyebrow),
            ("nose", landmarks.nose),
            ("noseCrest", landmarks.noseCrest),
            ("medianLine", landmarks.medianLine),
            ("outerLips", landmarks.outerLips),
            ("innerLips", landmarks.innerLips),
            ("leftPupil", landmarks.leftPupil),
            ("rightPupil", landmarks.rightPupil)
        ]
        return regions.compactMap { name, region in
            guard let region else { return nil }
            let points = region.normalizedPoints.enumerated().map { index, point in
                FlowVisionPoint(
                    name: "\(name)-\(index)",
                    x: Double(observation.boundingBox.minX + point.x * observation.boundingBox.width),
                    y: Double(observation.boundingBox.minY + point.y * observation.boundingBox.height),
                    confidence: Double(observation.confidence)
                )
            }
            return FlowVisionFaceLandmark(name: name, points: points)
        }
    }

    private static func contourModels(_ contour: VNContour, startingAt index: Int) -> [FlowVisionContour] {
        let points = contour.normalizedPoints.enumerated().map { pointIndex, point in
            FlowVisionPoint(
                name: "contour-\(index)-\(pointIndex)",
                x: Double(point.x),
                y: Double(point.y),
                confidence: 1
            )
        }
        let current = FlowVisionContour(id: index, points: points, childCount: contour.childContourCount)
        let children = contour.childContours.enumerated().flatMap { childIndex, child in
            contourModels(child, startingAt: index * 1_000 + childIndex + 1)
        }
        return [current] + children
    }
    private static func rect(_ rect: CGRect) -> FlowVisionRect {
        FlowVisionRect(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.width), height: Double(rect.height))
    }

    private static func points(_ observation: VNRecognizedPointsObservation) -> [FlowVisionPoint] {
        let recognized = (try? observation.recognizedPoints(forGroupKey: .all)) ?? [:]
        return recognized.map { key, point in
            FlowVisionPoint(name: String(describing: key), x: Double(point.location.x), y: Double(point.location.y), confidence: Double(point.confidence))
        }.filter { $0.confidence > 0.05 }.sorted { $0.name < $1.name }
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
        case .up: return .up
        @unknown default: return .up
        }
    }
}
