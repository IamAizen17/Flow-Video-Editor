import AVFoundation
import CoreImage
import Foundation
import UIKit
import ImageIO
import os

extension TimelineFrameCompositor {
    func previewDimension(for quality: String) -> CGFloat {
        Self.previewDimension(for: quality, autoDimension: previewQualityController.dimension())
    }

    func image(
        for layer: TimelineLayer,
        localFrame: Int,
        composition: TimelineComposition,
        project: EditorProject,
        repository: ProjectRepository,
        cache: PreviewFrameCache,
        depth: Int,
        requestID: UUID,
        renderScale: CGFloat,
        usePrecompositionCache: Bool,
        isRealTimePlayback: Bool,
        textureQuality: MetalTextureQuality,
        usePreviewProxies: Bool
    ) async -> CIImage? {
        switch layer.source {
        case .media:
            guard let mediaID = layer.sourceMediaID,
                  let asset = project.media.first(where: { $0.id == mediaID }) else { return nil }
            let renderSize = CGSize(
                width: max(CGFloat(composition.width) * renderScale, 1),
                height: max(CGFloat(composition.height) * renderScale, 1)
            )
            let useProxy = Self.shouldUsePreviewProxy(
                enabled: usePreviewProxies,
                settings: project.previewSettings,
                renderSize: renderSize
            )
            guard let url = try? repository.previewMediaURL(for: asset, projectID: project.id, useProxy: useProxy) else { return nil }
            switch asset.kind {
            case .image:
                let attributes = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
                let fileSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let key = "image-\(mediaID.uuidString)-\(url.path)-\(Int(renderSize.width))x\(Int(renderSize.height))-\(fileSize)-\(modified)"
                if let cached = rasterLayerCache.object(forKey: key as NSString) { return CIImage(image: cached) }
                let decodeSize = sourceRenderSize(for: composition, renderScale: renderScale)
                let decoded = await Self.decodeImageThumbnail(at: url, maximumPixelSize: Int(max(decodeSize.width, decodeSize.height).rounded(.up)))
                guard requestCoordinator.isCurrent(requestID), let decoded else { return nil }
                rasterLayerCache.setObject(decoded, forKey: key as NSString, cost: Self.imageCost(decoded))
                return CIImage(image: decoded)
            case .video:
                let remapEvaluator: TimelineGraphEngine.Evaluator?
                if let keyframes = layer.timeRemapKeyframes, !keyframes.isEmpty {
                    remapEvaluator = TimelineGraphEngine.compiledEvaluator(
                        compositionID: composition.id,
                        compositionRevision: composition.revision,
                        layerID: layer.id,
                        property: "timeRemap",
                        keyframes: keyframes,
                        fallback: [0]
                    )
                } else {
                    remapEvaluator = nil
                }
                guard let sample = TimelineFrameScheduler.sourceFrameSample(
                    for: layer,
                    at: localFrame + layer.startFrame,
                    compiledTimeRemapEvaluator: remapEvaluator
                ) else { return nil }
                let maximumSize = sourceRenderSize(for: composition, renderScale: renderScale)
                let sourceFrameRate = TimelineTimebase.normalizedFrameRate(composition.frameRate)
                guard let first = await loadVideoFrameCIImage(
                    sample.lowerFrame,
                    url: url,
                    mediaID: mediaID,
                    projectID: project.id,
                    renderSize: maximumSize,
                    frameRate: sourceFrameRate,
                    requestID: requestID,
                    cache: cache,
                    isRealTimePlayback: isRealTimePlayback
                ) else { return nil }
                guard sample.upperFrame != sample.lowerFrame, sample.blendFraction > 0 else { return first }
                guard let second = await loadVideoFrameCIImage(
                    sample.upperFrame,
                    url: url,
                    mediaID: mediaID,
                    projectID: project.id,
                    renderSize: maximumSize,
                    frameRate: sourceFrameRate,
                    requestID: requestID,
                    cache: cache,
                    isRealTimePlayback: isRealTimePlayback
                ) else { return first }
                let fraction = CGFloat(min(max(sample.blendFraction, 0), 1))
                let mask = CIImage(color: CIColor(red: fraction, green: fraction, blue: fraction))
                    .cropped(to: first.extent)
                return second.applyingFilter(
                    "CIBlendWithMask",
                    parameters: [
                        kCIInputBackgroundImageKey: first,
                        kCIInputMaskImageKey: mask
                    ]
                )
            case .audio, .unknown, .precomposition, .shape, .text, .null, .adjustment, .group, .camera:
                return nil
            }
        case .shape:
            guard let shape = layer.shape else { return nil }
            let width = max(Int((CGFloat(composition.width) * renderScale).rounded(.up)), 1)
            let height = max(Int((CGFloat(composition.height) * renderScale).rounded(.up)), 1)
            let hasAnimatedOperators = shape.operators?.contains(where: { $0.isEnabled && $0.keyframes?.isEmpty == false }) == true
            let frameIdentity = hasAnimatedOperators ? "-frame-\(localFrame)" : ""
            let key = "shape-\(composition.id.uuidString)-r\(composition.revision)-\(Self.cacheFingerprint(shape))\(frameIdentity)-\(width)x\(height)"
            if let cached = rasterLayerCache.object(forKey: key as NSString) { return CIImage(image: cached) }
            let rendered = renderShape(
                shape,
                scale: renderScale,
                frame: localFrame,
                composition: composition,
                layer: layer
            )
            rasterLayerCache.setObject(rendered, forKey: key as NSString, cost: Self.imageCost(rendered))
            return CIImage(image: rendered)
        case .text:
            let text = layer.text ?? layer.name
            let style = layer.textStyle ?? TimelineTextStyle()
            let width = max(Int((CGFloat(composition.width) * renderScale).rounded(.up)), 1)
            let height = max(Int((CGFloat(composition.height) * renderScale).rounded(.up)), 1)
            let size = CGSize(width: width, height: height)
            let animators = (layer.textAnimators ?? []).filter(\.isEnabled)
            if !animators.isEmpty {
                let hasAnimatedAnimators = animators.contains { $0.keyframes?.isEmpty == false }
                let frameIdentity = hasAnimatedAnimators ? "-frame-\(localFrame)" : ""
                let descriptor = AnimatedTextRasterDescriptor(
                    text: text,
                    style: style,
                    animators: animators,
                    width: width,
                    height: height
                )
                let key = "animated-text-\(composition.id.uuidString)-r\(composition.revision)-\(Self.cacheFingerprint(descriptor))\(frameIdentity)"
                if let cached = rasterLayerCache.object(forKey: key as NSString) { return CIImage(image: cached) }
                let layout = textGlyphLayout(text, style: style, size: size)
                let rendered = renderAnimatedText(
                    layout,
                    animators: animators,
                    frame: localFrame,
                    scale: renderScale,
                    size: size,
                    composition: composition,
                    layer: layer
                )
                rasterLayerCache.setObject(rendered, forKey: key as NSString, cost: Self.imageCost(rendered))
                return CIImage(image: rendered)
            }
            let key = "text-\(composition.id.uuidString)-r\(composition.revision)-\(Self.cacheFingerprint(TextRasterDescriptor(text: text, style: style, width: width, height: height)))"
            if let cached = rasterLayerCache.object(forKey: key as NSString) { return CIImage(image: cached) }
            let rendered = renderText(text, style: style, size: size)
            rasterLayerCache.setObject(rendered, forKey: key as NSString, cost: Self.imageCost(rendered))
            return CIImage(image: rendered)
        case .precomposition:
            guard let id = layer.precompositionID,
                  let nested = project.compositions.first(where: { $0.id == id }) else { return nil }
            let nestedFrame = TimelineFrameScheduler.nestedCompositionFrame(parentLocalFrame: localFrame, parentFrameRate: composition.frameRate, nestedFrameRate: nested.frameRate, nestedDurationFrames: TimelineEngine.timelineDurationFrames(for: nested))
            let nestedOutputSize = CGSize(width: max(CGFloat(nested.width) * renderScale, 1), height: max(CGFloat(nested.height) * renderScale, 1))
            let nestedCacheVariant = Self.cacheVariant(for: nested, project: project, renderScaleOverride: renderScale)
            if usePrecompositionCache {
                if let cachedPixelBuffer = await cache.cachedPrecompositionPixelBuffer(
                    projectID: project.id,
                    compositionID: nested.id,
                    revision: nested.revision,
                    frame: nestedFrame,
                    cacheVariant: nestedCacheVariant
                ) {
                    return requestCoordinator.isCurrent(requestID)
                        ? CIImage(cvPixelBuffer: cachedPixelBuffer)
                        : nil
                }
                let cachedNestedFrame: UIImage?
                if isRealTimePlayback {
                    cachedNestedFrame = await cache.cachedPrecompositionFrame(
                        projectID: project.id,
                        compositionID: nested.id,
                        revision: nested.revision,
                        frame: nestedFrame,
                        cacheVariant: nestedCacheVariant
                    )
                } else {
                    cachedNestedFrame = await cache.precompositionFrame(
                        projectID: project.id,
                        compositionID: nested.id,
                        revision: nested.revision,
                        frame: nestedFrame,
                        cacheVariant: nestedCacheVariant
                    )
                }
                if let cachedNestedFrame, let cachedImage = CIImage(image: cachedNestedFrame) {
                    if let pixelBuffer = await previewPixelBuffer(from: cachedImage) {
                        await cache.cachePrecompositionPixelBuffer(
                            pixelBuffer.pixelBuffer,
                            projectID: project.id,
                            compositionID: nested.id,
                            revision: nested.revision,
                            frame: nestedFrame,
                            cacheVariant: nestedCacheVariant
                        )
                        return requestCoordinator.isCurrent(requestID)
                            ? CIImage(cvPixelBuffer: pixelBuffer.pixelBuffer)
                            : nil
                    }
                    return requestCoordinator.isCurrent(requestID) ? cachedImage : nil
                }
            }
            let rendered = await render(
                composition: nested,
                project: project,
                repository: repository,
                cache: cache,
                frame: nestedFrame,
                depth: depth + 1,
                outputSize: nestedOutputSize,
                renderScaleOverride: renderScale,
                usePrecompositionCache: usePrecompositionCache,
                requestID: requestID,
                isRealTimePlayback: isRealTimePlayback,
                textureQuality: textureQuality,
                usePreviewProxies: usePreviewProxies
            )
            guard requestCoordinator.isCurrent(requestID) else { return nil }
            if usePrecompositionCache, let rendered {
                await cache.cachePrecompositionFrame(
                    rendered,
                    projectID: project.id,
                    compositionID: nested.id,
                    revision: nested.revision,
                    frame: nestedFrame,
                    cacheVariant: nestedCacheVariant,
                    persistToDisk: !isRealTimePlayback
                )
            }
            return rendered.flatMap { CIImage(image: $0) }
        case .null, .adjustment, .group, .camera:
            return nil
        }
    }


