import AVFoundation
import Combine
import CoreGraphics
import CoreVideo
import Foundation
import UIKit
import os

struct CompositionExportSettings: Codable, Equatable {
    let width: Int
    let height: Int
    let frameRate: Int
    let averageBitRate: Int

    static func recommended(for composition: TimelineComposition) -> CompositionExportSettings {
        let width = max(composition.width - composition.width % 2, 2)
        let height = max(composition.height - composition.height % 2, 2)
        let pixels = width * height
        let bitrate: Int
        if pixels >= 3840 * 2160 {
            bitrate = 45_000_000
        } else if pixels >= 2560 * 1440 {
            bitrate = 25_000_000
        } else if pixels >= 1920 * 1080 {
            bitrate = 12_000_000
        } else if pixels >= 1280 * 720 {
            bitrate = 6_000_000
        } else {
            bitrate = 3_000_000
        }
        return CompositionExportSettings(
            width: width,
            height: height,
            frameRate: TimelineTimebase.normalizedFrameRate(composition.frameRate),
            averageBitRate: bitrate
        )
    }

    var isValid: Bool {
        width >= 2 &&
        height >= 2 &&
        width.isMultiple(of: 2) &&
        height.isMultiple(of: 2) &&
        (1...120).contains(frameRate) &&
        averageBitRate >= 100_000
    }
}

enum CompositionExportError: LocalizedError {
    case invalidSettings
    case invalidOutputURL
    case writerSetupFailed(String)
    case frameRenderFailed(Int)
    case pixelBufferAllocationFailed
    case writerAppendFailed(String)
    case exportCancelled
    case backgroundTimeExpired

    var errorDescription: String? {
        switch self {
        case .invalidSettings:
            return "The render dimensions, frame rate or bitrate are invalid."
        case .invalidOutputURL:
            return "The render destination must be an MP4 file."
        case .writerSetupFailed(let reason):
            return "Could not initialize the video encoder: \(reason)"
        case .frameRenderFailed(let frame):
            return "The composition renderer could not produce frame \(frame)."
        case .pixelBufferAllocationFailed:
            return "Could not allocate a video frame buffer."
        case .writerAppendFailed(let reason):
            return "The video encoder rejected a frame: \(reason)"
        case .exportCancelled:
            return "The render was cancelled."
        case .backgroundTimeExpired:
            return "iOS ended the background execution window. The render was returned to the queue for retry."
        }
    }
}

