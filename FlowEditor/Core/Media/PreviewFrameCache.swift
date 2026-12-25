import AVFoundation
import Combine
import CoreVideo
import Foundation
import ImageIO
import UIKit
import os

enum PreviewCacheEvictionReason: String {
    case budget
    case memoryWarning
    case criticalPressure
    case export
    case manual
}

enum PreviewFrameCacheLevel: Int, Equatable {
    case disk
    case memory
}

struct PreviewFrameCacheRange: Identifiable, Equatable {
    var startFrame: Int
    var endFrame: Int
    let level: PreviewFrameCacheLevel

    var id: String { "\(level.rawValue)-\(startFrame)-\(endFrame)" }
}

@MainActor
final class PreviewFrameCache: ObservableObject {
    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "PreviewPerformance"
    )
    private static var isMainThreadForDiagnostics: Bool { Thread.isMainThread }
    @Published private(set) var cachedFrameCount = 0

    private var memory: [String: UIImage] = [:]
    private var pixelBuffers: [String: CVPixelBuffer] = [:]
    private var pixelBufferTransforms: [String: CGAffineTransform] = [:]
    private var pixelBufferCosts: [String: Int] = [:]
    private var initialMemoryCostLimit = 72 * 1_024 * 1_024
    private var memoryCosts: [String: Int] = [:]
    private let memoryAccessOrder = PreviewLRUList<String>()
    private var memoryBudgetBytes = 72 * 1_024 * 1_024
    var memoryCostBytes: Int { memoryCosts.values.reduce(0, +) + pixelBufferCosts.values.reduce(0, +) }
    private var prefetchTask: Task<Void, Never>?
    private struct DiskWriteOperation {
        let projectID: UUID
        let writeID: UUID
        let writeTask: Task<Bool, Never>
        let completionTask: Task<Void, Never>
    }
    private var diskWriteTasks: [String: DiskWriteOperation] = [:]
    private var completedDiskWriteCount = 0
    private var activeProjectID: UUID?
    private(set) var isDiskCacheEnabled = true
    private var diskCacheGeneration = UUID()
    private var memoryWarningObserver: NSObjectProtocol?
    private struct MediaFrameIndexKey: Hashable {
        let projectID: UUID
        let mediaID: UUID
    }
    private struct MediaFrameMetadata {
        let projectID: UUID
        let mediaID: UUID
        let frame: Int
        let renderSize: CGSize
    }
    private var mediaFrameKeys: [String: MediaFrameMetadata] = [:]
    private var mediaFrameKeysByMedia: [MediaFrameIndexKey: Set<String>] = [:]
    private typealias PrecompositionMetadata = (
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String
    )
    private var precompositionFrameKeys: [String: PrecompositionMetadata] = [:]
    private var precompositionFrameKeysByComposition: [PrecompositionCompositionKey: Set<String>] = [:]
    private struct PrecompositionIndexKey: Hashable {
        let projectID: UUID
        let compositionID: UUID
        let revision: Int
        let cacheVariant: String
    }
    private struct PrecompositionCompositionKey: Hashable {
        let projectID: UUID
        let compositionID: UUID
    }
    private var precompositionFrameIndex: [PrecompositionIndexKey: [Int]] = [:]
    private var precompositionDiskFrameIndex: [PrecompositionIndexKey: Set<Int>] = [:]
    private var precompositionMemoryFrameIndex: [PrecompositionIndexKey: Set<Int>] = [:]
    private var diskIndexedPrecompositionKeys: Set<PrecompositionIndexKey> = []
    private let fileManager = FileManager.default

    init() {
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        initialMemoryCostLimit = lowMemoryDevice ? 40 * 1_024 * 1_024 : 72 * 1_024 * 1_024
        memoryBudgetBytes = initialMemoryCostLimit
        memoryWarningObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.trimMemory(
                    to: max(self.memoryBudgetBytes / 3, 2 * 1_024 * 1_024),
                    reason: .memoryWarning
                )
            }
        }
    }

    deinit {
        if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
        prefetchTask?.cancel()
    }

    func configure(projectID: UUID, diskCacheEnabled: Bool = true) {
        activeProjectID = projectID
        setDiskCacheEnabled(diskCacheEnabled)
    }

    func setDiskCacheEnabled(_ enabled: Bool) {
        guard isDiskCacheEnabled != enabled else { return }
        isDiskCacheEnabled = enabled
        diskCacheGeneration = UUID()
        diskIndexedPrecompositionKeys.removeAll()
        precompositionDiskFrameIndex.removeAll()

        if !enabled {
            for pendingWrite in diskWriteTasks.values {
                pendingWrite.writeTask.cancel()
            }
            precompositionFrameIndex.removeAll()
            for (indexKey, frames) in precompositionMemoryFrameIndex {
                precompositionFrameIndex[indexKey] = Array(frames).sorted()
            }
        }
    }

    func image(projectID: UUID, mediaID: UUID, sourceFrame: Int, renderSize: CGSize = CGSize(width: 540, height: 540)) async -> UIImage? {
        let size = normalizedRenderSize(renderSize)
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size)
        if let image = memory[key] {
            touchMemoryKey(key)
            PreviewPerformanceMetrics.shared.recordCacheHit()
            return image
        }
        PreviewPerformanceMetrics.shared.recordCacheMiss()
        guard isDiskCacheEnabled,
              let url = frameURL(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size) else { return nil }
        let legacyURL = legacyFrameURL(
            projectID: projectID,
            mediaID: mediaID,
            frame: sourceFrame,
            renderSize: size
        )
        let readURL = fileManager.fileExists(atPath: url.path) ? url : (legacyURL ?? url)
        let image = await Self.decodeImage(at: readURL, priority: .userInitiated)
        guard let image else { return nil }
        if readURL != url {
            await store(
                image,
                projectID: projectID,
                mediaID: mediaID,
                frame: sourceFrame,
                renderSize: size,
                persistToDisk: true
            )
        } else {
            cacheMemory(image, forKey: key)
            setMediaFrameMetadata(
                key: key,
                projectID: projectID,
                mediaID: mediaID,
                frame: sourceFrame,
                renderSize: size
            )
        }
        return image
    }

    func cacheMediaFrame(
        _ image: UIImage,
        projectID: UUID,
        mediaID: UUID,
        frame: Int,
        renderSize: CGSize = CGSize(width: 540, height: 540),
        persistToDisk: Bool = true
    ) async {
        await store(
            image,
            projectID: projectID,
            mediaID: mediaID,
            frame: frame,
            renderSize: normalizedRenderSize(renderSize),
            persistToDisk: persistToDisk
        )
    }

    func cachedMediaFrame(
        projectID: UUID,
        mediaID: UUID,
        sourceFrame: Int,
        renderSize: CGSize = CGSize(width: 540, height: 540)
    ) -> UIImage? {
        let size = normalizedRenderSize(renderSize)
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size)
        let image = memory[key]
        if image != nil {
            touchMemoryKey(key)
            PreviewPerformanceMetrics.shared.recordCacheHit()
        } else {
            PreviewPerformanceMetrics.shared.recordCacheMiss()
        }
        return image
    }

    func cacheMediaPixelBuffer(
        _ pixelBuffer: CVPixelBuffer,
        preferredTransform: CGAffineTransform,
        projectID: UUID,
        mediaID: UUID,
        sourceFrame: Int,
        renderSize: CGSize
    ) {
        let size = normalizedRenderSize(renderSize)
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size)
        removeMemoryObject(forKey: key)
        pixelBuffers[key] = pixelBuffer
        pixelBufferTransforms[key] = preferredTransform
        pixelBufferCosts[key] = max(CVPixelBufferGetDataSize(pixelBuffer), 1)
        touchMemoryKey(key)
        setMediaFrameMetadata(
            key: key,
            projectID: projectID,
            mediaID: mediaID,
            frame: sourceFrame,
            renderSize: size
        )
        trimMemory(to: memoryBudgetBytes)
    }

    func cachedMediaPixelBuffer(
        projectID: UUID,
        mediaID: UUID,
        sourceFrame: Int,
        renderSize: CGSize
    ) -> PreviewCachedMediaPixelBuffer? {
        let size = normalizedRenderSize(renderSize)
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size)
        guard let pixelBuffer = pixelBuffers[key] else { return nil }
        touchMemoryKey(key)
        PreviewPerformanceMetrics.shared.recordCacheHit()
        return PreviewCachedMediaPixelBuffer(
            pixelBuffer: pixelBuffer,
            preferredTransform: pixelBufferTransforms[key] ?? .identity
        )
    }

    func retainMediaFrames(projectID: UUID, mediaID: UUID, keeping range: ClosedRange<Int>, pruneDisk: Bool = true) async {
        // Retention windows must not delete reusable decoded media frames.
        _ = projectID
        _ = mediaID
        _ = range
        _ = pruneDisk
    }

    func invalidateMediaFrames(projectID: UUID, mediaID: UUID) async {
        let indexKey = MediaFrameIndexKey(projectID: projectID, mediaID: mediaID)
        let staleKeys = Array(mediaFrameKeysByMedia[indexKey] ?? [])
        let pendingWrites = staleKeys.compactMap { diskWriteTasks[$0] }
        for operation in pendingWrites { operation.writeTask.cancel() }
        for operation in pendingWrites { await operation.completionTask.value }
        for key in staleKeys {
            diskWriteTasks.removeValue(forKey: key)
            removeMemoryObject(forKey: key)
            removeMediaFrameMetadata(forKey: key)
        }
        mediaFrameKeysByMedia.removeValue(forKey: indexKey)
        guard let root = cacheRoot(projectID: projectID) else { return }
        let directories = [
            root.appendingPathComponent("MediaFrames/\(mediaID.uuidString)", isDirectory: true),
            root.appendingPathComponent("MediaNV12/\(mediaID.uuidString)", isDirectory: true)
        ]
        await Task.detached(priority: .utility) {
            for directory in directories {
                try? FileManager.default.removeItem(at: directory)
            }
        }.value
    }

    func retainPrecompositionFrames(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        keeping range: ClosedRange<Int>,
        cacheVariant: String = "default",
        pruneDisk: Bool = true
    ) async {
        // Playback and scrub windows are scheduling hints, never cache invalidation.
        // Entries are removed only by explicit revision/dirty-range invalidation or budget pressure.
        _ = projectID
        _ = compositionID
        _ = revision
        _ = range
        _ = cacheVariant
        _ = pruneDisk
    }

    func cachePrecompositionFrame(
        _ image: UIImage,
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default",
        persistToDisk: Bool = true
    ) async {
        let variant = normalizedCacheVariant(cacheVariant)
        guard let directory = precompositionDirectory(projectID: projectID, compositionID: compositionID, revision: revision, cacheVariant: variant) else { return }
        let normalizedFrame = max(frame, 0)
        let url = directory.appendingPathComponent("\(normalizedFrame).jpg")
        let key = precompositionKey(projectID, compositionID, revision, normalizedFrame, variant: variant)

        // Publish to the memory cache before scheduling disk persistence. Playback must
        // never wait for JPEG encoding or filesystem latency to display a rendered frame.
        cacheMemory(image, forKey: key)
        setPrecompositionMetadata(
            key: key,
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: normalizedFrame,
            cacheVariant: variant
        )
        markPrecompositionMemoryFrame(projectID: projectID, compositionID: compositionID, revision: revision, frame: normalizedFrame, cacheVariant: variant)
        indexPrecompositionFrame(projectID: projectID, compositionID: compositionID, revision: revision, frame: normalizedFrame, cacheVariant: variant)

        guard persistToDisk, isDiskCacheEnabled else { return }
        scheduleDiskWrite(image, projectID: projectID, key: key, destinationURL: url, compressionQuality: 0.82)
    }

    func cachePrecompositionPixelBuffer(
        _ pixelBuffer: CVPixelBuffer,
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) {
        let variant = normalizedCacheVariant(cacheVariant)
        let key = precompositionKey(projectID, compositionID, revision, max(frame, 0), variant: variant)
        removeMemoryObject(forKey: key)
        let cost = max(CVPixelBufferGetDataSize(pixelBuffer), 1)
        pixelBuffers[key] = pixelBuffer
        pixelBufferCosts[key] = cost
        touchMemoryKey(key)
        setPrecompositionMetadata(
            key: key,
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: max(frame, 0),
            cacheVariant: variant
        )
        markPrecompositionMemoryFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: max(frame, 0),
            cacheVariant: variant
        )
        indexPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: max(frame, 0),
            cacheVariant: variant
        )
        trimMemory(to: memoryBudgetBytes)
    }

    func cachedPrecompositionPixelBuffer(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) -> CVPixelBuffer? {
        let key = precompositionKey(
            projectID,
            compositionID,
            revision,
            max(frame, 0),
            variant: normalizedCacheVariant(cacheVariant)
        )
        guard let pixelBuffer = pixelBuffers[key] else { return nil }
        touchMemoryKey(key)
        PreviewPerformanceMetrics.shared.recordCacheHit()
        return pixelBuffer
    }

    func containsPrecompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) async -> Bool {
        let normalizedFrame = max(frame, 0)
        let variant = normalizedCacheVariant(cacheVariant)
        let key = precompositionKey(projectID, compositionID, revision, normalizedFrame, variant: variant)
        if memory[key] != nil || pixelBuffers[key] != nil {
            PreviewPerformanceMetrics.shared.recordCacheHit()
            return true
        }
        guard isDiskCacheEnabled,
              let directory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                cacheVariant: variant
              ) else {
            PreviewPerformanceMetrics.shared.recordCacheMiss()
            return false
        }
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: variant
        )
        if !diskIndexedPrecompositionKeys.contains(indexKey) {
            let scannedFrames = await Task.detached(priority: .utility) {
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                return files.compactMap { file -> Int? in
                    guard file.pathExtension.lowercased() == "jpg" else { return nil }
                    return Int(file.deletingPathExtension().lastPathComponent)
                }
            }.value
            precompositionDiskFrameIndex[indexKey] = Set(scannedFrames)
            precompositionFrameIndex[indexKey] = Array(
                Set((precompositionFrameIndex[indexKey] ?? []) + scannedFrames)
            ).sorted()
            diskIndexedPrecompositionKeys.insert(indexKey)
        }
        guard precompositionDiskFrameIndex[indexKey]?.contains(normalizedFrame) == true else {
            PreviewPerformanceMetrics.shared.recordCacheMiss()
            return false
        }
        let url = directory.appendingPathComponent("\(normalizedFrame).jpg")
        guard FileManager.default.fileExists(atPath: url.path) else {
            precompositionDiskFrameIndex[indexKey]?.remove(normalizedFrame)
            if memory[key] == nil && pixelBuffers[key] == nil {
                precompositionFrameIndex[indexKey]?.removeAll { $0 == normalizedFrame }
            }
            PreviewPerformanceMetrics.shared.recordCacheMiss()
            return false
        }
        PreviewPerformanceMetrics.shared.recordCacheHit(disk: true)
        return true
    }

    func cachedPrecompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) -> UIImage? {
        let key = precompositionKey(projectID, compositionID, revision, frame, variant: normalizedCacheVariant(cacheVariant))
        let image = memory[key]
        if image != nil {
            touchMemoryKey(key)
            PreviewPerformanceMetrics.shared.recordCacheHit()
        } else {
            PreviewPerformanceMetrics.shared.recordCacheMiss()
        }
        return image
    }

    func precompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) async -> UIImage? {
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "PreviewCache.precompositionFrame", signpostID: signpostID, "frame=%d mainThread=%d", frame, Self.isMainThreadForDiagnostics ? 1 : 0)
        defer {
            os_signpost(.end, log: Self.performanceLog, name: "PreviewCache.precompositionFrame", signpostID: signpostID)
        }

        let normalizedFrame = max(frame, 0)
        let variant = normalizedCacheVariant(cacheVariant)
        let key = precompositionKey(projectID, compositionID, revision, normalizedFrame, variant: variant)
        if let image = memory[key] {
            touchMemoryKey(key)
            PreviewPerformanceMetrics.shared.recordCacheHit()
            return image
        }
        PreviewPerformanceMetrics.shared.recordCacheMiss()
        guard isDiskCacheEnabled,
              let directory = precompositionDirectory(projectID: projectID, compositionID: compositionID, revision: revision, cacheVariant: variant) else { return nil }
        let url = directory.appendingPathComponent("\(normalizedFrame).jpg")
        let image = await Self.decodeImage(at: url, priority: .userInitiated)
        guard let image else {
            let indexKey = PrecompositionIndexKey(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                cacheVariant: variant
            )
            precompositionFrameIndex[indexKey]?.removeAll { $0 == normalizedFrame }
            precompositionDiskFrameIndex[indexKey]?.remove(normalizedFrame)
            return nil
        }
        PreviewPerformanceMetrics.shared.recordCacheHit(disk: true)
        cacheMemory(image, forKey: key)
        setPrecompositionMetadata(
            key: key,
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: normalizedFrame,
            cacheVariant: variant
        )
        markPrecompositionMemoryFrame(projectID: projectID, compositionID: compositionID, revision: revision, frame: normalizedFrame, cacheVariant: variant)
        indexPrecompositionFrame(projectID: projectID, compositionID: compositionID, revision: revision, frame: normalizedFrame, cacheVariant: variant)
        return image
    }

    func nearestPrecompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        atOrBefore frame: Int,
        maxDistance: Int = 3,
        cacheVariant: String = "default"
    ) async -> (frame: Int, image: UIImage)? {
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "PreviewCache.nearestPrecompositionFrame", signpostID: signpostID, "frame=%d mainThread=%d", frame, Self.isMainThreadForDiagnostics ? 1 : 0)
        defer {
            os_signpost(.end, log: Self.performanceLog, name: "PreviewCache.nearestPrecompositionFrame", signpostID: signpostID)
        }

        let variant = normalizedCacheVariant(cacheVariant)
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: variant
        )
        if isDiskCacheEnabled,
           !diskIndexedPrecompositionKeys.contains(indexKey),
           let directory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                cacheVariant: variant
           ) {
            let diskFrames = await Task.detached(priority: .utility) {
                let urls = (try? FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                return urls.compactMap { url -> Int? in
                    guard url.pathExtension.lowercased() == "jpg" else { return nil }
                    return Int(url.deletingPathExtension().lastPathComponent)
                }.sorted()
            }.value
            if isDiskCacheEnabled {
                precompositionFrameIndex[indexKey] = Array(Set((precompositionFrameIndex[indexKey] ?? []) + diskFrames)).sorted()
                diskIndexedPrecompositionKeys.insert(indexKey)
            }
        }

        let candidates = (precompositionFrameIndex[indexKey] ?? [])
            .filter { $0 <= frame && frame - $0 <= max(maxDistance, 0) }
            .sorted(by: >)
        for candidate in candidates {
            if let image = await precompositionFrame(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                frame: candidate,
                cacheVariant: variant
            ) {
                return (candidate, image)
            }
        }
        return nil
    }

    func cacheCoverage(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frameCount: Int,
        cacheVariant: String = "default",
        includeDisk: Bool = true
    ) async -> [PreviewFrameCacheRange] {
        guard frameCount > 0 else { return [] }
        let includeDisk = includeDisk && isDiskCacheEnabled
        let variant = normalizedCacheVariant(cacheVariant)
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: variant
        )
        let memoryFrames = Array(precompositionMemoryFrameIndex[indexKey] ?? [])
            .filter { $0 >= 0 && $0 < frameCount }
        if includeDisk, !diskIndexedPrecompositionKeys.contains(indexKey),
           let directory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                cacheVariant: variant
           ) {
            let scannedFrames = await Task.detached(priority: .utility) {
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                return files.compactMap { url -> Int? in
                    guard url.pathExtension.lowercased() == "jpg" else { return nil }
                    return Int(url.deletingPathExtension().lastPathComponent)
                }.filter { $0 >= 0 && $0 < frameCount }
            }.value
            if isDiskCacheEnabled {
                precompositionDiskFrameIndex[indexKey] = Set(scannedFrames)
                precompositionFrameIndex[indexKey] = Array(Set((precompositionFrameIndex[indexKey] ?? []) + scannedFrames)).sorted()
                diskIndexedPrecompositionKeys.insert(indexKey)
            }
        }
        let diskFrames = includeDisk
            ? Array(precompositionDiskFrameIndex[indexKey] ?? []).filter { $0 >= 0 && $0 < frameCount }
            : []

        var levels: [Int: PreviewFrameCacheLevel] = [:]
        for frame in diskFrames { levels[frame] = .disk }
        for frame in memoryFrames where frame >= 0 && frame < frameCount {
            levels[frame] = .memory
        }
        let sortedFrames = levels.keys.sorted()
        var ranges: [PreviewFrameCacheRange] = []
        for frame in sortedFrames {
            guard let level = levels[frame] else { continue }
            if let lastIndex = ranges.indices.last,
               ranges[lastIndex].level == level,
               ranges[lastIndex].endFrame == frame {
                ranges[lastIndex].endFrame = frame + 1
            } else {
                ranges.append(PreviewFrameCacheRange(startFrame: frame, endFrame: frame + 1, level: level))
            }
        }
        if !isDiskCacheEnabled {
            precompositionFrameIndex[indexKey] = memoryFrames.sorted()
        }
        return ranges
    }

    private func markPrecompositionDiskFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String
    ) {
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: cacheVariant
        )
        precompositionDiskFrameIndex[indexKey, default: []].insert(frame)
    }

    private func markPrecompositionMemoryFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String
    ) {
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: cacheVariant
        )
        precompositionMemoryFrameIndex[indexKey, default: []].insert(frame)
    }

    private func removePrecompositionMemoryIndex(forKey key: String) {
        guard let metadata = precompositionFrameKeys[key] else { return }
        let indexKey = PrecompositionIndexKey(
            projectID: metadata.projectID,
            compositionID: metadata.compositionID,
            revision: metadata.revision,
            cacheVariant: metadata.cacheVariant
        )
        precompositionMemoryFrameIndex[indexKey]?.remove(metadata.frame)
    }

    private func indexPrecompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String
    ) {
        let key = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: cacheVariant
        )
        var frames = precompositionFrameIndex[key] ?? []
        var lower = 0
        var upper = frames.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if frames[middle] < frame { lower = middle + 1 } else { upper = middle }
        }
        if lower == frames.count || frames[lower] != frame {
            frames.insert(frame, at: lower)
            precompositionFrameIndex[key] = frames
        }
    }

    private func nearestIndexedFrame(in frames: [Int], atOrBefore frame: Int) -> Int? {
        var lower = 0
        var upper = frames.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if frames[middle] <= frame { lower = middle + 1 } else { upper = middle }
        }
        guard lower > 0 else { return nil }
        return frames[lower - 1]
    }

    func advancePrecompositionRevision(
        projectID: UUID,
        compositionID: UUID,
        fromRevision: Int,
        toRevision: Int,
        dirtyRanges: [Range<Int>]
    ) async {
        if fromRevision == toRevision {
            var variants = Set(precompositionFrameIndex.keys.compactMap {
                $0.projectID == projectID && $0.compositionID == compositionID && $0.revision == toRevision
                    ? $0.cacheVariant
                    : nil
            })
            let compositionKey = PrecompositionCompositionKey(
                projectID: projectID,
                compositionID: compositionID
            )
            variants.formUnion((precompositionFrameKeysByComposition[compositionKey] ?? []).compactMap {
                guard let metadata = precompositionFrameKeys[$0], metadata.revision == toRevision else { return nil }
                return metadata.cacheVariant
            })
            let versionRoot = cacheRoot(projectID: projectID)?
                .appendingPathComponent("Precomps/\(compositionID.uuidString)/v\(toRevision)", isDirectory: true)
            let diskVariants: [String] = await Task.detached(priority: .utility) {
                guard let versionRoot else { return [String]() }
                return (try? FileManager.default.contentsOfDirectory(
                    at: versionRoot,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ))?.map(\.lastPathComponent) ?? []
            }.value
            variants.formUnion(diskVariants)
            if variants.isEmpty { variants.insert("default") }
            let ranges = dirtyRanges.isEmpty ? [0..<Int.max] : dirtyRanges
            for variant in variants {
                for range in ranges {
                    await invalidatePrecompositionFrames(
                        projectID: projectID,
                        compositionID: compositionID,
                        revision: toRevision,
                        frames: range,
                        cacheVariant: variant
                    )
                }
            }
            return
        }
        let isDirty: @Sendable (Int) -> Bool = { frame in
            dirtyRanges.contains { $0.contains(frame) }
        }
        let oldIndexKeys = precompositionFrameIndex.keys.filter {
            $0.projectID == projectID &&
            $0.compositionID == compositionID &&
            $0.revision == fromRevision
        }
        let compositionKey = PrecompositionCompositionKey(
            projectID: projectID,
            compositionID: compositionID
        )
        let oldMetadata = (precompositionFrameKeysByComposition[compositionKey] ?? []).compactMap {
            key -> (key: String, metadata: PrecompositionMetadata)? in
            guard let metadata = precompositionFrameKeys[key],
                  metadata.revision == fromRevision else { return nil }
            return (key, metadata)
        }
        let pendingWrites = oldMetadata.compactMap { diskWriteTasks[$0.key] }
        for operation in pendingWrites { await operation.completionTask.value }

        let oldVersionRoot = cacheRoot(projectID: projectID)?
            .appendingPathComponent("Precomps/\(compositionID.uuidString)/v\(fromRevision)", isDirectory: true)
        let discovered = await Task.detached(priority: .utility) {
            var framesByVariant: [String: Set<Int>] = [:]
            if let oldVersionRoot,
               let directories = try? FileManager.default.contentsOfDirectory(
                    at: oldVersionRoot,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
               ) {
                for directory in directories {
                    let variant = directory.lastPathComponent
                    let files = (try? FileManager.default.contentsOfDirectory(
                        at: directory,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    framesByVariant[variant] = Set(files.compactMap { file in
                        guard file.pathExtension.lowercased() == "jpg" else { return nil }
                        return Int(file.deletingPathExtension().lastPathComponent)
                    })
                }
            }
            return framesByVariant
        }.value

        for (oldKey, metadata) in oldMetadata {
            let frame = metadata.frame
            let newKey = precompositionKey(
                projectID,
                compositionID,
                toRevision,
                frame,
                variant: metadata.cacheVariant
            )
            if isDirty(frame) {
                removeMemoryObject(forKey: oldKey)
                removePrecompositionMetadata(forKey: oldKey)
                continue
            }

            let image = memory.removeValue(forKey: oldKey)
            let imageCost = memoryCosts.removeValue(forKey: oldKey)
            let pixelBuffer = pixelBuffers.removeValue(forKey: oldKey)
            let pixelBufferCost = pixelBufferCosts.removeValue(forKey: oldKey)
            memoryAccessOrder.remove(oldKey)
            if memory[newKey] == nil, pixelBuffers[newKey] == nil {
                if let image, let imageCost {
                    memory[newKey] = image
                    memoryCosts[newKey] = imageCost
                    memoryAccessOrder.touch(newKey)
                } else if let pixelBuffer, let pixelBufferCost {
                    pixelBuffers[newKey] = pixelBuffer
                    pixelBufferCosts[newKey] = pixelBufferCost
                    memoryAccessOrder.touch(newKey)
                }
            }
            removePrecompositionMetadata(forKey: oldKey)
            setPrecompositionMetadata(
                key: newKey,
                projectID: projectID,
                compositionID: compositionID,
                revision: toRevision,
                frame: frame,
                cacheVariant: metadata.cacheVariant
            )
        }

        for oldIndexKey in oldIndexKeys {
            let newIndexKey = PrecompositionIndexKey(
                projectID: projectID,
                compositionID: compositionID,
                revision: toRevision,
                cacheVariant: oldIndexKey.cacheVariant
            )
            let retainedMemoryFrames = Set(
                (precompositionMemoryFrameIndex[oldIndexKey] ?? []).filter { !isDirty($0) }
            )
            precompositionMemoryFrameIndex.removeValue(forKey: oldIndexKey)
            if !retainedMemoryFrames.isEmpty {
                precompositionMemoryFrameIndex[newIndexKey, default: []].formUnion(retainedMemoryFrames)
            }
            precompositionFrameIndex.removeValue(forKey: oldIndexKey)
            precompositionFrameIndex[newIndexKey] = Array(
                Set((precompositionFrameIndex[newIndexKey] ?? []) +
                    Array(precompositionMemoryFrameIndex[newIndexKey] ?? []))
            ).sorted()
            precompositionDiskFrameIndex.removeValue(forKey: oldIndexKey)
            diskIndexedPrecompositionKeys.remove(oldIndexKey)
            diskIndexedPrecompositionKeys.remove(newIndexKey)
        }

        for (variant, discoveredFrames) in discovered {
            let newIndexKey = PrecompositionIndexKey(
                projectID: projectID,
                compositionID: compositionID,
                revision: toRevision,
                cacheVariant: variant
            )
            let retainedFrames = discoveredFrames.filter { !isDirty($0) }
            let oldDirectory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: fromRevision,
                cacheVariant: variant
            )
            let newDirectory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: toRevision,
                cacheVariant: variant
            )
            if let oldDirectory, let newDirectory {
                await Task.detached(priority: .utility) {
                    try? FileManager.default.createDirectory(
                        at: newDirectory,
                        withIntermediateDirectories: true
                    )
                    let files = (try? FileManager.default.contentsOfDirectory(
                        at: oldDirectory,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    for file in files where file.pathExtension.lowercased() == "jpg" {
                        guard let frame = Int(file.deletingPathExtension().lastPathComponent),
                              !isDirty(frame) else { continue }
                        let destination = newDirectory.appendingPathComponent(file.lastPathComponent)
                        if !FileManager.default.fileExists(atPath: destination.path) {
                            try? FileManager.default.moveItem(at: file, to: destination)
                        }
                    }
                    try? FileManager.default.removeItem(at: oldDirectory)
                }.value
            }
            precompositionDiskFrameIndex.removeValue(forKey: newIndexKey)
            precompositionFrameIndex[newIndexKey] = Array(
                Set((precompositionFrameIndex[newIndexKey] ?? []) + Array(retainedFrames))
                    .union(precompositionMemoryFrameIndex[newIndexKey] ?? [])
            ).sorted()
        }
        trimMemory(to: memoryBudgetBytes)
    }

    func invalidatePrecompositionFrames(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frames: Range<Int>,
        cacheVariant: String = "default",
        pruneDisk: Bool = true
    ) async {
        let lower = max(frames.lowerBound, 0)
        let upper = max(frames.upperBound, lower)
        guard lower < upper else { return }
        let variant = normalizedCacheVariant(cacheVariant)
        let compositionKey = PrecompositionCompositionKey(
            projectID: projectID,
            compositionID: compositionID
        )
        let staleKeys = (precompositionFrameKeysByComposition[compositionKey] ?? []).filter { key in
            guard let metadata = precompositionFrameKeys[key] else { return true }
            return metadata.revision == revision &&
                metadata.cacheVariant == variant &&
                lower <= metadata.frame &&
                metadata.frame < upper
        }
        let pendingWrites = staleKeys.compactMap { diskWriteTasks[$0] }
        for operation in pendingWrites { operation.writeTask.cancel() }
        for operation in pendingWrites { await operation.completionTask.value }
        for key in staleKeys {
            removeMemoryObject(forKey: key)
            removePrecompositionMetadata(forKey: key)
        }
        let indexKey = PrecompositionIndexKey(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: variant
        )
        precompositionFrameIndex[indexKey]?.removeAll { lower <= $0 && $0 < upper }
        precompositionDiskFrameIndex[indexKey]?.subtract(lower..<upper)
        precompositionMemoryFrameIndex[indexKey] = Set(
            (precompositionMemoryFrameIndex[indexKey] ?? []).filter { !(lower <= $0 && $0 < upper) }
        )
        guard pruneDisk,
              let directory = precompositionDirectory(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                cacheVariant: variant
              ) else { return }
        await Task.detached(priority: .utility) {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            for file in files where file.pathExtension.lowercased() == "jpg" {
                guard let frame = Int(file.deletingPathExtension().lastPathComponent),
                      lower <= frame, frame < upper else { continue }
                try? FileManager.default.removeItem(at: file)
            }
        }.value
    }

    func invalidatePrecomposition(
        projectID: UUID,
        compositionID: UUID,
        keeping revision: Int
    ) async {
        let compositionKey = PrecompositionCompositionKey(
            projectID: projectID,
            compositionID: compositionID
        )
        let indexedKeys = precompositionFrameKeysByComposition[compositionKey] ?? []
        let staleKeys = indexedKeys.filter {
            precompositionFrameKeys[$0]?.revision != revision
        }
        let pendingWrites = staleKeys.compactMap { diskWriteTasks[$0] }
        for operation in pendingWrites { operation.writeTask.cancel() }
        for operation in pendingWrites { await operation.completionTask.value }
        for key in staleKeys {
            removeMemoryObject(forKey: key)
            removePrecompositionMetadata(forKey: key)
            diskWriteTasks.removeValue(forKey: key)
        }
        precompositionFrameIndex = precompositionFrameIndex.filter {
            $0.key.projectID != projectID || $0.key.compositionID != compositionID || $0.key.revision == revision
        }
        precompositionDiskFrameIndex = precompositionDiskFrameIndex.filter {
            $0.key.projectID != projectID || $0.key.compositionID != compositionID || $0.key.revision == revision
        }
        precompositionMemoryFrameIndex = precompositionMemoryFrameIndex.filter {
            $0.key.projectID != projectID || $0.key.compositionID != compositionID || $0.key.revision == revision
        }
        diskIndexedPrecompositionKeys = Set(diskIndexedPrecompositionKeys.filter {
            $0.projectID != projectID || $0.compositionID != compositionID || $0.revision == revision
        })
        guard let compositionDirectory = cacheRoot(projectID: projectID)?
            .appendingPathComponent("Precomps/\(compositionID.uuidString)", isDirectory: true) else { return }
        await Task.detached(priority: .utility) {
            guard let directories = try? FileManager.default.contentsOfDirectory(
                at: compositionDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return }
            for directory in directories where directory.lastPathComponent != "v\(revision)" {
                try? FileManager.default.removeItem(at: directory)
            }
        }.value
    }

    func close(projectID: UUID) {
        // Project close releases transient state, not the reusable disk cache.
        // Detached writes already in progress are allowed to finish atomically.
        prefetchTask?.cancel()
        prefetchTask = nil
        clearMemory()
        precompositionFrameIndex = precompositionFrameIndex.filter { $0.key.projectID != projectID }
        precompositionDiskFrameIndex = precompositionDiskFrameIndex.filter { $0.key.projectID != projectID }
        diskIndexedPrecompositionKeys = Set(diskIndexedPrecompositionKeys.filter { $0.projectID != projectID })
        cachedFrameCount = 0
        activeProjectID = nil
    }

    func cancelPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    func waitForPendingDiskWrites(projectID: UUID) async {
        let pendingWrites = diskWriteTasks.values
            .filter { $0.projectID == projectID }
            .map { $0.completionTask }
        for task in pendingWrites {
            await task.value
        }
    }

    func waitForPendingWrites() async {
        let pending = diskWriteTasks.values.map { $0.completionTask }
        for task in pending {
            await task.value
        }
    }

    func clearMemory() {
        memory.removeAll()
        pixelBuffers.removeAll()
        pixelBufferTransforms.removeAll()
        memoryCosts.removeAll()
        pixelBufferCosts.removeAll()
        memoryAccessOrder.removeAll()
        precompositionMemoryFrameIndex.removeAll()
        pruneMediaFrameMetadataWithoutDiskFiles()
        prunePrecompositionMetadataWithoutDiskFiles()
        PreviewPerformanceMetrics.shared.updateCacheBytes(0)
    }

    func updateMemoryBudget(bytes: Int) {
        let budget = max(bytes, 1)
        memoryBudgetBytes = budget
        trimMemory(to: budget)
    }

    func trimMemory(to bytes: Int, reason: PreviewCacheEvictionReason = .budget) {
        let budget = max(bytes, 0)
        memoryBudgetBytes = budget
        while memoryCostBytes > budget, let oldestKey = memoryAccessOrder.removeLeastRecent() {
            let removedBytes = memoryCosts.removeValue(forKey: oldestKey)
                ?? pixelBufferCosts.removeValue(forKey: oldestKey)
                ?? 0
            removePrecompositionMemoryIndex(forKey: oldestKey)
            if diskWriteTasks[oldestKey] == nil,
               let metadata = precompositionFrameKeys[oldestKey],
               !hasDiskPrecompositionFrame(metadata) {
                let indexKey = PrecompositionIndexKey(
                    projectID: metadata.projectID,
                    compositionID: metadata.compositionID,
                    revision: metadata.revision,
                    cacheVariant: metadata.cacheVariant
                )
                precompositionFrameIndex[indexKey]?.removeAll { $0 == metadata.frame }
                precompositionDiskFrameIndex[indexKey]?.remove(metadata.frame)
                removePrecompositionMetadata(forKey: oldestKey)
            }
            memory.removeValue(forKey: oldestKey)
            pixelBuffers.removeValue(forKey: oldestKey)
            pixelBufferTransforms.removeValue(forKey: oldestKey)
            memoryCosts.removeValue(forKey: oldestKey)
            pixelBufferCosts.removeValue(forKey: oldestKey)
            if diskWriteTasks[oldestKey] == nil,
               let metadata = mediaFrameKeys[oldestKey],
               !hasDiskFrame(metadata) {
                removeMediaFrameMetadata(forKey: oldestKey)
            }
            PreviewPerformanceMetrics.shared.recordEviction(bytes: removedBytes, reason: reason.rawValue)
        }
        PreviewPerformanceMetrics.shared.updateCacheBytes(memoryCostBytes)
    }

    private func touchMemoryKey(_ key: String) {
        memoryAccessOrder.touch(key)
    }

    private func setPrecompositionMetadata(
        key: String,
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String
    ) {
        precompositionFrameKeys[key] = (
            projectID,
            compositionID,
            revision,
            max(frame, 0),
            cacheVariant
        )
        let indexKey = PrecompositionCompositionKey(projectID: projectID, compositionID: compositionID)
        precompositionFrameKeysByComposition[indexKey, default: []].insert(key)
    }

    private func removePrecompositionMetadata(forKey key: String) {
        guard let metadata = precompositionFrameKeys.removeValue(forKey: key) else { return }
        let indexKey = PrecompositionCompositionKey(
            projectID: metadata.projectID,
            compositionID: metadata.compositionID
        )
        precompositionFrameKeysByComposition[indexKey]?.remove(key)
        if precompositionFrameKeysByComposition[indexKey]?.isEmpty == true {
            precompositionFrameKeysByComposition.removeValue(forKey: indexKey)
        }
    }

    private func hasDiskPrecompositionFrame(_ metadata: PrecompositionMetadata) -> Bool {
        guard let directory = precompositionDirectory(
            projectID: metadata.projectID,
            compositionID: metadata.compositionID,
            revision: metadata.revision,
            cacheVariant: metadata.cacheVariant
        ) else { return false }
        let url = directory.appendingPathComponent("\(metadata.frame).jpg")
        return fileManager.fileExists(atPath: url.path)
    }

    private func setMediaFrameMetadata(
        key: String,
        projectID: UUID,
        mediaID: UUID,
        frame: Int,
        renderSize: CGSize
    ) {
        let metadata = MediaFrameMetadata(
            projectID: projectID,
            mediaID: mediaID,
            frame: max(frame, 0),
            renderSize: normalizedRenderSize(renderSize)
        )
        mediaFrameKeys[key] = metadata
        let indexKey = MediaFrameIndexKey(projectID: projectID, mediaID: mediaID)
        mediaFrameKeysByMedia[indexKey, default: []].insert(key)
    }

    private func removeMediaFrameMetadata(forKey key: String) {
        guard let metadata = mediaFrameKeys.removeValue(forKey: key) else { return }
        let indexKey = MediaFrameIndexKey(projectID: metadata.projectID, mediaID: metadata.mediaID)
        mediaFrameKeysByMedia[indexKey]?.remove(key)
        if mediaFrameKeysByMedia[indexKey]?.isEmpty == true {
            mediaFrameKeysByMedia.removeValue(forKey: indexKey)
        }
    }

    private func hasDiskFrame(_ metadata: MediaFrameMetadata) -> Bool {
        let currentURL = frameURL(
            projectID: metadata.projectID,
            mediaID: metadata.mediaID,
            frame: metadata.frame,
            renderSize: metadata.renderSize
        )
        let legacyURL = legacyFrameURL(
            projectID: metadata.projectID,
            mediaID: metadata.mediaID,
            frame: metadata.frame,
            renderSize: metadata.renderSize
        )
        return currentURL.map { fileManager.fileExists(atPath: $0.path) } == true ||
            legacyURL.map { fileManager.fileExists(atPath: $0.path) } == true
    }

    private func prunePrecompositionMetadataWithoutDiskFiles() {
        let candidates = precompositionFrameKeys.compactMap { key, metadata -> (String, URL?)? in
            guard memory[key] == nil,
                  pixelBuffers[key] == nil,
                  diskWriteTasks[key] == nil else { return nil }
            let directory = precompositionDirectory(
                projectID: metadata.projectID,
                compositionID: metadata.compositionID,
                revision: metadata.revision,
                cacheVariant: metadata.cacheVariant
            )
            return (key, directory?.appendingPathComponent("\(metadata.frame).jpg"))
        }
        Task { @MainActor [weak self] in
            let staleKeys = await Task.detached(priority: .utility) {
                candidates.compactMap { key, url -> String? in
                    guard let url, FileManager.default.fileExists(atPath: url.path) else { return key }
                    return nil
                }
            }.value
            guard let self else { return }
            for key in staleKeys {
                guard let metadata = self.precompositionFrameKeys[key],
                      self.memory[key] == nil,
                      self.pixelBuffers[key] == nil,
                      self.diskWriteTasks[key] == nil,
                      !self.hasDiskPrecompositionFrame(metadata) else { continue }
                let indexKey = PrecompositionIndexKey(
                    projectID: metadata.projectID,
                    compositionID: metadata.compositionID,
                    revision: metadata.revision,
                    cacheVariant: metadata.cacheVariant
                )
                self.precompositionFrameIndex[indexKey]?.removeAll { $0 == metadata.frame }
                self.precompositionDiskFrameIndex[indexKey]?.remove(metadata.frame)
                self.removePrecompositionMetadata(forKey: key)
            }
        }
    }

    private func pruneMediaFrameMetadataWithoutDiskFiles() {
        let candidates = mediaFrameKeys.compactMap { key, metadata -> (String, URL?, URL?)? in
            guard diskWriteTasks[key] == nil else { return nil }
            return (
                key,
                frameURL(
                    projectID: metadata.projectID,
                    mediaID: metadata.mediaID,
                    frame: metadata.frame,
                    renderSize: metadata.renderSize
                ),
                legacyFrameURL(
                    projectID: metadata.projectID,
                    mediaID: metadata.mediaID,
                    frame: metadata.frame,
                    renderSize: metadata.renderSize
                )
            )
        }
        Task { @MainActor [weak self] in
            let staleKeys = await Task.detached(priority: .utility) {
                candidates.compactMap { key, currentURL, legacyURL -> String? in
                    let hasCurrent = currentURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
                    let hasLegacy = legacyURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
                    return hasCurrent || hasLegacy ? nil : key
                }
            }.value
            guard let self else { return }
            for key in staleKeys {
                guard let metadata = self.mediaFrameKeys[key],
                      self.memory[key] == nil,
                      self.pixelBuffers[key] == nil,
                      self.diskWriteTasks[key] == nil,
                      !self.hasDiskFrame(metadata) else { continue }
                self.removeMediaFrameMetadata(forKey: key)
            }
        }
    }

    private func cacheMemory(_ image: UIImage, forKey key: String) {
        pixelBuffers.removeValue(forKey: key)
        pixelBufferTransforms.removeValue(forKey: key)
        pixelBufferCosts.removeValue(forKey: key)
        let cost = imageCost(image)
        memory[key] = image
        memoryCosts[key] = cost
        touchMemoryKey(key)
        trimMemory(to: memoryBudgetBytes)
        PreviewPerformanceMetrics.shared.updateCacheBytes(memoryCostBytes)
    }

    private func removeMemoryObject(forKey key: String) {
        removePrecompositionMemoryIndex(forKey: key)
        memory.removeValue(forKey: key)
        pixelBuffers.removeValue(forKey: key)
        pixelBufferTransforms.removeValue(forKey: key)
        memoryCosts.removeValue(forKey: key)
        pixelBufferCosts.removeValue(forKey: key)
        memoryAccessOrder.remove(key)
    }

    func clearAll() async {
        cancelPrefetch()
        diskCacheGeneration = UUID()
        let pendingWrites = Array(diskWriteTasks.values)
        for operation in pendingWrites { operation.writeTask.cancel() }
        for operation in pendingWrites { await operation.completionTask.value }
        diskWriteTasks.removeAll()
        clearMemory()
        mediaFrameKeys.removeAll()
        mediaFrameKeysByMedia.removeAll()
        precompositionFrameKeys.removeAll()
        precompositionFrameKeysByComposition.removeAll()
        precompositionFrameIndex.removeAll()
        precompositionDiskFrameIndex.removeAll()
        precompositionMemoryFrameIndex.removeAll()
        diskIndexedPrecompositionKeys.removeAll()
        cachedFrameCount = 0
        guard let root = try? fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Flow/TimelineFrames", isDirectory: true) else { return }
        await Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: root)
        }.value
    }

    private func scheduleDiskWrite(
        _ image: UIImage,
        projectID: UUID,
        key: String,
        destinationURL: URL,
        compressionQuality: CGFloat
    ) {
        diskWriteTasks[key]?.writeTask.cancel()
        let writeID = UUID()
        let writeGeneration = diskCacheGeneration
        let imageBox = PreviewImageEncodingBox(image)
        let temporaryURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(writeID.uuidString).tmp")
        let writeTask = Task.detached(priority: .utility) {
            autoreleasepool {
                guard !Task.isCancelled, let data = imageBox.image.jpegData(compressionQuality: compressionQuality),
                      !Task.isCancelled else { return false }
                do {
                    try FileManager.default.createDirectory(at: temporaryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard !Task.isCancelled else { return false }
                    try data.write(to: temporaryURL, options: .atomic)
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: temporaryURL)
                        return false
                    }
                    return true
                } catch {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    return false
                }
            }
        }
        let completionTask = Task { @MainActor [weak self] in
            let saved = await writeTask.value
            guard let self else {
                if saved { try? FileManager.default.removeItem(at: temporaryURL) }
                return
            }
            guard self.diskWriteTasks[key]?.writeID == writeID else {
                if saved { try? FileManager.default.removeItem(at: temporaryURL) }
                return
            }
            self.diskWriteTasks.removeValue(forKey: key)
            guard saved, self.isDiskCacheEnabled, self.diskCacheGeneration == writeGeneration else {
                if saved { try? FileManager.default.removeItem(at: temporaryURL) }
                return
            }
            do {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    _ = try FileManager.default.replaceItemAt(
                        destinationURL,
                        withItemAt: temporaryURL,
                        backupItemName: nil,
                        options: []
                    )
                } else {
                    try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
                }
                if self.activeProjectID == projectID { self.cachedFrameCount += 1 }
                if let metadata = self.precompositionFrameKeys[key] {
                    self.markPrecompositionDiskFrame(
                        projectID: metadata.projectID,
                        compositionID: metadata.compositionID,
                        revision: metadata.revision,
                        frame: metadata.frame,
                        cacheVariant: metadata.cacheVariant
                    )
                }
                self.completedDiskWriteCount += 1
                if self.completedDiskWriteCount.isMultiple(of: 32),
                   let projectRoot = self.cacheRoot(projectID: projectID),
                   let globalRoot = self.globalCacheRoot() {
                    Task { @MainActor [weak self] in
                        let projectRemovedURLs = await Task.detached(priority: .utility) {
                            Self.trimDiskCache(at: projectRoot, maximumBytes: 768 * 1_024 * 1_024)
                        }.value
                        let globalRemovedURLs = await Task.detached(priority: .utility) {
                            Self.trimDiskCache(at: globalRoot, maximumBytes: 1_536 * 1_024 * 1_024)
                        }.value
                        guard let self else { return }
                        for url in projectRemovedURLs + globalRemovedURLs {
                            PreviewPerformanceMetrics.shared.recordEviction(bytes: 0, reason: "disk-lru", disk: true)
                            self.removeDiskIndexEntry(for: url)
                        }
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: temporaryURL)
            }
        }
        diskWriteTasks[key] = DiskWriteOperation(
            projectID: projectID,
            writeID: writeID,
            writeTask: writeTask,
            completionTask: completionTask
        )
    }

    private func store(
        _ image: UIImage,
        projectID: UUID,
        mediaID: UUID,
        frame: Int,
        renderSize: CGSize,
        persistToDisk: Bool
    ) async {
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: frame, renderSize: renderSize)
        cacheMemory(image, forKey: key)
        setMediaFrameMetadata(
            key: key,
            projectID: projectID,
            mediaID: mediaID,
            frame: frame,
            renderSize: renderSize
        )
        guard persistToDisk, isDiskCacheEnabled,
              let url = frameURL(projectID: projectID, mediaID: mediaID, frame: frame, renderSize: renderSize) else { return }

        scheduleDiskWrite(image, projectID: projectID, key: key, destinationURL: url, compressionQuality: 0.80)
    }

    private static func decodeImage(at url: URL, priority: TaskPriority) async -> UIImage? {
        await Task.detached(priority: priority) {
            autoreleasepool {
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [
                        kCGImageSourceShouldCache: true,
                        kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary) else { return nil as UIImage? }
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                return UIImage(cgImage: cgImage)
            }
        }.value
    }

    nonisolated private static func trimDiskCache(at root: URL, maximumBytes: Int64) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var entries: [(url: URL, size: Int64, modified: Date)] = []
        var totalBytes: Int64 = 0
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "jpg",
                  let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, size > 0 else { continue }
            let bytes = Int64(size)
            totalBytes += bytes
            entries.append((url, bytes, values.contentModificationDate ?? .distantPast))
        }
        guard totalBytes > maximumBytes else { return [] }
        var removed: [URL] = []
        for entry in entries.sorted(by: { $0.modified < $1.modified }) {
            guard totalBytes > maximumBytes else { break }
            do {
                try FileManager.default.removeItem(at: entry.url)
                totalBytes -= entry.size
                removed.append(entry.url)
            } catch {
                continue
            }
        }
        return removed
    }

    private func removeDiskIndexEntry(for url: URL, projectID: UUID? = nil) {
        let components = url.pathComponents
        if let mediaIndex = components.firstIndex(where: { $0 == "MediaFrames" || $0 == "MediaNV12" }),
           mediaIndex > 0,
           components.count > mediaIndex + 3,
           let resolvedProjectID = projectID ?? UUID(uuidString: components[mediaIndex - 1]),
           let mediaID = UUID(uuidString: components[mediaIndex + 1]),
           let frame = Int(url.deletingPathExtension().lastPathComponent) {
            let dimensions = components[mediaIndex + 2].split(separator: "x")
            if dimensions.count == 2,
               let width = Double(dimensions[0]),
               let height = Double(dimensions[1]) {
                let key = memoryKey(
                    projectID: resolvedProjectID,
                    mediaID: mediaID,
                    frame: frame,
                    renderSize: CGSize(width: width, height: height)
                )
                if memory[key] == nil, pixelBuffers[key] == nil, diskWriteTasks[key] == nil {
                    removeMediaFrameMetadata(forKey: key)
                }
            }
            return
        }
        guard let precompsIndex = components.firstIndex(of: "Precomps"),
              precompsIndex > 0,
              components.count > precompsIndex + 4,
              let resolvedProjectID = projectID ?? UUID(uuidString: components[precompsIndex - 1]),
              let compositionID = UUID(uuidString: components[precompsIndex + 1]),
              components[precompsIndex + 2].hasPrefix("v"),
              let revision = Int(components[precompsIndex + 2].dropFirst()),
              let frame = Int(url.deletingPathExtension().lastPathComponent) else { return }
        let variant = components[precompsIndex + 3]
        let indexKey = PrecompositionIndexKey(
            projectID: resolvedProjectID,
            compositionID: compositionID,
            revision: revision,
            cacheVariant: variant
        )
        let key = precompositionKey(resolvedProjectID, compositionID, revision, frame, variant: variant)
        precompositionDiskFrameIndex[indexKey]?.remove(frame)
        if memory[key] == nil && pixelBuffers[key] == nil {
            precompositionFrameIndex[indexKey]?.removeAll { $0 == frame }
        }
    }

    private func globalCacheRoot() -> URL? {
        guard let caches = try? fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return caches.appendingPathComponent("Flow/TimelineFrames", isDirectory: true)
    }

    private func cacheRoot(projectID: UUID) -> URL? {
        globalCacheRoot()?.appendingPathComponent(projectID.uuidString, isDirectory: true)
    }

    private func frameURL(projectID: UUID, mediaID: UUID, frame: Int, renderSize: CGSize) -> URL? {
        cacheRoot(projectID: projectID)?
            .appendingPathComponent("MediaFrames/\(mediaID.uuidString)/\(Int(renderSize.width))x\(Int(renderSize.height))", isDirectory: true)
            .appendingPathComponent("\(max(frame, 0)).jpg")
    }

    private func legacyFrameURL(projectID: UUID, mediaID: UUID, frame: Int, renderSize: CGSize) -> URL? {
        cacheRoot(projectID: projectID)?
            .appendingPathComponent("MediaNV12/\(mediaID.uuidString)/\(Int(renderSize.width))x\(Int(renderSize.height))", isDirectory: true)
            .appendingPathComponent("\(max(frame, 0)).jpg")
    }

    private func precompositionDirectory(projectID: UUID, compositionID: UUID, revision: Int, cacheVariant: String = "default") -> URL? {
        cacheRoot(projectID: projectID)?
            .appendingPathComponent("Precomps/\(compositionID.uuidString)/v\(max(revision, 0))/\(normalizedCacheVariant(cacheVariant))", isDirectory: true)
    }

    private func normalizedCacheVariant(_ value: String) -> String {
        guard !value.isEmpty, value.utf8.count <= 192,
              value.utf8.allSatisfy({
                  ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) ||
                  ($0 >= 97 && $0 <= 122) || $0 == 46 || $0 == 95 || $0 == 45
              }) else { return "default" }
        return value
    }

    private func normalizedRenderSize(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width.isFinite ? size.width.rounded(.up) : 1, 1), 16_384),
               height: min(max(size.height.isFinite ? size.height.rounded(.up) : 1, 1), 16_384))
    }

    private func memoryKey(projectID: UUID, mediaID: UUID, frame: Int, renderSize: CGSize) -> String {
        PreviewFrameKey(
            projectID: projectID,
            owner: .media(mediaID),
            frame: frame,
            variant: "source",
            width: Int(renderSize.width),
            height: Int(renderSize.height)
        ).storageKey
    }

    private func precompositionKey(_ projectID: UUID, _ compositionID: UUID, _ revision: Int, _ frame: Int, variant: String = "default") -> String {
        PreviewFrameKey(
            projectID: projectID,
            owner: .composition(compositionID, revision: revision),
            frame: frame,
            variant: variant
        ).storageKey
    }

    private func imageCost(_ image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }
}