    func loadVideoFrameCIImage(
        _ sourceFrame: Int,
        url: URL,
        mediaID: UUID,
        projectID: UUID,
        renderSize: CGSize,
        frameRate: Int,
        requestID: UUID,
        cache: PreviewFrameCache,
        isRealTimePlayback: Bool
    ) async -> CIImage? {
        if let cached = await cache.cachedMediaPixelBuffer(
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: sourceFrame,
            renderSize: renderSize
        ) {
            os_signpost(.event, log: Self.performanceLog, name: "PreviewVideoDecodeCacheHit",
                        "frame=%d media=%{public}@", sourceFrame, mediaID.uuidString as NSString)
            return ciImage(from: PreviewDecodedFrame(
                pixelBuffer: cached.pixelBuffer,
                preferredTransform: cached.preferredTransform
            ), maximumSize: renderSize)
        }

        let cachedImage: UIImage?
        if isRealTimePlayback {
            cachedImage = await cache.cachedMediaFrame(
                projectID: projectID,
                mediaID: mediaID,
                sourceFrame: sourceFrame,
                renderSize: renderSize
            )
        } else {
            cachedImage = await cache.image(
                projectID: projectID,
                mediaID: mediaID,
                sourceFrame: sourceFrame,
                renderSize: renderSize
            )
        }
        if let cachedImage, let cachedCIImage = CIImage(image: cachedImage) {
            os_signpost(.event, log: Self.performanceLog, name: "PreviewVideoDecodeImageCacheHit",
                        "frame=%d media=%{public}@", sourceFrame, mediaID.uuidString as NSString)
            if let pixelBuffer = await previewPixelBuffer(from: cachedCIImage) {
                await cache.cacheMediaPixelBuffer(
                    pixelBuffer.pixelBuffer,
                    preferredTransform: .identity,
                    projectID: projectID,
                    mediaID: mediaID,
                    sourceFrame: sourceFrame,
                    renderSize: renderSize
                )
                return CIImage(cvPixelBuffer: pixelBuffer.pixelBuffer)
            }
            return cachedCIImage
        }

        guard requestCoordinator.isCurrent(requestID), !Task.isCancelled else { return nil }
        let decodeSignpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "PreviewVideoDecode", signpostID: decodeSignpostID,
                    "frame=%d media=%{public}@", sourceFrame, mediaID.uuidString as NSString)
        let decoded = await videoFrameDecoder.decodedFrame(
            at: url,
            frame: sourceFrame,
            frameRate: frameRate,
            maximumSize: renderSize
        )
        os_signpost(.end, log: Self.performanceLog, name: "PreviewVideoDecode", signpostID: decodeSignpostID)
        if let decoded, requestCoordinator.isCurrent(requestID), !Task.isCancelled,
           let image = ciImage(from: decoded, maximumSize: renderSize) {
            await cache.cacheMediaPixelBuffer(
                decoded.pixelBuffer,
                preferredTransform: decoded.preferredTransform,
                projectID: projectID,
                mediaID: mediaID,
                sourceFrame: sourceFrame,
                renderSize: renderSize
            )
            if !isRealTimePlayback,
               let cgImage = context.createCGImage(image, from: image.extent) {
                await cache.cacheMediaFrame(
                    UIImage(cgImage: cgImage),
                    projectID: projectID,
                    mediaID: mediaID,
                    frame: sourceFrame,
                    renderSize: renderSize,
                    persistToDisk: true
                )
                await cache.cacheMediaPixelBuffer(
                    decoded.pixelBuffer,
                    preferredTransform: decoded.preferredTransform,
                    projectID: projectID,
                    mediaID: mediaID,
                    sourceFrame: sourceFrame,
                    renderSize: renderSize
                )
            }
            return image
        }

