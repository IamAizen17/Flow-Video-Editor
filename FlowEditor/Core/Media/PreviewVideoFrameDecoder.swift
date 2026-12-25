import AVFoundation
import CoreImage
import CoreVideo
import Foundation
import UIKit

struct PreviewDecodedFrame: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let preferredTransform: CGAffineTransform
}

private final class PreviewDecodedFrameBox: NSObject {
    let pixelBuffer: CVPixelBuffer
    let preferredTransform: CGAffineTransform

    init(pixelBuffer: CVPixelBuffer, preferredTransform: CGAffineTransform) {
        self.pixelBuffer = pixelBuffer
        self.preferredTransform = preferredTransform
    }
}

struct PreviewDecodedFrameRing<Value> {
    private let maximumFrameCount: Int
    private var maximumByteCount: Int
    private var frames: [String: Value] = [:]
    private var frameCosts: [String: Int] = [:]
    private let accessOrder = PreviewLRUList<String>()
    private var totalCost = 0

    var count: Int { frames.count }
    var memoryCostBytes: Int { totalCost }

    init(maximumFrameCount: Int, maximumByteCount: Int) {
        self.maximumFrameCount = max(maximumFrameCount, 1)
        self.maximumByteCount = max(maximumByteCount, 1)
    }

    mutating func frame(forKey key: String) -> Value? {
        guard let frame = frames[key] else { return nil }
        accessOrder.touch(key)
        return frame
    }

    mutating func insert(_ frame: Value, forKey key: String, cost: Int) {
        let boundedCost = max(cost, 1)
        guard boundedCost <= maximumByteCount else { return }

        if let previousCost = frameCosts.removeValue(forKey: key) {
            totalCost = max(totalCost - previousCost, 0)
        }
        frames[key] = frame
        frameCosts[key] = boundedCost
        accessOrder.touch(key)
        totalCost += boundedCost

        trim(to: maximumByteCount)
    }

    mutating func trim(to bytes: Int) {
        maximumByteCount = max(bytes, 0)
        while (frames.count > maximumFrameCount || totalCost > maximumByteCount),
              let oldestKey = accessOrder.removeLeastRecent() {
            frames.removeValue(forKey: oldestKey)
            if let removedCost = frameCosts.removeValue(forKey: oldestKey) {
                totalCost = max(totalCost - removedCost, 0)
            }
        }
    }

    mutating func removeAll() {
        frames.removeAll(keepingCapacity: false)
        frameCosts.removeAll(keepingCapacity: false)
        accessOrder.removeAll()
        totalCost = 0
    }
}

