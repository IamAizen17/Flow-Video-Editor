import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import Vision

enum FlowVisionVideoExportError: LocalizedError {
    case missingVideoTrack
    case unsupportedAlphaCodec
    case unsupportedAudioPassthrough
    case audioAppend(String)
    case readerSetup(String)
    case writerSetup(String)
    case frameProcessing
    case outputBuffer
    case noFrames
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack: return "The selected file does not contain a video track."
        case .unsupportedAlphaCodec: return "This device cannot encode transparent HEVC video."
        case .unsupportedAudioPassthrough: return "The source audio format cannot be preserved in this transparent export. The original video is unchanged."
        case .audioAppend(let reason): return "FLOW could not preserve the source audio: \(reason)"
        case .readerSetup(let reason): return "Could not read the source video: \(reason)"
        case .writerSetup(let reason): return "Could not prepare the transparent video export: \(reason)"
        case .frameProcessing: return "Apple Vision could not create a person mask for a video frame."
        case .outputBuffer: return "FLOW could not allocate a transparent output frame."
        case .noFrames: return "The source video did not contain readable frames."
        case .writerFailed(let reason): return "The transparent video export failed: \(reason)"
        }
    }
}

/// Exports a QuickTime movie using HEVC with alpha and copies the source audio track when passthrough is supported.
actor FlowVisionVideoCutoutExporter {
    private let context = CIContext(options: [.cacheIntermediates: false])

    func exportPersonCutout(
        from sourceURL: URL,
        to outputURL: URL,
        quality: VNGeneratePersonSegmentationRequest.QualityLevel = .balanced,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw FlowVisionVideoExportError.missingVideoTrack }
        let duration = try await asset.load(.duration)
        let durationSeconds = max(CMTimeGetSeconds(duration), 0.001)
        let naturalSize = try await track.load(.naturalSize)
        let width = max(Int(abs(naturalSize.width)), 2)
        let height = max(Int(abs(naturalSize.height)), 2)

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw FlowVisionVideoExportError.readerSetup(error.localizedDescription)
        }
        let readerOutput = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else {
            throw FlowVisionVideoExportError.readerSetup("The video track output could not be attached.")
        }
        reader.add(readerOutput)

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioWriterInput: AVAssetWriterInput?
        if let audioTrack = audioTracks.first {
            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else {
                throw FlowVisionVideoExportError.unsupportedAudioPassthrough
            }
            reader.add(output)
            let descriptions = try await audioTrack.load(.formatDescriptions)
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: nil,
                sourceFormatHint: descriptions.first
            )
            input.expectsMediaDataInRealTime = false
            audioReaderOutput = output
            audioWriterInput = input
        }

        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: outputURL)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            throw FlowVisionVideoExportError.writerSetup(error.localizedDescription)
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevcWithAlpha,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(width * height * 4, 4_000_000)
            ]
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw FlowVisionVideoExportError.unsupportedAlphaCodec
        }
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        writerInput.expectsMediaDataInRealTime = false
        writerInput.transform = try await track.load(.preferredTransform)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
        )
        guard writer.canAdd(writerInput) else {
            throw FlowVisionVideoExportError.writerSetup("The HEVC video input could not be attached.")
        }
        writer.add(writerInput)
        if let audioWriterInput {
            guard writer.canAdd(audioWriterInput) else {
                throw FlowVisionVideoExportError.unsupportedAudioPassthrough
            }
            writer.add(audioWriterInput)
        }

        guard reader.startReading() else {
            throw FlowVisionVideoExportError.readerSetup(reader.error?.localizedDescription ?? "Reader refused to start.")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            try? FileManager.default.removeItem(at: outputURL)
            throw FlowVisionVideoExportError.writerSetup(writer.error?.localizedDescription ?? "Writer refused to start.")
        }
        writer.startSession(atSourceTime: .zero)

        var frameCount = 0
        do {
            while let sample = readerOutput.copyNextSampleBuffer() {
                try Task.checkCancellation()
                while !writerInput.isReadyForMoreMediaData {
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
                guard let sourceBuffer = CMSampleBufferGetImageBuffer(sample) else {
                    throw FlowVisionVideoExportError.frameProcessing
                }
                let request = VNGeneratePersonSegmentationRequest()
                request.qualityLevel = quality
                request.outputPixelFormat = kCVPixelFormatType_OneComponent8
                try VNImageRequestHandler(cvPixelBuffer: sourceBuffer, orientation: .up, options: [:]).perform([request])
                guard let observation = request.results?.first else {
                    throw FlowVisionVideoExportError.frameProcessing
                }

                let source = CIImage(cvPixelBuffer: sourceBuffer)
                let maskSource = CIImage(cvPixelBuffer: observation.pixelBuffer)
                let mask = maskSource.transformed(by: CGAffineTransform(
                    scaleX: source.extent.width / maskSource.extent.width,
                    y: source.extent.height / maskSource.extent.height
                )).cropped(to: source.extent)
                let blend = CIFilter.blendWithMask()
                blend.inputImage = source
                blend.backgroundImage = CIImage(color: .clear).cropped(to: source.extent)
                blend.maskImage = mask
                guard let output = blend.outputImage,
                      let pool = adaptor.pixelBufferPool else {
                    throw FlowVisionVideoExportError.outputBuffer
                }
                var destinationBuffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &destinationBuffer) == kCVReturnSuccess,
                      let destinationBuffer else {
                    throw FlowVisionVideoExportError.outputBuffer
                }
                context.render(output, to: destinationBuffer, bounds: source.extent, colorSpace: CGColorSpaceCreateDeviceRGB())
                let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
                guard adaptor.append(destinationBuffer, withPresentationTime: timestamp) else {
                    throw FlowVisionVideoExportError.writerFailed(writer.error?.localizedDescription ?? "The encoder rejected a frame.")
                }
                frameCount += 1
                progress(min(max(CMTimeGetSeconds(timestamp) / durationSeconds, 0), 1))
            }
            try Task.checkCancellation()
            guard frameCount > 0 else { throw FlowVisionVideoExportError.noFrames }
            if reader.status == .failed {
                throw FlowVisionVideoExportError.readerSetup(reader.error?.localizedDescription ?? "Frame reading failed.")
            }
            writerInput.markAsFinished()
            if let audioReaderOutput, let audioWriterInput {
                while let audioSample = audioReaderOutput.copyNextSampleBuffer() {
                    try Task.checkCancellation()
                    while !audioWriterInput.isReadyForMoreMediaData {
                        try Task.checkCancellation()
                        try await Task.sleep(nanoseconds: 1_000_000)
                    }
                    guard audioWriterInput.append(audioSample) else {
                        throw FlowVisionVideoExportError.audioAppend(writer.error?.localizedDescription ?? "The audio encoder rejected a sample.")
                    }
                }
                audioWriterInput.markAsFinished()
                if reader.status == .failed {
                    throw FlowVisionVideoExportError.readerSetup(reader.error?.localizedDescription ?? "Audio reading failed.")
                }
            }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                writer.finishWriting { continuation.resume() }
            }
            guard writer.status == .completed else {
                throw FlowVisionVideoExportError.writerFailed(writer.error?.localizedDescription ?? "The encoder did not complete.")
            }
            progress(1)
            return outputURL
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }
}