        guard requestCoordinator.isCurrent(requestID), !Task.isCancelled else { return nil }
        let fallbackSignpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "PreviewVideoGeneratorFallback", signpostID: fallbackSignpostID,
                    "frame=%d media=%{public}@", sourceFrame, mediaID.uuidString as NSString)
        let fallback = await videoFrameDecoder.fallbackImage(
            at: url,
            frame: sourceFrame,
            frameRate: frameRate,
            maximumSize: renderSize
        )
        os_signpost(.end, log: Self.performanceLog, name: "PreviewVideoGeneratorFallback", signpostID: fallbackSignpostID)
        guard requestCoordinator.isCurrent(requestID), !Task.isCancelled,
              let fallback else { return nil }
        await cache.cacheMediaFrame(
            fallback,
            projectID: projectID,
            mediaID: mediaID,
            frame: sourceFrame,
            renderSize: renderSize,
            persistToDisk: !isRealTimePlayback
        )
        guard let fallbackCIImage = CIImage(image: fallback) else { return nil }
        if let pixelBuffer = await previewPixelBuffer(from: fallbackCIImage) {
            await cache.cacheMediaPixelBuffer(
                pixelBuffer.pixelBuffer,
                preferredTransform: .identity,
                projectID: projectID,
                mediaID: mediaID,
                sourceFrame: sourceFrame,
                renderSize: renderSize
            )
            return CIImage(cvPixelBuffer: pixelBuffer.pixelBuffer)
        }
        return fallbackCIImage
    }

    private func ciImage(from decoded: PreviewDecodedFrame, maximumSize: CGSize) -> CIImage? {
        let oriented = CIImage(cvPixelBuffer: decoded.pixelBuffer)
            .transformed(by: decoded.preferredTransform)
        let extent = oriented.extent.standardized
        guard extent.width.isFinite, extent.height.isFinite,
              extent.width > 0, extent.height > 0 else { return nil }
        let normalized = oriented.transformed(
            by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
        )
        let scale = min(1, min(maximumSize.width / extent.width, maximumSize.height / extent.height))
        let outputSize = CGSize(
            width: max((extent.width * scale).rounded(.up), 1),
            height: max((extent.height * scale).rounded(.up), 1)
        )
        return normalized
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .cropped(to: CGRect(origin: .zero, size: outputSize))
    }

    func sourceSize(for layer: TimelineLayer, project: EditorProject, repository: ProjectRepository) -> CGSize? {
        guard layer.source == .media,
              let mediaID = layer.sourceMediaID,
              let asset = project.media.first(where: { $0.id == mediaID }) else { return nil }

        mediaDimensionsLock.lock()
        if let cached = mediaDimensionsCache[mediaID] {
            mediaDimensionsLock.unlock()
            return cached
        }
        mediaDimensionsLock.unlock()

        let dimensions: CGSize?
        if let width = asset.pixelWidth, let height = asset.pixelHeight, width > 0, height > 0 {
            dimensions = CGSize(width: CGFloat(width), height: CGFloat(height))
        } else if let url = try? repository.mediaURL(for: asset, projectID: project.id) {
            switch asset.kind {
            case .image:
                if let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
                   let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                   let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                   width > 0, height > 0 {
                    let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
                    dimensions = (5...8).contains(orientation)
                        ? CGSize(width: CGFloat(height), height: CGFloat(width))
                        : CGSize(width: CGFloat(width), height: CGFloat(height))
                } else {
                    dimensions = nil
                }
            case .video:
                let videoAsset = AVURLAsset(url: url)
                if let track = videoAsset.tracks(withMediaType: .video).first {
                    let bounds = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
                    let width = abs(bounds.width)
                    let height = abs(bounds.height)
                    dimensions = width > 0 && height > 0 ? CGSize(width: width, height: height) : nil
                } else {
                    dimensions = nil
                }
            default:
                dimensions = nil
            }
        } else {
            dimensions = nil
        }

        if let dimensions, dimensions.width > 0, dimensions.height > 0 {
            mediaDimensionsLock.lock()
            mediaDimensionsCache[mediaID] = dimensions
            mediaDimensionsLock.unlock()
            return dimensions
        }
        return nil
    }

    func sourceRenderSize(for composition: TimelineComposition, renderScale: CGFloat) -> CGSize {
        let safeScale = max(renderScale.isFinite ? renderScale : 1, 0.01)
        return CGSize(
            width: max((CGFloat(composition.width) * safeScale).rounded(.up), 1),
            height: max((CGFloat(composition.height) * safeScale).rounded(.up), 1)
        )
    }
}
