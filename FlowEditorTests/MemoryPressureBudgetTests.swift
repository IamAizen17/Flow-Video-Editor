import XCTest
import Metal
import CoreVideo
import UIKit
@testable import FlowEditor

final class MemoryPressureBudgetTests: XCTestCase {
    private let megabyte = 1_024 * 1_024

    func testFallbackPreservesExistingDeviceClassBudgets() {
        let lowMemory = MemoryCacheBudgets.fallback(physicalMemory: 4 * 1_024 * 1_024 * 1_024)
        XCTAssertEqual(lowMemory.previewFrameBytes, 40 * megabyte)
        XCTAssertEqual(lowMemory.decodedFrameBytes, 24 * megabyte)
        XCTAssertEqual(lowMemory.metalTextureBytes, 32 * megabyte)
        XCTAssertEqual(
            lowMemory.previewFrameBytes + lowMemory.decodedFrameBytes + lowMemory.metalTextureBytes,
            96 * megabyte
        )

        let highMemory = MemoryCacheBudgets.fallback(physicalMemory: 6 * 1_024 * 1_024 * 1_024)
        XCTAssertEqual(highMemory.previewFrameBytes, 72 * megabyte)
        XCTAssertEqual(highMemory.decodedFrameBytes, 48 * megabyte)
        XCTAssertEqual(highMemory.metalTextureBytes, 64 * megabyte)
    }

    func testWarningAndCriticalPressureReduceEveryCacheBudget() {
        let normal = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 2 * 1_024 * 1_024 * 1_024,
            pressure: .normal
        )
        let warning = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 2 * 1_024 * 1_024 * 1_024,
            pressure: .warning
        )
        let critical = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 2 * 1_024 * 1_024 * 1_024,
            pressure: .critical
        )

        XCTAssertLessThan(warning.previewFrameBytes, normal.previewFrameBytes)
        XCTAssertLessThan(warning.decodedFrameBytes, normal.decodedFrameBytes)
        XCTAssertLessThan(warning.metalTextureBytes, normal.metalTextureBytes)
        XCTAssertLessThan(critical.previewFrameBytes, warning.previewFrameBytes)
        XCTAssertLessThan(critical.decodedFrameBytes, warning.decodedFrameBytes)
        XCTAssertLessThan(critical.metalTextureBytes, warning.metalTextureBytes)
    }

    func testAvailableMemoryDoesNotFeedBackIntoCacheBudgets() {
        let ample = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 2 * 1_024 * 1_024 * 1_024
        )
        let constrained = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 400 * megabyte
        )

        XCTAssertEqual(constrained, ample)
    }

    func testZeroAvailableMemoryDoesNotChangeThePhysicalDeviceBudget() {
        let exhausted = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 0
        )
        let ample = MemoryCacheBudgets.live(
            physicalMemory: 6 * 1_024 * 1_024 * 1_024,
            availableMemoryBytes: 2 * 1_024 * 1_024 * 1_024
        )

        XCTAssertEqual(exhausted, ample)
        XCTAssertGreaterThanOrEqual(exhausted.previewFrameBytes, 2 * megabyte)
    }

    func testCacheUsageReportsCombinedOccupancy() {
        let usage = MemoryCacheUsage(
            previewFrameBytes: 10 * megabyte,
            decodedFrameBytes: 5 * megabyte,
            metalTextureBytes: 7 * megabyte
        )
        XCTAssertEqual(usage.totalBytes, 22 * megabyte)
    }

    func testPreviewAndFinalMetalWorkingFormatsPreserveHalfFloatPrecision() {
        XCTAssertEqual(MetalTextureQuality.preview.pixelFormat, .rgba16Float)
        XCTAssertEqual(MetalTextureQuality.final.pixelFormat, .rgba16Float)
    }
}

@MainActor
final class MemoryPressureMonitorLifecycleTests: XCTestCase {
    func testExportLeasePreparesAndRestoresRegisteredEditorResources() {
        let monitor = MemoryPressureMonitor.shared
        var didPrepare = false
        var didRestore = false

        let registration = monitor.register(MemoryPressureParticipant(
            applyBudgets: { _ in },
            handleWarning: {},
            handleCritical: {},
            prepareForExport: { didPrepare = true },
            restoreAfterExport: { didRestore = true },
            purgePreviewCaches: {},
            purgeAllCaches: { await Task.yield() },
            cacheUsage: { .zero }
        ))

        let lease = monitor.prepareForExport()
        XCTAssertTrue(didPrepare)
        XCTAssertTrue(monitor.isPreparingForExport)

        monitor.restoreAfterExport(lease)
        XCTAssertTrue(didRestore)
        XCTAssertFalse(monitor.isPreparingForExport)
        monitor.unregister(registration)
    }
}

final class MetalTexturePoolBudgetTests: XCTestCase {
    func testAcquireRemovesTextureFromPoolAndBudgetTrimReleasesPooledTextures() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal is unavailable on this test device.")
        }
        let pool = MetalTexturePool(device: device, maximumPooledTextures: 2, maximumPooledBytes: 1_024 * 1_024)
        let texture = try XCTUnwrap(pool.acquire(width: 32, height: 32, pixelFormat: .bgra8Unorm))
        pool.recycle(texture)
        XCTAssertGreaterThan(pool.pooledByteCount, 0)

        let reused = try XCTUnwrap(pool.acquire(width: 32, height: 32, pixelFormat: .bgra8Unorm))
        XCTAssertTrue(reused === texture)
        XCTAssertEqual(pool.pooledByteCount, 0)

        pool.recycle(reused)
        pool.updateMemoryBudget(maximumPooledBytes: 0)
        XCTAssertEqual(pool.pooledByteCount, 0)
    }
}