actor PreviewVideoFrameDecoder {
    private final class ReaderSession {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput
        let preferredTransform: CGAffineTransform
        let sourceStartTime: CMTime
        let frameDuration: CMTime
        var nextFrame: Int

        init(
            reader: AVAssetReader,
            output: AVAssetReaderTrackOutput,
            preferredTransform: CGAffineTransform,
            sourceStartTime: CMTime,
            frameDuration: CMTime,
            nextFrame: Int
        ) {
            self.reader = reader
            self.output = output
            self.preferredTransform = preferredTransform
            self.sourceStartTime = sourceStartTime
            self.frameDuration = frameDuration
            self.nextFrame = nextFrame
        }
    }

    private var sessions: [String: ReaderSession] = [:]
    private var accessOrder: [String] = []
    private var transformedGenerators: [String: AVAssetImageGenerator] = [:]
    private var transformedGeneratorAccessOrder: [String] = []
    private var sourceStartTimes: [String: CMTime] = [:]
    private var frameDurations: [String: CMTime] = [:]
    private var busySourceKeys: Set<String> = []
    private var sourceWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private let maximumSequentialFrameGap = 75
    private let maximumSessionCount: Int
    private let maximumConcurrentDecodeCount: Int
    private var activeDecodeCount = 0
    private var decodeWaiters: [CheckedContinuation<Void, Never>] = []
    private let maximumDecodedFrameCount: Int
    private let maximumDecodedFrameBytes: Int
    private var decodedFrameRing: PreviewDecodedFrameRing<PreviewDecodedFrameBox>
    private(set) var decodedFrameCacheHitCount = 0
    private let context = TimelineFrameCompositor.previewPixelBufferContext

    init() {
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        maximumSessionCount = lowMemoryDevice ? 3 : 4
        maximumConcurrentDecodeCount = lowMemoryDevice ? 2 : 3
        maximumDecodedFrameCount = lowMemoryDevice ? 24 : 48
        maximumDecodedFrameBytes = lowMemoryDevice ? 64 * 1_024 * 1_024 : 128 * 1_024 * 1_024
        decodedFrameRing = PreviewDecodedFrameRing(
            maximumFrameCount: maximumDecodedFrameCount,
            maximumByteCount: maximumDecodedFrameBytes
        )
        _ = lowMemoryDevice
    }

    nonisolated static func sourceFrameIndex(
        for presentationTime: CMTime,
        trackStartTime: CMTime,
        frameRate: Int
    ) -> Int? {
        guard frameRate > 0,
              presentationTime.isNumeric,
              trackStartTime.isNumeric else { return nil }
        let elapsed = CMTimeGetSeconds(CMTimeSubtract(presentationTime, trackStartTime))
        let frameValue = elapsed * Double(frameRate)
        guard frameValue.isFinite, frameValue >= -1, frameValue < Double(Int.max) else { return nil }
        return max(Int(frameValue.rounded()), 0)
    }

    nonisolated static func sourceFrameIndex(
        for presentationTime: CMTime,
        trackStartTime: CMTime,
        frameDuration: CMTime
    ) -> Int? {
        guard presentationTime.isNumeric, trackStartTime.isNumeric,
              frameDuration.isNumeric, CMTimeCompare(frameDuration, .zero) > 0 else { return nil }
        let elapsed = CMTimeGetSeconds(CMTimeSubtract(presentationTime, trackStartTime))
        let duration = CMTimeGetSeconds(frameDuration)
        let frameValue = elapsed / duration
        guard frameValue.isFinite, frameValue >= -1, frameValue < Double(Int.max) else { return nil }
        return max(Int(frameValue.rounded()), 0)
    }

    nonisolated static func compositionPresentationTime(
        for frame: Int,
        trackStartTime: CMTime,
        frameRate: Int
    ) -> CMTime? {
        guard frame >= 0, frameRate > 0, trackStartTime.isNumeric else { return nil }
        let frameTime = CMTime(value: Int64(frame), timescale: Int32(frameRate))
        let presentationTime = CMTimeAdd(trackStartTime, frameTime)
        return presentationTime.isNumeric ? presentationTime : nil
    }

    private func acquireSourcePermit(_ key: String) async {
        if busySourceKeys.insert(key).inserted { return }
        await withCheckedContinuation { continuation in
            sourceWaiters[key, default: []].append(continuation)
        }
    }

    private func releaseSourcePermit(_ key: String) {
        if var waiters = sourceWaiters[key], !waiters.isEmpty {
            let next = waiters.removeFirst()
            sourceWaiters[key] = waiters.isEmpty ? nil : waiters
            next.resume()
        } else {
            busySourceKeys.remove(key)
        }
    }

    func image(at url: URL, frame: Int, frameRate: Int, maximumSize: CGSize) async -> UIImage? {
        guard frame >= 0, frameRate > 0,
              maximumSize.width.isFinite, maximumSize.height.isFinite,
              maximumSize.width > 0, maximumSize.height > 0 else { return nil }
        if let decoded = await decodedFrame(at: url, frame: frame, frameRate: frameRate, maximumSize: maximumSize) {
            let box = PreviewDecodedFrameBox(
                pixelBuffer: decoded.pixelBuffer,
                preferredTransform: decoded.preferredTransform
            )
            return image(from: box, maximumSize: maximumSize)
        }
        return await imageUsingGenerator(
            url: url,
            key: decoderKey(url: url, frameRate: frameRate, maximumSize: maximumSize),
            frame: frame,
            frameRate: frameRate,
            maximumSize: maximumSize
        )
    }

    func decodedFrame(
        at url: URL,
        frame: Int,
        frameRate: Int,
        maximumSize: CGSize
    ) async -> PreviewDecodedFrame? {
        guard frame >= 0, frameRate > 0,
              maximumSize.width.isFinite, maximumSize.height.isFinite,
              maximumSize.width > 0, maximumSize.height > 0 else { return nil }

        let key = decoderKey(url: url, frameRate: frameRate, maximumSize: maximumSize)
        let cachedFrameKey = "\(key)#frame-\(frame)"
        defer { publishDecoderMetrics() }
        if let cached = decodedFrameRing.frame(forKey: cachedFrameKey) {
            decodedFrameCacheHitCount += 1
            return PreviewDecodedFrame(
                pixelBuffer: cached.pixelBuffer,
                preferredTransform: cached.preferredTransform
            )
        }

        let sourceKey = url.standardizedFileURL.path
        await acquireSourcePermit(sourceKey)
        await acquireDecodePermit()
        defer {
            releaseDecodePermit()
            releaseSourcePermit(sourceKey)
        }
        guard !Task.isCancelled else { return nil }
        if let cached = decodedFrameRing.frame(forKey: cachedFrameKey) {
            decodedFrameCacheHitCount += 1
            return PreviewDecodedFrame(
                pixelBuffer: cached.pixelBuffer,
                preferredTransform: cached.preferredTransform
            )
        }

        var session = sessions[key]
        if let current = session, current.reader.status == .reading,
           frame >= current.nextFrame,
           frame - current.nextFrame <= maximumSequentialFrameGap {
            touch(key)
        } else {
            session?.reader.cancelReading()
            sessions.removeValue(forKey: key)
            accessOrder.removeAll { $0 == key }
            session = try? await makeSession(
                url: url,
                frame: frame,
                frameRate: frameRate,
                maximumSize: maximumSize
            )
            if let session {
                sourceStartTimes[key] = session.sourceStartTime
                frameDurations[key] = session.frameDuration
                if sessions.count >= maximumSessionCount, let oldest = accessOrder.first {
                    sessions.removeValue(forKey: oldest)?.reader.cancelReading()
                    accessOrder.removeFirst()
                    if transformedGenerators[oldest] == nil {
                        sourceStartTimes.removeValue(forKey: oldest)
                        frameDurations.removeValue(forKey: oldest)
                    }
                }
                sessions[key] = session
                touch(key)
            }
        }
        guard let session else { return nil }

        var sampleResult: CMSampleBuffer?
        var decodedFrameIndex: Int?
        while sampleResult == nil {
            guard !Task.isCancelled else { return nil }
            guard session.reader.status == .reading,
                  let sample = session.output.copyNextSampleBuffer() else {
                session.reader.cancelReading()
                sessions.removeValue(forKey: key)
                accessOrder.removeAll { $0 == key }
                return nil
            }

            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sample)
            guard presentationTime.isNumeric,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sample),
                  let sampleFrameIndex = Self.sourceFrameIndex(
                    for: presentationTime,
                    trackStartTime: session.sourceStartTime,
                    frameRate: frameRate
                  ) else { continue }
            guard sampleFrameIndex >= frame else { continue }
            guard sampleFrameIndex - frame <= 1 else { break }
            sampleResult = sample
            decodedFrameIndex = sampleFrameIndex
        }

        guard let sample = sampleResult,
              let decodedFrameIndex,
              decodedFrameIndex >= frame,
              decodedFrameIndex - frame <= 1,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else {
            session.reader.cancelReading()
            sessions.removeValue(forKey: key)
            accessOrder.removeAll { $0 == key }
            return nil
        }
        session.nextFrame = frame + 1
        let box = PreviewDecodedFrameBox(
            pixelBuffer: pixelBuffer,
            preferredTransform: session.preferredTransform
        )
        decodedFrameRing.insert(
            box,
            forKey: cachedFrameKey,
            cost: max(CVPixelBufferGetDataSize(pixelBuffer), 1)
        )
        return PreviewDecodedFrame(
            pixelBuffer: pixelBuffer,
            preferredTransform: session.preferredTransform
        )
    }

    func fallbackImage(
        at url: URL,
        frame: Int,
        frameRate: Int,
        maximumSize: CGSize
    ) async -> UIImage? {
        guard frame >= 0, frameRate > 0,
              maximumSize.width.isFinite, maximumSize.height.isFinite,
              maximumSize.width > 0, maximumSize.height > 0 else { return nil }
        return await imageUsingGenerator(
            url: url,
            key: decoderKey(url: url, frameRate: frameRate, maximumSize: maximumSize),
            frame: frame,
            frameRate: frameRate,
            maximumSize: maximumSize
        )
    }

    private func decoderKey(url: URL, frameRate: Int, maximumSize: CGSize) -> String {
        let width = max(Int(maximumSize.width.rounded(.up)), 1)
        let height = max(Int(maximumSize.height.rounded(.up)), 1)
        return "\(url.standardizedFileURL.path)#\(frameRate)#\(width)x\(height)"
    }

    private func publishDecoderMetrics() {
        let count = sessions.count
        let bytes = decodedFrameRing.memoryCostBytes
        Task { @MainActor in
            PreviewPerformanceMetrics.shared.updateDecoderSessionCount(count)
            PreviewPerformanceMetrics.shared.updateDecoderRingBytes(bytes)
        }
    }

    func trimMemory(to bytes: Int) {
        let budget = max(bytes, 0)
        decodedFrameRing.trim(to: budget)

        let targetSessionCount = budget <= 2 * 1_024 * 1_024
            ? 0
            : (budget <= 8 * 1_024 * 1_024 ? 1 : maximumSessionCount)
        while sessions.count > targetSessionCount {
            guard let oldest = accessOrder.first ?? sessions.keys.first else { break }
            sessions.removeValue(forKey: oldest)?.reader.cancelReading()
            accessOrder.removeAll { $0 == oldest }
            if transformedGenerators[oldest] == nil {
                sourceStartTimes.removeValue(forKey: oldest)
                frameDurations.removeValue(forKey: oldest)
            }
        }

        if budget <= 2 * 1_024 * 1_024 {
            for generator in transformedGenerators.values {
                generator.cancelAllCGImageGeneration()
            }
            transformedGenerators.removeAll()
            transformedGeneratorAccessOrder.removeAll()
            if sessions.isEmpty {
                sourceStartTimes.removeAll()
                frameDurations.removeAll()
            }
        }
        publishDecoderMetrics()
    }

    private func acquireDecodePermit() async {
        if activeDecodeCount < maximumConcurrentDecodeCount {
            activeDecodeCount += 1
            return
        }
        await withCheckedContinuation { continuation in
            decodeWaiters.append(continuation)
        }
    }

    private func releaseDecodePermit() {
        if decodeWaiters.isEmpty {
            activeDecodeCount = max(activeDecodeCount - 1, 0)
        } else {
            decodeWaiters.removeFirst().resume()
        }
    }

    func cancelAll() {
        for session in sessions.values { session.reader.cancelReading() }
        sessions.removeAll()
        accessOrder.removeAll()
        for generator in transformedGenerators.values { generator.cancelAllCGImageGeneration() }
        transformedGenerators.removeAll()
        transformedGeneratorAccessOrder.removeAll()
        sourceStartTimes.removeAll()
        frameDurations.removeAll()
        decodedFrameRing.removeAll()
        publishDecoderMetrics()
    }

    private func image(from decodedFrame: PreviewDecodedFrameBox, maximumSize: CGSize) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let oriented = CIImage(cvPixelBuffer: decodedFrame.pixelBuffer)
            .transformed(by: decodedFrame.preferredTransform)
        let extent = oriented.extent.standardized
        guard extent.width.isFinite, extent.height.isFinite, extent.width > 0, extent.height > 0 else { return nil }
        let normalized = oriented.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let scale = min(1, min(maximumSize.width / extent.width, maximumSize.height / extent.height))
        let size = CGSize(
            width: max((extent.width * scale).rounded(.up), 1),
            height: max((extent.height * scale).rounded(.up), 1)
        )
        let bounds = CGRect(origin: .zero, size: size)
        let resized = normalized
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .cropped(to: bounds)
        guard !Task.isCancelled, let cgImage = context.createCGImage(resized, from: bounds) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private func imageUsingGenerator(
        url: URL,
        key: String,
        frame: Int,
        frameRate: Int,
        maximumSize: CGSize
    ) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let sourceStartTime: CMTime
        if let cached = sourceStartTimes[key] {
            sourceStartTime = cached
        } else {
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let timeRange = try? await track.load(.timeRange) else { return nil }
            sourceStartTime = timeRange.start
            sourceStartTimes[key] = sourceStartTime
            frameDurations[key] = CMTime(value: 1, timescale: Int32(max(frameRate, 1)))
        }

        let generator: AVAssetImageGenerator
        if let existing = transformedGenerators[key] {
            generator = existing
            generator.maximumSize = maximumSize
        } else {
            generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = maximumSize
            let frameTolerance = frameDurations[key] ?? CMTime(value: 1, timescale: Int32(max(frameRate, 1)))
            generator.requestedTimeToleranceBefore = frameTolerance
            generator.requestedTimeToleranceAfter = frameTolerance
            if transformedGenerators.count >= maximumSessionCount,
               let oldestKey = transformedGeneratorAccessOrder.first {
                transformedGenerators.removeValue(forKey: oldestKey)?.cancelAllCGImageGeneration()
                transformedGeneratorAccessOrder.removeFirst()
                if sessions[oldestKey] == nil {
                    sourceStartTimes.removeValue(forKey: oldestKey)
                }
            }
            transformedGenerators[key] = generator
        }

        let presentationTime = Self.compositionPresentationTime(
            for: frame,
            trackStartTime: sourceStartTime,
            frameRate: frameRate
        )
        guard let presentationTime else { return nil }
        guard let generated = try? await withTaskCancellationHandler(
            operation: { try await generator.image(at: presentationTime) },
            onCancel: { generator.cancelAllCGImageGeneration() }
        ), !Task.isCancelled else { return nil }

        let image = UIImage(cgImage: generated.image)
        touchTransformedGenerator(key)
        return image
    }

    private func touch(_ key: String) {
        accessOrder.removeAll { $0 == key }
        accessOrder.append(key)
    }

    private func touchTransformedGenerator(_ key: String) {
        transformedGeneratorAccessOrder.removeAll { $0 == key }
        transformedGeneratorAccessOrder.append(key)
    }

    private func makeSession(url: URL, frame: Int, frameRate: Int, maximumSize: CGSize) async throws -> ReaderSession {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !Task.isCancelled else { throw CancellationError() }
        guard let track = tracks.first else { throw PreviewVideoDecodeError.videoTrackMissing }
        let duration = try await asset.load(.duration)
        guard !Task.isCancelled else { throw CancellationError() }
        guard duration.isNumeric else { throw PreviewVideoDecodeError.invalidDuration }
        let transform = try await track.load(.preferredTransform)
        guard !Task.isCancelled else { throw CancellationError() }
        let naturalSize = try await track.load(.naturalSize)
        guard !Task.isCancelled else { throw CancellationError() }
        guard naturalSize.width > 0, naturalSize.height > 0 else { throw PreviewVideoDecodeError.invalidDimensions }

        let trackTimeRange = try await track.load(.timeRange)
        guard trackTimeRange.duration.isNumeric,
              CMTimeCompare(trackTimeRange.duration, .zero) > 0 else {
            throw PreviewVideoDecodeError.invalidDuration
        }
        let sourceStartTime = trackTimeRange.start
        let frameDuration = CMTime(value: 1, timescale: Int32(frameRate))
        guard let start = Self.compositionPresentationTime(
            for: frame,
            trackStartTime: sourceStartTime,
            frameRate: frameRate
        ) else {
            throw PreviewVideoDecodeError.invalidDuration
        }
        let remaining = CMTimeSubtract(CMTimeRangeGetEnd(trackTimeRange), start)
        guard CMTimeCompare(remaining, .zero) > 0 else { throw PreviewVideoDecodeError.invalidDuration }

        let oriented = CGRect(origin: .zero, size: naturalSize).applying(transform).standardized
        let scale = min(1, maximumSize.width / max(abs(oriented.width), 1),
                        maximumSize.height / max(abs(oriented.height), 1))
        let scaledSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            kCVPixelBufferWidthKey as String: max(Int((naturalSize.width * scale).rounded(.down)), 1),
            kCVPixelBufferHeightKey as String: max(Int((naturalSize.height * scale).rounded(.down)), 1)
        ]
        let nativeSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        ]
        let fullRangeSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ]
        let tenBitSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        ]
        let bgraSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]

        func startReader(settings: [String: Any]) throws -> ReaderSession? {
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: start, duration: remaining)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else {
                reader.cancelReading()
                return nil
            }
            reader.add(output)
            guard reader.startReading() else {
                reader.cancelReading()
                return nil
            }
            return ReaderSession(
                reader: reader,
                output: output,
                preferredTransform: transform,
                sourceStartTime: sourceStartTime,
                frameDuration: frameDuration,
                nextFrame: frame
            )
        }

        let outputFormats = [
            scaledSettings,
            nativeSettings,
            fullRangeSettings,
            tenBitSettings,
            bgraSettings
        ]
        for settings in outputFormats {
            if let session = try? startReader(settings: settings) {
                return session
            }
        }
        throw PreviewVideoDecodeError.readerStartFailed
    }
}

enum PreviewVideoDecodeError: Error {
    case videoTrackMissing, invalidDuration, invalidDimensions, outputUnavailable, readerStartFailed
}
