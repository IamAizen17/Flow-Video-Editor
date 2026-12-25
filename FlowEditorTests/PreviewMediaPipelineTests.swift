import AVFoundation
import CoreImage
import CoreVideo
import Foundation
import UIKit
import XCTest
@testable import FlowEditor

final class PreviewMediaPipelineTests: XCTestCase {

    private func renderedPixel(_ image: CIImage) throws -> [Double] {
        let extent = image.extent.integral
        let width = max(Int(extent.width), 1)
        let height = max(Int(extent.height), 1)
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        guard let pixelBuffer else { throw NSError(domain: "PreviewMediaPipelineTests", code: Int(status)) }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        CIContext(options: [.workingColorSpace: colorSpace]).render(
            image,
            to: pixelBuffer,
            bounds: extent,
            colorSpace: colorSpace
        )
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw NSError(domain: "PreviewMediaPipelineTests", code: 2)
        }
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        return [
            Double(bytes[2]) / 255,
            Double(bytes[1]) / 255,
            Double(bytes[0]) / 255,
            Double(bytes[3]) / 255
        ]
    }
    func testVideoDecoderMapsRational2997FrameDuration() {
        let frameDuration = CMTime(value: 1_001, timescale: 30_000)
        let trackStart = CMTime(seconds: 2, preferredTimescale: 60_000)
        let presentationTime = CMTimeAdd(
            trackStart,
            CMTimeMultiply(frameDuration, multiplier: 300)
        )

        XCTAssertEqual(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: presentationTime,
                trackStartTime: trackStart,
                frameDuration: frameDuration
            ),
            300
        )
    }

    func testVideoDecoderMapsPresentationTimesRelativeToTrackStart() {
        let trackStart = CMTime(seconds: 1.5, preferredTimescale: 600)
        let presentationTime = CMTime(seconds: 2.0, preferredTimescale: 600)

        XCTAssertEqual(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: presentationTime,
                trackStartTime: trackStart,
                frameRate: 30
            ),
            15
        )
        XCTAssertNil(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: .invalid,
                trackStartTime: trackStart,
                frameRate: 30
            )
        )
        XCTAssertNil(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: presentationTime,
                trackStartTime: trackStart,
                frameRate: 0
            )
        )
    }

    func testCompositionFrameTimestampUsesCompositionRateNotSourceMinimumDuration() {
        let trackStart = CMTime(seconds: 2, preferredTimescale: 60_000)
        let compositionTarget = PreviewVideoFrameDecoder.compositionPresentationTime(
            for: 30,
            trackStartTime: trackStart,
            frameRate: 30
        )

        XCTAssertEqual(compositionTarget, CMTime(seconds: 3, preferredTimescale: 60_000))
        XCTAssertEqual(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: compositionTarget ?? .invalid,
                trackStartTime: trackStart,
                frameRate: 30
            ),
            30
        )
    }

    func testPresentationTimestampMapsHigherRateSourceIntoCompositionFrames() {
        let trackStart = CMTime(seconds: 1.25, preferredTimescale: 90_000)
        let sourcePresentationTime = CMTimeAdd(
            trackStart,
            CMTime(value: 3, timescale: 90)
        )

        XCTAssertEqual(
            PreviewVideoFrameDecoder.sourceFrameIndex(
                for: sourcePresentationTime,
                trackStartTime: trackStart,
                frameRate: 30
            ),
            1
        )
    }

    @MainActor
    func testClosingProjectPreservesDiskBackedMediaFrames() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let mediaID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
            UIColor.red.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }

        await cache.cacheMediaFrame(
            image,
            projectID: projectID,
            mediaID: mediaID,
            frame: 7,
            renderSize: CGSize(width: 24, height: 24),
            persistToDisk: true
        )
        await cache.waitForPendingDiskWrites(projectID: projectID)
        cache.close(projectID: projectID)
        XCTAssertNil(cache.cachedMediaFrame(
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: 7,
            renderSize: CGSize(width: 24, height: 24)
        ), "Closing a project must clear its transient memory cache.")

        let restored = await cache.image(
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: 7,
            renderSize: CGSize(width: 24, height: 24)
        )
        XCTAssertNotNil(restored)
    }

    func testAutoPreviewQualityDropsAfterShortOverloadWindow() {
        let controller = PreviewQualityController()
        let initial = controller.dimension()
        for _ in 0..<12 {
            controller.record(renderDuration: 0.05, frameRate: 60)
        }
        if initial > 270 {
            XCTAssertLessThan(controller.dimension(), initial)
        } else {
            XCTAssertEqual(controller.dimension(), initial)
        }
    }

    func testAutoPreviewQualityDoesNotLoseOverloadSignalToOccasionalFastFrames() {
        let controller = PreviewQualityController()
        let initial = controller.dimension()
        for index in 0..<32 {
            controller.record(renderDuration: index.isMultiple(of: 4) ? 0.002 : 0.05, frameRate: 30)
        }
        if initial > 270 {
            XCTAssertLessThan(controller.dimension(), initial)
        } else {
            XCTAssertEqual(controller.dimension(), initial)
        }
    }

    func testAutoPreviewCacheVariantRemainsStableWhenRenderScaleChanges() throws {
        var project = EditorProject.make(name: "Auto Preview Cache Identity")
        let composition = try XCTUnwrap(project.compositions.first)
        project.previewSettings.quality = "Auto"

        let lowerResolution = TimelineFrameCompositor.cacheVariant(
            for: composition,
            project: project,
            renderScaleOverride: 0.25
        )
        let higherResolution = TimelineFrameCompositor.cacheVariant(
            for: composition,
            project: project,
            renderScaleOverride: 0.5
        )

        XCTAssertEqual(lowerResolution, higherResolution)
        XCTAssertTrue(lowerResolution.hasPrefix("auto-"))
    }

    func testSixteenthQualityUsesDistinctCacheVariantDimensions() throws {
        var project = EditorProject.make(name: "Preview Cache Identity")
        let composition = try XCTUnwrap(project.compositions.first)

        project.previewSettings.quality = "1/16"
        let sixteenth = TimelineFrameCompositor.cacheVariant(for: composition, project: project)

        project.previewSettings.quality = "Eighth"
        let eighth = TimelineFrameCompositor.cacheVariant(for: composition, project: project)

        XCTAssertNotEqual(sixteenth, eighth)
        let longestEdge = max(CGFloat(composition.width), CGFloat(composition.height))
        let expectedWidth = max(Int(CGFloat(composition.width) * min(1, 67.5 / longestEdge)), 1)
        let expectedHeight = max(Int(CGFloat(composition.height) * min(1, 67.5 / longestEdge)), 1)
        XCTAssertTrue(sixteenth.hasPrefix("w\(expectedWidth)-h\(expectedHeight)"))
    }

    @MainActor
    func testDiskCacheSettingDisablesPersistenceButKeepsMemoryFrames() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
            UIColor.blue.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }

        cache.configure(projectID: projectID, diskCacheEnabled: false)
        await cache.cachePrecompositionFrame(image, projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 3, cacheVariant: "disk-toggle-test", persistToDisk: true)
        XCTAssertNotNil(cache.cachedPrecompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 3, cacheVariant: "disk-toggle-test"))

        cache.close(projectID: projectID)
        cache.configure(projectID: projectID, diskCacheEnabled: false)
        let disabledDiskRead = await cache.precompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 3, cacheVariant: "disk-toggle-test")
        XCTAssertNil(disabledDiskRead)

        cache.setDiskCacheEnabled(true)
        await cache.cachePrecompositionFrame(image, projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 3, cacheVariant: "disk-toggle-test", persistToDisk: true)
        await cache.waitForPendingDiskWrites(projectID: projectID)
        cache.close(projectID: projectID)
        cache.configure(projectID: projectID, diskCacheEnabled: true)
        let restoredDiskFrame = await cache.precompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 3, cacheVariant: "disk-toggle-test")
        XCTAssertNotNil(restoredDiskFrame)
    }

    @MainActor
    func testCompositionPreviewFrameStoreRejectsOutOfOrderFrames() throws {
        let store = CompositionPreviewFrameStore()
        var first: CVPixelBuffer?
        var second: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 4,
            kCVPixelBufferHeightKey as String: 4,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 4, 4, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &first), kCVReturnSuccess)
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 4, 4, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &second), kCVReturnSuccess)
        guard let first, let second else { throw NSError(domain: "PreviewMediaPipelineTests", code: 1) }

        store.publish(second, frameIndex: 2, identityKey: "composition-a", sequence: 2)
        store.publish(first, frameIndex: 1, identityKey: "composition-a", sequence: 1)

        XCTAssertEqual(store.frame?.frameIndex, 2)
        XCTAssertEqual(store.frame?.sequence, 2)
        XCTAssertEqual(store.frame?.identityKey, "composition-a")
    }

    @MainActor
    func testDiskCacheToggleRebuildsNearestFrameIndex() async throws {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
            UIColor.cyan.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }

        cache.configure(projectID: projectID, diskCacheEnabled: true)
        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 7,
            cacheVariant: "nearest-toggle-test",
            persistToDisk: true
        )
        await cache.waitForPendingDiskWrites(projectID: projectID)
        cache.close(projectID: projectID)

        cache.configure(projectID: projectID, diskCacheEnabled: true)
        let diskFrame = await cache.nearestPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            atOrBefore: 7,
            cacheVariant: "nearest-toggle-test"
        )
        XCTAssertEqual(diskFrame?.frame, 7)

        cache.clearMemory()
        cache.setDiskCacheEnabled(false)
        let disabledFrame = await cache.nearestPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            atOrBefore: 7,
            cacheVariant: "nearest-toggle-test"
        )
        XCTAssertNil(disabledFrame)

        cache.setDiskCacheEnabled(true)
        let restoredFrame = await cache.nearestPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            atOrBefore: 7,
            cacheVariant: "nearest-toggle-test"
        )
        XCTAssertEqual(restoredFrame?.frame, 7)
    }

    func testPreviewQualityMapsSixteenthToTheRequestedResolution() {
        XCTAssertEqual(TimelineFrameCompositor.previewDimension(for: "1/16", autoDimension: 540), 67.5)
        XCTAssertEqual(TimelineFrameCompositor.previewDimension(for: "Eighth", autoDimension: 540), 135)
        XCTAssertEqual(TimelineFrameCompositor.previewDimension(for: "Auto", autoDimension: 540), 540)
    }

    func testProxyEligibilityIncludes1080pAndHighBitrateSources() {
        XCTAssertTrue(PreviewProxyService.shouldGenerate(width: 1920, height: 1080, estimatedBitrate: 8_000_000))
        XCTAssertTrue(PreviewProxyService.shouldGenerate(width: 1080, height: 1920, estimatedBitrate: 8_000_000))
        XCTAssertTrue(PreviewProxyService.shouldGenerate(width: 1280, height: 720, estimatedBitrate: 20_000_000))
        XCTAssertFalse(PreviewProxyService.shouldGenerate(width: 1280, height: 720, estimatedBitrate: 19_999_999))
    }
    func testPreviewProxyIsUsedOnlyWhenItCanMatchRequestedPreviewResolution() {
        let settings = EditorPreviewSettings(quality: "Half", useVideoProxies: true)
        XCTAssertFalse(TimelineFrameCompositor.shouldUsePreviewProxy(enabled: true, settings: settings, renderSize: CGSize(width: 1_080, height: 608)))
        XCTAssertTrue(TimelineFrameCompositor.shouldUsePreviewProxy(enabled: true, settings: settings, renderSize: CGSize(width: 960, height: 540)))
        XCTAssertTrue(TimelineFrameCompositor.shouldUsePreviewProxy(enabled: true, settings: settings, renderSize: CGSize(width: 540, height: 960)))
        XCTAssertFalse(TimelineFrameCompositor.shouldUsePreviewProxy(enabled: false, settings: settings, renderSize: CGSize(width: 540, height: 960)))
        XCTAssertFalse(TimelineFrameCompositor.shouldUsePreviewProxy(enabled: true, settings: EditorPreviewSettings(quality: "Half", useVideoProxies: false), renderSize: CGSize(width: 540, height: 960)))
    }

    func testProxyToggleDefaultsOnAndMigratesLegacySettings() throws {
        XCTAssertTrue(EditorPreviewSettings().useVideoProxies)
        let legacy = Data(#"{"quality":"Half"}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(EditorPreviewSettings.self, from: legacy).useVideoProxies)
    }
    func testProxySelectionFallsBackAndExportKeepsOriginal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root), projectID = UUID()
        let mediaDir = try repository.mediaDirectory(for: projectID)
        let original = mediaDir.appendingPathComponent("source.mov")
        try Data([1,2,3]).write(to: original)
        var media = MediaAsset(originalName: "Source.mov", relativePath: "Media/source.mov", kind: .video)
        XCTAssertEqual(try repository.previewMediaURL(for: media, projectID: projectID, useProxy: true), original)
        let proxy = try repository.previewProxyDestinationURL(for: media, projectID: projectID)
        try Data([4,5,6]).write(to: proxy)
        media.previewProxyPath = "Proxies/\(media.id.uuidString).mp4"
        XCTAssertEqual(try repository.previewMediaURL(for: media, projectID: projectID, useProxy: true), proxy)
        XCTAssertEqual(try repository.previewMediaURL(for: media, projectID: projectID, useProxy: false), original)
        XCTAssertEqual(try repository.mediaURL(for: media, projectID: projectID), original)
    }
    func testFullPreviewQualityNeverUsesReducedResolutionProxy() {
        var settings = EditorPreviewSettings()
        settings.useVideoProxies = true
        settings.quality = "Full"
        XCTAssertFalse(TimelineFrameCompositor.shouldUsePreviewProxy(
            enabled: true,
            settings: settings,
            renderSize: CGSize(width: 540, height: 960)
        ))

        settings.quality = "Half"
        XCTAssertTrue(TimelineFrameCompositor.shouldUsePreviewProxy(
            enabled: true,
            settings: settings,
            renderSize: CGSize(width: 540, height: 960)
        ))
        settings.quality = "Auto"
        XCTAssertTrue(TimelineFrameCompositor.shouldUsePreviewProxy(
            enabled: true,
            settings: settings,
            renderSize: CGSize(width: 540, height: 960)
        ))
        settings.useVideoProxies = false
        XCTAssertFalse(TimelineFrameCompositor.shouldUsePreviewProxy(
            enabled: true,
            settings: settings,
            renderSize: CGSize(width: 540, height: 960)
        ))
    }

    func testDecodedFrameRingTrimsToAChangedByteBudget() {
        var ring = PreviewDecodedFrameRing<String>(maximumFrameCount: 8, maximumByteCount: 20)
        ring.insert("first", forKey: "first", cost: 6)
        ring.insert("second", forKey: "second", cost: 6)
        ring.insert("third", forKey: "third", cost: 6)

        XCTAssertEqual(ring.memoryCostBytes, 18)
        ring.trim(to: 6)
        XCTAssertEqual(ring.memoryCostBytes, 6)
        XCTAssertNil(ring.frame(forKey: "first"))
        XCTAssertNil(ring.frame(forKey: "second"))
        XCTAssertEqual(ring.frame(forKey: "third"), "third")
    }

    func testDecodedFrameRingReusesBackwardFramesAndEvictsLeastRecentlyUsed() {
        var ring = PreviewDecodedFrameRing<String>(maximumFrameCount: 3, maximumByteCount: 8)
        ring.insert("frame-0", forKey: "0", cost: 4)
        ring.insert("frame-1", forKey: "1", cost: 4)

        XCTAssertEqual(ring.frame(forKey: "0"), "frame-0")
        ring.insert("frame-2", forKey: "2", cost: 4)

        XCTAssertEqual(ring.count, 2)
        XCTAssertNil(ring.frame(forKey: "1"))
        XCTAssertEqual(ring.frame(forKey: "0"), "frame-0")
        XCTAssertEqual(ring.frame(forKey: "2"), "frame-2")
    }

    func testNV12DecoderMatchesPreferredTransformImageGenerator() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowSourceOrientation-\\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let imageFormat = UIGraphicsImageRendererFormat()
        imageFormat.scale = 1
        imageFormat.opaque = true
        let sourceImage = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32), format: imageFormat).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.red.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
            context.setFillColor(UIColor.green.cgColor)
            context.fill(CGRect(x: 32, y: 0, width: 32, height: 16))
            context.setFillColor(UIColor.blue.cgColor)
            context.fill(CGRect(x: 0, y: 16, width: 32, height: 16))
            context.setFillColor(UIColor.yellow.cgColor)
            context.fill(CGRect(x: 32, y: 16, width: 32, height: 16))
        }
        let sourceCGImage = try XCTUnwrap(sourceImage.cgImage)
        let videoURL = root.appendingPathComponent("rotated-source.mp4")
        let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 32,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000]
        ])
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 32,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
        )
        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        XCTAssertTrue(writer.startWriting(), writer.error?.localizedDescription ?? "Writer failed to start.")
        writer.startSession(atSourceTime: .zero)
        var optionalBuffer: CVPixelBuffer?
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &optionalBuffer), kCVReturnSuccess)
        try CompositionPixelBufferConverter.draw(sourceCGImage, into: try XCTUnwrap(optionalBuffer))
        XCTAssertTrue(adaptor.append(try XCTUnwrap(optionalBuffer), withPresentationTime: .zero))
        input.markAsFinished()
        await withCheckedContinuation { continuation in writer.finishWriting { continuation.resume() } }
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "Writer failed.")

        let asset = AVURLAsset(url: videoURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(videoTracks.first)
        let preferredTransform = try await track.load(.preferredTransform)
        XCTAssertNotEqual(preferredTransform, .identity)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 64, height: 64)
        let generated = try await generator.image(at: .zero)
        let decoder = PreviewVideoFrameDecoder()
        let decodedImage = await decoder.image(
            at: videoURL,
            frame: 0,
            frameRate: 1,
            maximumSize: CGSize(width: 64, height: 64)
        )
        let decoded = try XCTUnwrap(decodedImage)
        let scaledDecodedImage = await decoder.image(at: videoURL, frame: 0, frameRate: 1, maximumSize: CGSize(width: 16, height: 16))
        let scaledImage = try XCTUnwrap(scaledDecodedImage)
        XCTAssertLessThanOrEqual(scaledImage.cgImage?.width ?? Int.max, 16)
        XCTAssertLessThanOrEqual(scaledImage.cgImage?.height ?? Int.max, 16)
        let referenceImage = UIImage(cgImage: generated.image)
        XCTAssertEqual(decoded.cgImage?.width, referenceImage.cgImage?.width)
        XCTAssertEqual(decoded.cgImage?.height, referenceImage.cgImage?.height)

        func sample(_ image: UIImage, x: Int, y: Int) throws -> [Int] {
            let cgImage = try XCTUnwrap(image.cgImage)
            let width = cgImage.width
            let height = cgImage.height
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                [
                    kCVPixelBufferCGImageCompatibilityKey as String: true,
                    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
                ] as CFDictionary,
                &buffer
            ), kCVReturnSuccess)
            let pixelBuffer = try XCTUnwrap(buffer)
            CIContext(options: [.cacheIntermediates: false]).render(CIImage(cgImage: cgImage), to: pixelBuffer)
            XCTAssertEqual(CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly), kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
            let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixelBuffer)).assumingMemoryBound(to: UInt8.self)
            let offset = y * CVPixelBufferGetBytesPerRow(pixelBuffer) + x * 4
            return [Int(bytes[offset + 2]), Int(bytes[offset + 1]), Int(bytes[offset])]
        }

        let width = try XCTUnwrap(decoded.cgImage?.width)
        let height = try XCTUnwrap(decoded.cgImage?.height)
        for (x, y) in [(width / 4, height / 4), (width * 3 / 4, height / 4),
                       (width / 4, height * 3 / 4), (width * 3 / 4, height * 3 / 4)] {
            let decodedPixel = try sample(decoded, x: x, y: y)
            let generatedPixel = try sample(referenceImage, x: x, y: y)
            for channel in 0..<3 {
                XCTAssertLessThanOrEqual(abs(decodedPixel[channel] - generatedPixel[channel]), 20)
            }
        }
    }

    func testProjectPackageDoesNotPersistProxyCachePaths() throws {
        var project = EditorProject.make(name: "Proxy Package")
        var media = MediaAsset(originalName: "Source.mov", relativePath: "Media/source.mov", kind: .video)
        media.previewProxyPath = "Proxies/\(media.id.uuidString).mp4"
        project.media = [media]
        let package = try ProjectPackageService.encode(
            project: project,
            includeMedia: true,
            mediaFiles: [ProjectPackageMedia(relativePath: "Media/source.mov", data: Data([1, 2, 3]))]
        )
        XCTAssertNil(try ProjectPackageService.decode(package).project.media.first?.previewProxyPath)
    }

    @MainActor
    func testNestedPrecompositionCacheSeparatesCompositionAndRevisionIdentity() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let nestedCompositionID = UUID()
        let siblingCompositionID = UUID()
        func image(_ size: CGFloat, color: UIColor) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
                color.setFill()
                context.cgContext.fill(CGRect(x: 0, y: 0, width: size, height: size))
            }
        }

        await cache.cachePrecompositionFrame(
            image(24, color: .red),
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        )
        await cache.cachePrecompositionFrame(
            image(16, color: .green),
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 2,
            frame: 6,
            cacheVariant: "nested-identity"
        )
        await cache.cachePrecompositionFrame(
            image(8, color: .blue),
            projectID: projectID,
            compositionID: siblingCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        )

        XCTAssertEqual(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        )?.size.width, 24)
        XCTAssertEqual(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 2,
            frame: 6,
            cacheVariant: "nested-identity"
        )?.size.width, 16)
        XCTAssertEqual(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: siblingCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        )?.size.width, 8)

        await cache.retainPrecompositionFrames(
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 2,
            keeping: 0...12,
            cacheVariant: "nested-identity",
            pruneDisk: false
        )
        XCTAssertNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        ))
        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: nestedCompositionID,
            revision: 2,
            frame: 6,
            cacheVariant: "nested-identity"
        ))
        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: siblingCompositionID,
            revision: 1,
            frame: 6,
            cacheVariant: "nested-identity"
        ))
    }

    func testExplicitExportScaleIsIndependentOfPreviewQuality() {
        let compositionSize = CGSize(width: 1920, height: 1080)
        let outputSize = CGSize(width: 1920, height: 1080)

        let lowPreviewScale = TimelineFrameCompositor.resolvedRenderScale(
            compositionSize: compositionSize,
            outputSize: outputSize,
            renderScaleOverride: 1,
            previewDimension: 67.5
        )
        let highPreviewScale = TimelineFrameCompositor.resolvedRenderScale(
            compositionSize: compositionSize,
            outputSize: outputSize,
            renderScaleOverride: 1,
            previewDimension: 1920
        )

        XCTAssertEqual(lowPreviewScale, 1, accuracy: 0.0001)
        XCTAssertEqual(highPreviewScale, 1, accuracy: 0.0001)
        XCTAssertEqual(lowPreviewScale, highPreviewScale, accuracy: 0.0001)
    }

    func testBlendModesProduceDistinctExpectedPixelRelationships() throws {
        let compositor = TimelineFrameCompositor()
        let bounds = CGRect(x: 0, y: 0, width: 2, height: 2)
        let foreground = CIImage(color: CIColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1)).cropped(to: bounds)
        let background = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6, alpha: 1)).cropped(to: bounds)

        for mode in TimelineBlendMode.allCases {
            let output = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: mode, bounds: bounds))
            XCTAssertEqual(output.count, 4, "mode: \(mode)")
            XCTAssertTrue(output.allSatisfy(\.isFinite), "mode: \(mode)")
        }

        let normal = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: .normal, bounds: bounds))
        let multiply = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: .multiply, bounds: bounds))
        let screen = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: .screen, bounds: bounds))
        let overlay = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: .overlay, bounds: bounds))
        let difference = try renderedPixel(compositor.blendLayer(foreground, over: background, mode: .difference, bounds: bounds))

        for channel in 0..<3 {
            XCTAssertLessThan(multiply[channel], normal[channel])
            XCTAssertGreaterThan(screen[channel], normal[channel])
        }
        XCTAssertNotEqual(overlay, normal)
        XCTAssertNotEqual(difference, normal)
    }

    func testAlphaAndLumaMattesApplyInvertedAndNonInvertedModes() throws {
        let compositor = TimelineFrameCompositor()
        let bounds = CGRect(x: 0, y: 0, width: 2, height: 2)
        let foreground = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 1)).cropped(to: bounds)
        let alphaMatte = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 0.25)).cropped(to: bounds)
        let blackLumaMatte = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: bounds)

        let alpha = try renderedPixel(compositor.applyMatte(foreground, matte: alphaMatte, mode: .alpha, bounds: bounds))
        let alphaInverted = try renderedPixel(compositor.applyMatte(foreground, matte: alphaMatte, mode: .alphaInverted, bounds: bounds))
        let luma = try renderedPixel(compositor.applyMatte(foreground, matte: blackLumaMatte, mode: .luma, bounds: bounds))
        let lumaInverted = try renderedPixel(compositor.applyMatte(foreground, matte: blackLumaMatte, mode: .lumaInverted, bounds: bounds))

        XCTAssertGreaterThan(alpha[3], 0)
        XCTAssertLessThan(alpha[3], alphaInverted[3])
        XCTAssertLessThan(luma[3], lumaInverted[3])
        XCTAssertGreaterThan(lumaInverted[3], 0.9)
    }

}