@MainActor
final class FrameCacheBudgetTests: XCTestCase {
    func testPreviewFrameCacheTracksAndTrimsMemory() async throws {
        let cache = PreviewFrameCache()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
            UIColor.red.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        await cache.cachePrecompositionFrame(
            image,
            projectID: UUID(),
            compositionID: UUID(),
            revision: 0,
            frame: 0,
            persistToDisk: false
        )
        XCTAssertGreaterThan(cache.memoryCostBytes, 0)
        cache.trimMemory(to: 0)
        XCTAssertEqual(cache.memoryCostBytes, 0)
    }

    func testRevisionAdvancePreservesFramesOutsideDirtyIntervals() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { context in
            UIColor.blue.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        for frame in [4, 104] {
            await cache.cachePrecompositionFrame(
                image,
                projectID: projectID,
                compositionID: compositionID,
                revision: 1,
                frame: frame,
                cacheVariant: "revision-rebase-test",
                persistToDisk: false
            )
        }

        await cache.advancePrecompositionRevision(
            projectID: projectID,
            compositionID: compositionID,
            fromRevision: 1,
            toRevision: 2,
            dirtyRanges: [100..<110]
        )

        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 2,
            frame: 4,
            cacheVariant: "revision-rebase-test"
        ))
        XCTAssertNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 2,
            frame: 104,
            cacheVariant: "revision-rebase-test"
        ))
    }

    func testMediaPixelBufferCachePreservesPreferredTrackTransform() throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let mediaID = UUID()
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 16,
            kCVPixelBufferHeightKey as String: 16,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        XCTAssertEqual(
            CVPixelBufferCreate(kCFAllocatorDefault, 16, 16, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer),
            kCVReturnSuccess
        )
        let source = try XCTUnwrap(buffer)
        let transform = CGAffineTransform(rotationAngle: .pi / 2)
        cache.cacheMediaPixelBuffer(
            source,
            preferredTransform: transform,
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: 8,
            renderSize: CGSize(width: 16, height: 16)
        )

        let cached = try XCTUnwrap(cache.cachedMediaPixelBuffer(
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: 8,
            renderSize: CGSize(width: 16, height: 16)
        ))
        XCTAssertEqual(CVPixelBufferGetWidth(cached.pixelBuffer), 16)
        XCTAssertEqual(cached.preferredTransform, transform)
    }

    func testMovingPreRenderWindowDoesNotDeleteReusableFrames() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { context in
            UIColor.green.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 4,
            cacheVariant: "retention-test",
            persistToDisk: false
        )
        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 104,
            cacheVariant: "retention-test",
            persistToDisk: false
        )
        await cache.retainPrecompositionFrames(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            keeping: 100...110,
            cacheVariant: "retention-test",
            pruneDisk: true
        )

        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 4,
            cacheVariant: "retention-test"
        ))
        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 104,
            cacheVariant: "retention-test"
        ))
    }

    func testPixelBufferPreviewCacheReturnsTheOriginalIOSurfaceBuffer() throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 16,
            kCVPixelBufferHeightKey as String: 16,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        XCTAssertEqual(
            CVPixelBufferCreate(kCFAllocatorDefault, 16, 16, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer),
            kCVReturnSuccess
        )
        let source = try XCTUnwrap(buffer)
        cache.cachePrecompositionPixelBuffer(
            source,
            projectID: projectID,
            compositionID: compositionID,
            revision: 3,
            frame: 12,
            cacheVariant: "iosurface-test"
        )
        let cached = try XCTUnwrap(cache.cachedPrecompositionPixelBuffer(
            projectID: projectID,
            compositionID: compositionID,
            revision: 3,
            frame: 12,
            cacheVariant: "iosurface-test"
        ))
        XCTAssertTrue(cached === source)
        XCTAssertGreaterThan(cache.memoryCostBytes, 0)
    }

    func testDiskCacheToggleStopsReadsWithoutDeletingPersistedFrames() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let cacheRoot = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent("Flow/TimelineFrames/\(projectID.uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheRoot) }

        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
            UIColor.blue.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 12,
            persistToDisk: true
        )
        await cache.waitForPendingWrites()
        cache.clearMemory()

        let restoredFromDisk = await cache.precompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 12
        )
        XCTAssertNotNil(restoredFromDisk)

        cache.clearMemory()
        cache.setDiskCacheEnabled(false)
        let blockedWhileDisabled = await cache.precompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 12
        )
        XCTAssertNil(blockedWhileDisabled)

        cache.setDiskCacheEnabled(true)
        let restoredAfterReenable = await cache.precompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 12
        )
        XCTAssertNotNil(restoredAfterReenable)
    }

    func testDecodedFrameCacheTracksAndTrimsPixelBufferCost() throws {
        let cache = DecodedFrameCache()
        var optionalBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 32,
            kCVPixelBufferHeightKey as String: 32,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        XCTAssertEqual(
            CVPixelBufferCreate(kCFAllocatorDefault, 32, 32, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &optionalBuffer),
            kCVReturnSuccess
        )
        let buffer = try XCTUnwrap(optionalBuffer)
        let cost = CVPixelBufferGetDataSize(buffer)
        cache.insert(buffer, for: 0)
        cache.insert(buffer, for: 1)
        XCTAssertEqual(cache.memoryCostBytes, cost * 2)

        cache.updateMemoryBudget(bytes: cost)
        XCTAssertLessThanOrEqual(cache.memoryCostBytes, cost)
    }
}
