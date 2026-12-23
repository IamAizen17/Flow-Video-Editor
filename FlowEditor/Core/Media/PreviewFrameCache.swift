import AVFoundation
import Combine
import Foundation
import ImageIO
import UIKit
import os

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

    private let memory = NSCache<NSString, UIImage>()
    private var initialMemoryCountLimit = 48
    private var initialMemoryCostLimit = 72 * 1_024 * 1_024
    private var memoryCosts: [String: Int] = [:]
    private var memoryAccessOrder: [String] = []
    var memoryCostBytes: Int {
        memoryCosts.reduce(0) { total, entry in
            total + (memory.object(forKey: entry.key as NSString) == nil ? 0 : entry.value)
        }
    }
    private var prefetchTask: Task<Void, Never>?
    private struct DiskWriteOperation {
        let projectID: UUID
        let writeID: UUID
        let writeTask: Task<Bool, Never>
        let completionTask: Task<Void, Never>
    }
    private var diskWriteTasks: [String: DiskWriteOperation] = [:]
    private var activeProjectID: UUID?
    private(set) var isDiskCacheEnabled = true
    private var diskCacheGeneration = UUID()
    private var memoryWarningObserver: NSObjectProtocol?
    private var mediaFrameKeys: [String: (projectID: UUID, mediaID: UUID, frame: Int)] = [:]
    private var precompositionFrameKeys: [String: (projectID: UUID, compositionID: UUID, revision: Int, frame: Int, cacheVariant: String)] = [:]
    private struct PrecompositionIndexKey: Hashable {
        let projectID: UUID
        let compositionID: UUID
        let revision: Int
        let cacheVariant: String
    }
    private var precompositionFrameIndex: [PrecompositionIndexKey: [Int]] = [:]
    private var diskIndexedPrecompositionKeys: Set<PrecompositionIndexKey> = []
    private let fileManager = FileManager.default

    init() {
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        initialMemoryCountLimit = lowMemoryDevice ? 28 : 48
        initialMemoryCostLimit = lowMemoryDevice ? 40 * 1_024 * 1_024 : 72 * 1_024 * 1_024
        memory.countLimit = initialMemoryCountLimit
        memory.totalCostLimit = initialMemoryCostLimit
        memoryWarningObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clearMemory()
                self?.mediaFrameKeys.removeAll()
                self?.precompositionFrameKeys.removeAll()
                self?.precompositionFrameIndex.removeAll()
                self?.diskIndexedPrecompositionKeys.removeAll()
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

        if !enabled {
            for pendingWrite in diskWriteTasks.values {
                pendingWrite.writeTask.cancel()
            }
            precompositionFrameIndex.removeAll()
            for (key, metadata) in precompositionFrameKeys where memory.object(forKey: key as NSString) != nil {
                indexPrecompositionFrame(
                    projectID: metadata.projectID,
                    compositionID: metadata.compositionID,
                    revision: metadata.revision,
                    frame: metadata.frame,
                    cacheVariant: metadata.cacheVariant
                )
            }
        }
    }

    func image(projectID: UUID, mediaID: UUID, sourceFrame: Int, renderSize: CGSize = CGSize(width: 540, height: 540)) async -> UIImage? {
        let size = normalizedRenderSize(renderSize)
        let key = memoryKey(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size)
        if let image = memory.object(forKey: key as NSString) {
            touchMemoryKey(key)
            return image
        }
        guard isDiskCacheEnabled, let url = frameURL(projectID: projectID, mediaID: mediaID, frame: sourceFrame, renderSize: size) else { return nil }
        let image = await Self.decodeImage(at: url, priority: .userInitiated)
        guard let image else { return nil }
        cacheMemory(image, forKey: key)
        mediaFrameKeys[key] = (projectID, mediaID, sourceFrame)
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
        let image = memory.object(forKey: key as NSString)
        if image != nil { touchMemoryKey(key) }
        return image
    }

    func retainMediaFrames(projectID: UUID, mediaID: UUID, keeping range: ClosedRange<Int>, pruneDisk: Bool = true) async {
        await prune(projectID: projectID, mediaID: mediaID, keeping: range, pruneDisk: pruneDisk)
    }

    func invalidateMediaFrames(projectID: UUID, mediaID: UUID) async {
        let staleKeys = mediaFrameKeys.compactMap { key, metadata in
            metadata.projectID == projectID && metadata.mediaID == mediaID ? key : nil
        }
        for key in staleKeys {
            diskWriteTasks[key]?.writeTask.cancel()
            diskWriteTasks.removeValue(forKey: key)
            removeMemoryObject(forKey: key)
            mediaFrameKeys.removeValue(forKey: key)
        }
        guard let directory = cacheRoot(projectID: projectID)?.appendingPathComponent("MediaNV12/\(mediaID.uuidString)", isDirectory: true) else { return }
        await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: directory) }.value
    }

    func retainPrecompositionFrames(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        keeping range: ClosedRange<Int>,
        cacheVariant: String = "default",
        pruneDisk: Bool = true
    ) async {
        let variant = normalizedCacheVariant(cacheVariant)
        let staleKeys = precompositionFrameKeys.compactMap { key, metadata in
            metadata.projectID == projectID && metadata.compositionID == compositionID && (metadata.revision != revision || metadata.cacheVariant != variant || !range.contains(metadata.frame)) ? key : nil
        }
        for key in staleKeys {
            diskWriteTasks[key]?.writeTask.cancel()
            diskWriteTasks.removeValue(forKey: key)
            removeMemoryObject(forKey: key)
            precompositionFrameKeys.removeValue(forKey: key)
        }
        let indexKey = PrecompositionIndexKey(projectID: projectID, compositionID: compositionID, revision: revision, cacheVariant: variant)
        precompositionFrameIndex = precompositionFrameIndex.filter {
            $0.key.projectID != projectID ||
            $0.key.compositionID != compositionID ||
            ($0.key.revision == revision && $0.key.cacheVariant == variant)
        }
        diskIndexedPrecompositionKeys = Set(diskIndexedPrecompositionKeys.filter {
            $0.projectID != projectID || $0.compositionID != compositionID ||
            ($0.revision == revision && $0.cacheVariant == variant)
        })
        precompositionFrameIndex[indexKey]?.removeAll { !range.contains($0) }
        guard pruneDisk,
              let directory = precompositionDirectory(projectID: projectID, compositionID: compositionID, revision: revision, cacheVariant: variant) else { return }
        let keepRange = range
        await Task.detached(priority: .utility) {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "jpg" {
                guard let frame = Int(file.deletingPathExtension().lastPathComponent), !keepRange.contains(frame) else { continue }
                try? FileManager.default.removeItem(at: file)
            }
            let revisionDirectory = directory.deletingLastPathComponent()
            let revisionFiles = (try? FileManager.default.contentsOfDirectory(at: revisionDirectory, includingPropertiesForKeys: nil)) ?? []
            for child in revisionFiles {
                if child.pathExtension.lowercased() == "jpg" {
                    try? FileManager.default.removeItem(at: child)
                } else if child.lastPathComponent != variant,
                          (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    try? FileManager.default.removeItem(at: child)
                }
            }
        }.value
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
        precompositionFrameKeys[key] = (projectID, compositionID, revision, normalizedFrame, variant)
        indexPrecompositionFrame(projectID: projectID, compositionID: compositionID, revision: revision, frame: normalizedFrame, cacheVariant: variant)

        guard persistToDisk, isDiskCacheEnabled else { return }
        scheduleDiskWrite(image, projectID: projectID, key: key, destinationURL: url, compressionQuality: 0.82)
    }

    func cachedPrecompositionFrame(
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        frame: Int,
        cacheVariant: String = "default"
    ) -> UIImage? {
        let key = precompositionKey(projectID, compositionID, revision, frame, variant: normalizedCacheVariant(cacheVariant))
        let image = memory.object(forKey: key as NSString)
        if image != nil { touchMemoryKey(key) }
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
        if let image = memory.object(forKey: key as NSString) {
            touchMemoryKey(key)
            return image
        }
        guard isDiskCacheEnabled,
              let directory = precompositionDirectory(projectID: projectID, compositionID: compositionID, revision: revision, cacheVariant: variant) else { return nil }
        let url = directory.appendingPathComponent("\(normalizedFrame).jpg")
        let image = await Self.decodeImage(at: url, priority: .userInitiated)
        guard let image else { return nil }
        cacheMemory(image, forKey: key)
        precompositionFrameKeys[key] = (projectID, compositionID, revision, normalizedFrame, variant)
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

        let availableFrames = (precompositionFrameIndex[indexKey] ?? []).filter { candidateFrame in
            isDiskCacheEnabled || memory.object(forKey: precompositionKey(
                projectID, compositionID, revision, candidateFrame, variant: variant
            ) as NSString) != nil
        }
        guard let candidate = nearestIndexedFrame(in: availableFrames, atOrBefore: frame),
              frame >= candidate,
              frame - candidate <= max(maxDistance, 0),
              let image = await precompositionFrame(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                frame: candidate,
                cacheVariant: variant
              ) else { return nil }
        return (candidate, image)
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
        let memoryFrames = precompositionFrameKeys.compactMap { key, metadata -> Int? in
            guard metadata.projectID == projectID,
                  metadata.compositionID == compositionID,
                  metadata.revision == revision,
                  metadata.cacheVariant == variant,
                  memory.object(forKey: key as NSString) != nil else { return nil }
            return metadata.frame
        }
        let diskFrames: [Int]
        if includeDisk,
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
            diskFrames = isDiskCacheEnabled ? scannedFrames : []
        } else {
            diskFrames = []
        }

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
        if includeDisk, isDiskCacheEnabled {
            precompositionFrameIndex[indexKey] = Array(Set((precompositionFrameIndex[indexKey] ?? []) + diskFrames)).sorted()
            diskIndexedPrecompositionKeys.insert(indexKey)
        } else if !isDiskCacheEnabled {
            precompositionFrameIndex[indexKey] = memoryFrames.sorted()
        }
        return ranges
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

    func invalidatePrecomposition(projectID: UUID, compositionID: UUID, keeping revision: Int) {
        let staleKeys = precompositionFrameKeys.compactMap { key, metadata in
            metadata.projectID == projectID && metadata.compositionID == compositionID && metadata.revision != revision ? key : nil
        }
        for key in staleKeys {
            diskWriteTasks[key]?.writeTask.cancel()
            diskWriteTasks.removeValue(forKey: key)
            removeMemoryObject(forKey: key)
            precompositionFrameKeys.removeValue(forKey: key)
        }
        precompositionFrameIndex = precompositionFrameIndex.filter {
            $0.key.projectID != projectID || $0.key.compositionID != compositionID || $0.key.revision == revision
        }
        diskIndexedPrecompositionKeys = Set(diskIndexedPrecompositionKeys.filter {
            $0.projectID != projectID || $0.compositionID != compositionID || $0.revision == revision
        })
        guard let root = cacheRoot(projectID: projectID)?.appendingPathComponent("Precomps/\(compositionID.uuidString)", isDirectory: true) else { return }
        Task.detached(priority: .utility) {
            guard let versions = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
            for version in versions where version.lastPathComponent != "v\(revision)" {
                try? FileManager.default.removeItem(at: version)
            }
        }
    }

    func close(projectID: UUID) {
        // Project close releases transient state, not the reusable disk cache.
        // Detached writes already in progress are allowed to finish atomically.
        prefetchTask?.cancel()
        prefetchTask = nil
        clearMemory()
        mediaFrameKeys.removeAll()
        precompositionFrameKeys.removeAll()
        precompositionFrameIndex = precompositionFrameIndex.filter { $0.key.projectID != projectID }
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
        memory.removeAllObjects()
        memoryCosts.removeAll()
        memoryAccessOrder.removeAll()
    }

    func updateMemoryBudget(bytes: Int) {
        let budget = max(bytes, 1)
        memory.totalCostLimit = budget
        let scale = min(1, Double(budget) / Double(max(initialMemoryCostLimit, 1)))
        memory.countLimit = max(4, Int(Double(initialMemoryCountLimit) * scale))
        trimMemory(to: budget)
    }

    func trimMemory(to bytes: Int) {
        let budget = max(bytes, 0)
        memory.totalCostLimit = max(budget, 1)
        pruneEvictedMemoryAccounting()
        while memoryCostBytes > budget, !memoryAccessOrder.isEmpty {
            let oldestKey = memoryAccessOrder.removeFirst()
            memory.removeObject(forKey: oldestKey as NSString)
            memoryCosts.removeValue(forKey: oldestKey)
        }
    }

    private func touchMemoryKey(_ key: String) {
        memoryAccessOrder.removeAll { $0 == key }
        memoryAccessOrder.append(key)
    }

    private func pruneEvictedMemoryAccounting() {
        let staleKeys = memoryCosts.keys.filter { memory.object(forKey: $0 as NSString) == nil }
        for key in staleKeys {
            memoryCosts.removeValue(forKey: key)
            memoryAccessOrder.removeAll { $0 == key }
        }
    }

    private func cacheMemory(_ image: UIImage, forKey key: String) {
        pruneEvictedMemoryAccounting()
        let cost = imageCost(image)
        memory.setObject(image, forKey: key as NSString, cost: cost)
        memoryCosts[key] = cost
        touchMemoryKey(key)
    }

    private func removeMemoryObject(forKey key: String) {
        memory.removeObject(forKey: key as NSString)
        memoryCosts.removeValue(forKey: key)
        memoryAccessOrder.removeAll { $0 == key }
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
        precompositionFrameKeys.removeAll()
        precompositionFrameIndex.removeAll()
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
        let temporaryURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(writeID.uuidString).tmp")
        let writeTask = Task.detached(priority: .utility) {
            autoreleasepool {
                guard !Task.isCancelled, let data = image.jpegData(compressionQuality: compressionQuality),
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
        mediaFrameKeys[key] = (projectID, mediaID, frame)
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
                return UIImage(cgImage: cgImage)
            }
        }.value
    }

    private func prune(projectID: UUID, mediaID: UUID, keeping range: ClosedRange<Int>, pruneDisk: Bool = true) async {
        let staleKeys = mediaFrameKeys.compactMap { key, metadata in
            metadata.projectID == projectID && metadata.mediaID == mediaID && !range.contains(metadata.frame) ? key : nil
        }
        for key in staleKeys {
            diskWriteTasks[key]?.writeTask.cancel()
            diskWriteTasks.removeValue(forKey: key)
            removeMemoryObject(forKey: key)
            mediaFrameKeys.removeValue(forKey: key)
        }
        guard pruneDisk,
              let directory = cacheRoot(projectID: projectID)?.appendingPathComponent("MediaNV12/\(mediaID.uuidString)", isDirectory: true) else { return }
        let keepRange = range
        await Task.detached(priority: .utility) {
            guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return }
            while let file = enumerator.nextObject() as? URL {
                guard file.pathExtension.lowercased() == "jpg" else { continue }
                guard let frame = Int(file.deletingPathExtension().lastPathComponent) else {
                    try? FileManager.default.removeItem(at: file)
                    continue
                }
                if !keepRange.contains(frame) { try? FileManager.default.removeItem(at: file) }
            }
        }.value
    }

    private func cacheRoot(projectID: UUID) -> URL? {
        guard let caches = try? fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return caches.appendingPathComponent("Flow/TimelineFrames/\(projectID.uuidString)", isDirectory: true)
    }

    private func frameURL(projectID: UUID, mediaID: UUID, frame: Int, renderSize: CGSize) -> URL? {
        cacheRoot(projectID: projectID)?
            .appendingPathComponent("MediaNV12/\(mediaID.uuidString)/\(Int(renderSize.width))x\(Int(renderSize.height))", isDirectory: true)
            .appendingPathComponent("\(max(frame, 0)).jpg")
    }

    private func precompositionDirectory(projectID: UUID, compositionID: UUID, revision: Int, cacheVariant: String = "default") -> URL? {
        cacheRoot(projectID: projectID)?
            .appendingPathComponent("Precomps/\(compositionID.uuidString)/v\(max(revision, 0))/\(normalizedCacheVariant(cacheVariant))", isDirectory: true)
    }

    private func normalizedCacheVariant(_ value: String) -> String {
        value.range(of: "^[A-Za-z0-9._-]{1,192}$", options: .regularExpression) == nil ? "default" : value
    }

    private func normalizedRenderSize(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width.isFinite ? size.width.rounded(.up) : 1, 1), 16_384),
               height: min(max(size.height.isFinite ? size.height.rounded(.up) : 1, 1), 16_384))
    }

    private func memoryKey(projectID: UUID, mediaID: UUID, frame: Int, renderSize: CGSize) -> String {
        "\(projectID.uuidString)-\(mediaID.uuidString)-\(Int(renderSize.width))x\(Int(renderSize.height))-\(max(frame, 0))"
    }

    private func precompositionKey(_ projectID: UUID, _ compositionID: UUID, _ revision: Int, _ frame: Int, variant: String = "default") -> String {
        "\(projectID.uuidString)-precomp-\(compositionID.uuidString)-v\(revision)-\(variant)-f\(frame)"
    }

    private func imageCost(_ image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }
}