enum CompositionPixelBufferConverter {
    static func draw(_ image: CGImage, into pixelBuffer: CVPixelBuffer) throws {
        guard CVPixelBufferLockBaseAddress(pixelBuffer, []) == kCVReturnSuccess,
              let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw CompositionExportError.pixelBufferAllocationFailed
        }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                space: colorSpace,
                bitmapInfo: bitmapInfo
              ) else {
            throw CompositionExportError.pixelBufferAllocationFailed
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

@MainActor
final class CompositionExportService: ObservableObject {
    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "RenderPerformance"
    )
    private let compositor = TimelineFrameCompositor()
    private var activeWriter: AVAssetWriter?
    private var activeAudioExportSession: AVAssetExportSession?
    private var cancellationRequested = false
    private var backgroundTaskExpired = false
    private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
    @Published private(set) var isExporting = false
    @Published private(set) var progress: Double = 0

    init() {
        compositor.updateMemoryBudget(metalPoolBytes: 16 * 1_024 * 1_024)
    }

    func cancel() {
        cancellationRequested = true
        activeWriter?.cancelWriting()
        activeAudioExportSession?.cancelExport()
        compositor.cancelActiveRender()
    }

    func export(
        project: EditorProject,
        compositionID: UUID,
        repository: ProjectRepository,
        outputURL: URL,
        settings: CompositionExportSettings? = nil,
        onProgress: (@MainActor (Double) -> Void)? = nil,
        framePacingNanoseconds: UInt64 = 0
    ) async throws -> URL {
        guard !isExporting else {
            throw CompositionExportError.writerSetupFailed("Another export is already running.")
        }
        guard outputURL.pathExtension.lowercased() == "mp4" else {
            throw CompositionExportError.invalidOutputURL
        }
        guard let composition = project.compositions.first(where: { $0.id == compositionID }) else {
            throw CompositionExportError.writerSetupFailed("The selected composition no longer exists.")
        }
        let exportSettings = settings ?? .recommended(for: composition)
        let exportDurationFrames = TimelineEngine.timelineDurationFrames(for: composition)
        guard exportSettings.isValid,
              exportDurationFrames > 0,
              composition.frameRate > 0 else {
            throw CompositionExportError.invalidSettings
        }
        let sourceAspect = CGFloat(composition.width) / CGFloat(composition.height)
        let outputAspect = CGFloat(exportSettings.width) / CGFloat(exportSettings.height)
        guard abs(sourceAspect - outputAspect) < 0.01 else {
            throw CompositionExportError.invalidSettings
        }

        let memoryMonitor = MemoryPressureMonitor.shared
        let exportCache = PreviewFrameCache()
        let exportPreviewBudget = 8 * 1_024 * 1_024
        let exportMetalBudget = 16 * 1_024 * 1_024
        let exportCompositor = compositor
        exportCache.updateMemoryBudget(bytes: exportPreviewBudget)
        let exportRegistration = memoryMonitor.register(MemoryPressureParticipant(
            applyBudgets: { budgets in
                exportCache.updateMemoryBudget(bytes: min(exportPreviewBudget, budgets.previewFrameBytes))
                exportCompositor.updateMemoryBudget(metalPoolBytes: min(exportMetalBudget, budgets.metalTextureBytes))
            },
            handleWarning: {
                exportCache.trimMemory(to: min(exportPreviewBudget, memoryMonitor.currentBudgets.previewFrameBytes))
                exportCompositor.reduceForMemoryPressure(metalPoolBytes: min(exportMetalBudget, memoryMonitor.currentBudgets.metalTextureBytes))
            },
            handleCritical: { [weak self] in
                self?.cancel()
                exportCache.clearMemory()
                exportCompositor.releaseResources()
            },
            prepareForExport: {},
            restoreAfterExport: {
                exportCache.updateMemoryBudget(bytes: min(exportPreviewBudget, memoryMonitor.currentBudgets.previewFrameBytes))
                exportCompositor.updateMemoryBudget(metalPoolBytes: min(exportMetalBudget, memoryMonitor.currentBudgets.metalTextureBytes))
            },
            purgePreviewCaches: { [weak self] in
                self?.cancel()
                exportCache.clearMemory()
                exportCompositor.releaseResources()
            },
            purgeAllCaches: { [weak self] in
                self?.cancel()
                await exportCache.clearAll()
                exportCompositor.releaseResources()
            },
            cacheUsage: {
                MemoryCacheUsage(
                    previewFrameBytes: exportCache.memoryCostBytes,
                    decodedFrameBytes: 0,
                    metalTextureBytes: exportCompositor.pooledMetalTextureBytes
                )
            }
        ))
        let memoryRegistrationIDs = memoryMonitor.prepareForExport()
        isExporting = true
        cancellationRequested = false
        backgroundTaskExpired = false
        progress = 0
        backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask(withName: "FlowCompositionExport") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.backgroundTaskExpired = true
                self.cancel()
            }
        }
        defer {
            if backgroundTaskIdentifier != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
                backgroundTaskIdentifier = .invalid
            }
            memoryMonitor.restoreAfterExport(memoryRegistrationIDs)
            memoryMonitor.unregister(exportRegistration)
            exportCache.clearMemory()
            exportCompositor.releaseResources()
            isExporting = false
            activeWriter = nil
            activeAudioExportSession = nil
            cancellationRequested = false
            backgroundTaskExpired = false
        }

        let hasAudioSegments = await Task.detached(priority: .utility) {
            !TimelineAudioScheduler.segments(in: composition, project: project).isEmpty
        }.value
        let videoProgressWeight = hasAudioSegments ? 0.9 : 1.0
        let frameDuration = Double(exportDurationFrames) / Double(composition.frameRate)
        let frameCount = max(Int(ceil(frameDuration * Double(exportSettings.frameRate))), 1)
        let outputSize = CGSize(width: exportSettings.width, height: exportSettings.height)
        let renderScale = min(
            outputSize.width / CGFloat(composition.width),
            outputSize.height / CGFloat(composition.height)
        )

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        } catch {
            throw CompositionExportError.writerSetupFailed(error.localizedDescription)
        }
        activeWriter = writer

        let compressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: exportSettings.averageBitRate,
            AVVideoExpectedSourceFrameRateKey: exportSettings.frameRate,
            AVVideoMaxKeyFrameIntervalKey: exportSettings.frameRate * 2,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: exportSettings.width,
            AVVideoHeightKey: exportSettings.height,
            AVVideoCompressionPropertiesKey: compressionProperties,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        let pixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: exportSettings.width,
            kCVPixelBufferHeightKey as String: exportSettings.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttributes
        )
        guard writer.canAdd(videoInput) else {
            throw CompositionExportError.writerSetupFailed("The writer cannot add its video input.")
        }
        writer.add(videoInput)
        guard writer.startWriting() else {
            throw CompositionExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Unknown writer error.")
        }
        writer.startSession(atSourceTime: .zero)

        do {
            for outputFrame in 0..<frameCount {
                try checkCancellation()

                let outputTime = Double(outputFrame) / Double(exportSettings.frameRate)
                let compositionFrame = min(
                    TimelineTimebase.frame(for: outputTime, frameRate: composition.frameRate),
                    exportDurationFrames - 1
                )
                let renderStart = DispatchTime.now().uptimeNanoseconds
                guard let rendered = await compositor.renderPreviewCIImage(
                    composition: composition,
                    project: project,
                    repository: repository,
                    cache: exportCache,
                    frame: compositionFrame,
                    depth: 0,
                    outputSize: outputSize,
                    renderScaleOverride: renderScale,
                    usePrecompositionCache: false,
                    isRealTimePlayback: false,
                    textureQuality: .final,
                    usePreviewProxies: false
                ), let renderedBuffer = await compositor.previewPixelBuffer(from: rendered) else {
                    try checkCancellation()
                    throw CompositionExportError.frameRenderFailed(outputFrame)
                }
                let renderDuration = Double(DispatchTime.now().uptimeNanoseconds - renderStart) / 1_000_000
                os_signpost(.event, log: Self.performanceLog, name: "ExportFrameRendered",
                            "frame=%d duration_ms=%.3f", outputFrame, renderDuration)

                try await waitUntilReady(videoInput, writer: writer)
                try checkCancellation()
                let appendStart = DispatchTime.now().uptimeNanoseconds
                let pixelBuffer = renderedBuffer.pixelBuffer
                let presentationTime = CMTime(value: Int64(outputFrame), timescale: Int32(exportSettings.frameRate))
                guard adaptor.append(pixelBuffer, withPresentationTime: presentationTime) else {
                    throw CompositionExportError.writerAppendFailed(writer.error?.localizedDescription ?? "Unknown append error.")
                }
                let appendDuration = Double(DispatchTime.now().uptimeNanoseconds - appendStart) / 1_000_000
                os_signpost(.event, log: Self.performanceLog, name: "ExportFrameAppended",
                            "frame=%d duration_ms=%.3f", outputFrame, appendDuration)

                progress = Double(outputFrame + 1) / Double(frameCount) * videoProgressWeight
                onProgress?(progress)
                if framePacingNanoseconds > 0 {
                    try await Task.sleep(nanoseconds: framePacingNanoseconds)
                } else {
                    await Task.yield()
                }
            }

            videoInput.markAsFinished()
            await withCheckedContinuation { continuation in
                writer.finishWriting {
                    continuation.resume()
                }
            }
            guard writer.status == .completed else {
                throw CompositionExportError.writerSetupFailed(writer.error?.localizedDescription ?? "The writer did not complete.")
            }
            if hasAudioSegments {
                try checkCancellation()
                try await muxTimelineAudio(
                    project: project,
                    composition: composition,
                    repository: repository,
                    videoURL: outputURL,
                    onProgress: onProgress
                )
            }
            progress = 1
            onProgress?(progress)
            return outputURL
        } catch {
            writer.cancelWriting()
            compositor.cancelActiveRender()
            try? FileManager.default.removeItem(at: outputURL)
            if backgroundTaskExpired {
                throw CompositionExportError.backgroundTimeExpired
            }
            if cancellationRequested || Task.isCancelled {
                throw CompositionExportError.exportCancelled
            }
            throw error
        }
    }

    private func muxTimelineAudio(
        project: EditorProject,
        composition: TimelineComposition,
        repository: ProjectRepository,
        videoURL: URL,
        onProgress: (@MainActor (Double) -> Void)?
    ) async throws {
        let mixer = TimelineAudioMixer()
        guard let audioComposition = try await mixer.makeAudioComposition(
            project: project,
            composition: composition,
            repository: repository
        ) else { return }
        try checkCancellation()

        let directory = videoURL.deletingLastPathComponent()
        let token = UUID().uuidString
        let mixedAudioURL = directory.appendingPathComponent("Flow-Audio-\(token).m4a")
        let muxedVideoURL = directory.appendingPathComponent("Flow-Muxed-\(token).mp4")
        defer {
            try? FileManager.default.removeItem(at: mixedAudioURL)
            try? FileManager.default.removeItem(at: muxedVideoURL)
        }

        guard let audioExport = AVAssetExportSession(asset: audioComposition.asset, presetName: AVAssetExportPresetAppleM4A),
              audioExport.supportedFileTypes.contains(.m4a) else {
            throw CompositionExportError.writerSetupFailed("The audio mixer could not prepare an M4A export.")
        }
        audioExport.outputURL = mixedAudioURL
        audioExport.outputFileType = .m4a
        audioExport.audioMix = audioComposition.audioMix
        activeAudioExportSession = audioExport
        try await runAudioExport(audioExport, progressRange: 0.9...0.95, onProgress: onProgress)
        activeAudioExportSession = nil
        try checkCancellation()

        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: mixedAudioURL)
        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        guard let sourceVideoTrack = videoTracks.first, !audioTracks.isEmpty else { return }

        let mergedAsset = AVMutableComposition()
        guard let destinationVideoTrack = mergedAsset.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw CompositionExportError.writerSetupFailed("The muxer could not allocate a video track.")
        }
        try destinationVideoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: videoDuration),
            of: sourceVideoTrack,
            at: .zero
        )
        let mixedAudioDuration = CMTimeMinimum(videoDuration, audioDuration)
        for sourceAudioTrack in audioTracks {
            guard let destinationAudioTrack = mergedAsset.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw CompositionExportError.writerSetupFailed("The muxer could not allocate an audio track.")
            }
            try destinationAudioTrack.insertTimeRange(
                CMTimeRange(start: .zero, duration: mixedAudioDuration),
                of: sourceAudioTrack,
                at: .zero
            )
        }

        guard let muxSession = AVAssetExportSession(asset: mergedAsset, presetName: AVAssetExportPresetPassthrough),
              muxSession.supportedFileTypes.contains(.mp4) else {
            throw CompositionExportError.writerSetupFailed("The muxer cannot create an MP4 containing the mixed audio.")
        }
        muxSession.outputURL = muxedVideoURL
        muxSession.outputFileType = .mp4
        activeAudioExportSession = muxSession
        try await runAudioExport(muxSession, progressRange: 0.95...1.0, onProgress: onProgress)
        activeAudioExportSession = nil
        try checkCancellation()

        let backupURL = directory.appendingPathComponent("Flow-VideoOnly-\(token).mp4")
        try FileManager.default.moveItem(at: videoURL, to: backupURL)
        do {
            try FileManager.default.moveItem(at: muxedVideoURL, to: videoURL)
            try? FileManager.default.removeItem(at: backupURL)
        } catch {
            try? FileManager.default.moveItem(at: backupURL, to: videoURL)
            throw error
        }
    }

    private func runAudioExport(
        _ session: AVAssetExportSession,
        progressRange: ClosedRange<Double>,
        onProgress: (@MainActor (Double) -> Void)?
    ) async throws {
        let sessionBox = AssetExportSessionBox(session)
        let progressTask = Task { @MainActor [weak self] in
            while session.status == .unknown || session.status == .waiting || session.status == .exporting {
                let fraction = min(max(Double(session.progress), 0), 1)
                let value = progressRange.lowerBound
                    + fraction * (progressRange.upperBound - progressRange.lowerBound)
                self?.progress = value
                onProgress?(value)
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { progressTask.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                sessionBox.session.exportAsynchronously {
                    let exportSession = sessionBox.session
                    switch exportSession.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: CompositionExportError.exportCancelled)
                    case .failed:
                        continuation.resume(throwing: CompositionExportError.writerSetupFailed(
                            exportSession.error?.localizedDescription ?? "The audio export failed."
                        ))
                    default:
                        continuation.resume(throwing: CompositionExportError.writerSetupFailed(
                            exportSession.error?.localizedDescription ?? "The audio export ended unexpectedly."
                        ))
                    }
                }
            }
        } onCancel: {
            sessionBox.cancel()
        }
        progress = progressRange.upperBound
        onProgress?(progress)
    }

    private func checkCancellation() throws {
        if cancellationRequested || Task.isCancelled {
            throw CompositionExportError.exportCancelled
        }
    }

    private func waitUntilReady(_ input: AVAssetWriterInput, writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            try checkCancellation()
            if writer.status == .failed {
                throw CompositionExportError.writerAppendFailed(writer.error?.localizedDescription ?? "The writer failed.")
            }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    private func makePixelBuffer(
        from image: CGImage,
        adaptor: AVAssetWriterInputPixelBufferAdaptor
    ) throws -> CVPixelBuffer {
        guard let pool = adaptor.pixelBufferPool else {
            throw CompositionExportError.pixelBufferAllocationFailed
        }
        var optionalBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &optionalBuffer)
        guard status == kCVReturnSuccess, let pixelBuffer = optionalBuffer else {
            throw CompositionExportError.pixelBufferAllocationFailed
        }
        try CompositionPixelBufferConverter.draw(image, into: pixelBuffer)
        return pixelBuffer
    }
}
