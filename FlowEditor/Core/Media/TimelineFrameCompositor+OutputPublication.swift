import AVFoundation
import CoreImage
import Foundation
import UIKit
import os

private struct PreviewResolvedMediaLayer: @unchecked Sendable {
    let layerID: UUID
    let image: CIImage?
}

private struct PreviewMediaLayerRequest: @unchecked Sendable {
    let compositor: TimelineFrameCompositor
    let layer: TimelineLayer
    let composition: TimelineComposition
    let project: EditorProject
    let repository: ProjectRepository
    let cache: PreviewFrameCache
    let depth: Int
    let frame: Int
    let requestID: UUID
    let renderScale: CGFloat
    let usePrecompositionCache: Bool
    let isRealTimePlayback: Bool
    let textureQuality: MetalTextureQuality
    let usePreviewProxies: Bool

    func resolve() async -> PreviewResolvedMediaLayer {
        let image = await compositor.image(
            for: layer,
            localFrame: TimelineKeyframeEditing.localFrame(
                compositionFrame: frame,
                layerStartFrame: layer.startFrame
            ),
            composition: composition,
            project: project,
            repository: repository,
            cache: cache,
            depth: depth,
            requestID: requestID,
            renderScale: renderScale,
            usePrecompositionCache: usePrecompositionCache,
            isRealTimePlayback: isRealTimePlayback,
            textureQuality: textureQuality,
            usePreviewProxies: usePreviewProxies
        )
        return PreviewResolvedMediaLayer(layerID: layer.id, image: image)
    }
}

extension TimelineFrameCompositor {
    func preRender(
        composition: TimelineComposition,
        project: EditorProject,
        repository: ProjectRepository,
        cache: PreviewFrameCache,
        startFrame: Int,
        frameCount: Int = 60,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil,
        isRealTimePlayback: Bool = true
    ) async {
        FlowTimelineDiagnostics.event("RenderPrewarmScheduled", detail: "start=\(startFrame) count=\(frameCount) realtime=\(isRealTimePlayback)")
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "TimelineFrameCompositor.preRender", signpostID: signpostID, "startFrame=%d mainThread=%d", startFrame, Self.isMainThreadForDiagnostics ? 1 : 0)
        defer {
            os_signpost(.end, log: Self.performanceLog, name: "TimelineFrameCompositor.preRender", signpostID: signpostID)
        }
        let durationFrames = TimelineEngine.timelineDurationFrames(for: composition)
        guard durationFrames > 0 else { return }
        let maximumFrame = durationFrames - 1
        let start = min(max(startFrame, 0), maximumFrame)
        let (candidateEnd, endOverflow) = start.addingReportingOverflow(max(frameCount, 1))
        let end = endOverflow ? durationFrames : min(candidateEnd, durationFrames)
        guard start < end else { return }
        let dimension = previewDimension(for: project.previewSettings.quality)
        let scale = min(1, dimension / max(CGFloat(composition.width), CGFloat(composition.height)))
        rememberPreviewScale(scale, for: composition, project: project, soloLayerID: soloLayerID, hiddenLayerID: hiddenLayerID)
        defer {
            if project.previewSettings.quality == "Auto" {
                let nextDimension = previewDimension(for: project.previewSettings.quality)
                let nextScale = min(1, nextDimension / max(CGFloat(composition.width), CGFloat(composition.height)))
                rememberPreviewScale(nextScale, for: composition, project: project, soloLayerID: soloLayerID, hiddenLayerID: hiddenLayerID)
            }
        }
        let requestID = beginRequest(
            projectID: project.id,
            composition: composition,
            frame: start,
            width: Int(max(CGFloat(composition.width) * scale, 1)),
            height: Int(max(CGFloat(composition.height) * scale, 1)),
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        defer { requestCoordinator.finish(requestID) }
        let cacheVariant = cacheVariantWithContracts(for: composition, project: project, renderScaleOverride: scale, soloLayerID: soloLayerID, hiddenLayerID: hiddenLayerID)
        // Cache retention is budget-driven. Moving the pre-render window must not
        // invalidate already-rendered frames or delete reusable source frames.

        for frame in start..<end {
            guard !Task.isCancelled, requestCoordinator.isCurrent(requestID) else { return }
            if await cache.containsPrecompositionFrame(
                projectID: project.id,
                compositionID: composition.id,
                revision: composition.revision,
                frame: frame,
                cacheVariant: cacheVariant
            ) {
                continue
            }
            guard requestCoordinator.isCurrent(requestID) else { return }

            guard let image = await render(
                composition: composition,
                project: project,
                repository: repository,
                cache: cache,
                frame: frame,
                depth: 0,
                outputSize: CGSize(width: CGFloat(composition.width) * scale, height: CGFloat(composition.height) * scale),
                renderScaleOverride: scale,
                requestID: requestID,
                soloLayerID: soloLayerID,
                hiddenLayerID: hiddenLayerID,
                isRealTimePlayback: isRealTimePlayback
            ) else { continue }
            guard requestCoordinator.isCurrent(requestID) else { return }

            await cache.cachePrecompositionFrame(
                image,
                projectID: project.id,
                compositionID: composition.id,
                revision: composition.revision,
                frame: frame,
                cacheVariant: cacheVariant,
                persistToDisk: !isRealTimePlayback
            )
        }
    }

    func render(
        composition: TimelineComposition,
        project: EditorProject,
        repository: ProjectRepository,
        cache: PreviewFrameCache,
        frame: Int,
        depth: Int,
        outputSize: CGSize? = nil,
        renderScaleOverride: CGFloat? = nil,
        usePrecompositionCache: Bool = true,
        requestID: UUID? = nil,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil,
        isRealTimePlayback: Bool = true,
        textureQuality: MetalTextureQuality = .preview,
        usePreviewProxies: Bool = true
    ) async -> UIImage? {
        guard let rendered = await renderPreviewCIImage(
            composition: composition,
            project: project,
            repository: repository,
            cache: cache,
            frame: frame,
            depth: depth,
            outputSize: outputSize,
            renderScaleOverride: renderScaleOverride,
            usePrecompositionCache: usePrecompositionCache,
            requestID: requestID,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID,
            isRealTimePlayback: isRealTimePlayback,
            textureQuality: textureQuality,
            usePreviewProxies: usePreviewProxies
        ) else { return nil }
        return previewCacheImage(from: rendered)
    }

    // The CIImage compositor is the single composition implementation. UIImage consumers adapt its result at the cache boundary.
    func renderPreviewCIImage(
        composition: TimelineComposition,
        project: EditorProject,
        repository: ProjectRepository,
        cache: PreviewFrameCache,
        frame: Int,
        depth: Int,
        outputSize: CGSize? = nil,
        renderScaleOverride: CGFloat? = nil,
        usePrecompositionCache: Bool = true,
        requestID: UUID? = nil,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil,
        isRealTimePlayback: Bool = true,
        textureQuality: MetalTextureQuality = .preview,
        usePreviewProxies: Bool = true
    ) async -> CIImage? {
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "TimelineFrameCompositor.renderPreviewCIImage", signpostID: signpostID, "frame=%d depth=%d mainThread=%d", frame, depth, Self.isMainThreadForDiagnostics ? 1 : 0)
        defer {
            os_signpost(.end, log: Self.performanceLog, name: "TimelineFrameCompositor.renderPreviewCIImage", signpostID: signpostID)
        }

        let renderStartedAt = ProcessInfo.processInfo.systemUptime
        guard depth < 8, frame >= 0, frame < TimelineEngine.timelineDurationFrames(for: composition) else { return nil }
        let previewDimension = previewDimension(for: project.previewSettings.quality)
        let compositionSize = CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height))
        let renderScale = Self.resolvedRenderScale(
            compositionSize: compositionSize,
            outputSize: outputSize,
            renderScaleOverride: renderScaleOverride,
            previewDimension: previewDimension
        )
        let rendererSize = outputSize ?? CGSize(
            width: max(compositionSize.width * renderScale, 1),
            height: max(compositionSize.height * renderScale, 1)
        )
        let bounds = CGRect(origin: .zero, size: rendererSize).integral
        let activeRequestID = requestID ?? beginRequest(
            projectID: project.id,
            composition: composition,
            frame: frame,
            width: Int(rendererSize.width),
            height: Int(rendererSize.height),
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        let ownsRequest = requestID == nil
        defer { if ownsRequest { requestCoordinator.finish(activeRequestID) } }
        guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else { return nil }

        var composite = CIImage(color: .clear).cropped(to: bounds)
        let effectLayerSession = EffectLayerRenderSession()
        let allMatteLayerIDs = Set(composition.layers.compactMap(\.matteSourceLayerID))
        let explicitlySoloedMatteIDs = Set(composition.layers.compactMap { layer -> UUID? in
            guard allMatteLayerIDs.contains(layer.id),
                  layer.isSolo == true || layer.id == soloLayerID else { return nil }
            return layer.id
        })
        let matteLayerIDs = allMatteLayerIDs.subtracting(explicitlySoloedMatteIDs)
        let activeLayers = TimelineFrameScheduler.activeLayers(
            in: composition,
            at: frame,
            excluding: matteLayerIDs,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        var resolvedMediaLayerIDs = Set<UUID>()
        var resolvedMediaImages: [UUID: CIImage] = [:]
        var mediaLayers = activeLayers.filter { $0.source == .media }
        let matteMediaLayers = composition.layers.filter {
            matteLayerIDs.contains($0.id) &&
            $0.source == .media &&
            frame >= $0.startFrame &&
            frame < $0.endFrame
        }
        for layer in matteMediaLayers where !mediaLayers.contains(where: { $0.id == layer.id }) {
            mediaLayers.append(layer)
        }
        if !mediaLayers.isEmpty {
            let maximumConcurrentSources = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024 ? 2 : 3
            var nextIndex = 0
            let makeRequest: (TimelineLayer) -> PreviewMediaLayerRequest = { layer in
                PreviewMediaLayerRequest(
                    compositor: self,
                    layer: layer,
                    composition: composition,
                    project: project,
                    repository: repository,
                    cache: cache,
                    depth: depth,
                    frame: frame,
                    requestID: activeRequestID,
                    renderScale: renderScale,
                    usePrecompositionCache: usePrecompositionCache,
                    isRealTimePlayback: isRealTimePlayback,
                    textureQuality: textureQuality,
                    usePreviewProxies: usePreviewProxies
                )
            }
            await withTaskGroup(of: PreviewResolvedMediaLayer.self) { group in
                while nextIndex < min(maximumConcurrentSources, mediaLayers.count) {
                    let request = makeRequest(mediaLayers[nextIndex])
                    group.addTask { await request.resolve() }
                    nextIndex += 1
                }
                while let resolved = await group.next() {
                    resolvedMediaLayerIDs.insert(resolved.layerID)
                    if let image = resolved.image {
                        resolvedMediaImages[resolved.layerID] = image
                    }
                    if nextIndex < mediaLayers.count {
                        let request = makeRequest(mediaLayers[nextIndex])
                        group.addTask { await request.resolve() }
                        nextIndex += 1
                    }
                }
            }
        }
        for layer in activeLayers {
            let layerSignpostID = OSSignpostID(log: Self.performanceLog)
            os_signpost(.begin, log: Self.performanceLog, name: "CompositionLayer", signpostID: layerSignpostID,
                        "layer=%{public}@ source=%{public}@ track=%d",
                        layer.id.uuidString as NSString, String(describing: layer.source) as NSString, layer.trackIndex)
            defer {
                os_signpost(.end, log: Self.performanceLog, name: "CompositionLayer", signpostID: layerSignpostID)
            }
            if layer.source == .adjustment {
                let effectSignpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "AdjustmentLayerEffects", signpostID: effectSignpostID,
                            "layer=%{public}@", layer.id.uuidString as NSString)
                do {
                    let packageEffects = try await resolvedPackageEffectNodes(
                        for: layer,
                        inputImage: composite,
                        atFrame: frame,
                        composition: composition,
                        project: project,
                        repository: repository,
                        cache: cache,
                        depth: depth,
                        requestID: activeRequestID,
                        renderScale: renderScale,
                        usePrecompositionCache: usePrecompositionCache,
                        isRealTimePlayback: isRealTimePlayback,
                        textureQuality: textureQuality,
                        usePreviewProxies: usePreviewProxies,
                        session: effectLayerSession,
                        allowTemporalFrames: false
                    )
                    composite = try await effectRenderer.renderImageThrowing(
                        image: composite,
                        effects: evaluatedEffects(
                            for: layer,
                            composition: composition,
                            atFrame: TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame)
                        ),
                        flowPackageEffects: packageEffects,
                        atFrame: TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame),
                        textureQuality: textureQuality,
                        requestedOutputBounds: bounds
                    ).cropped(to: bounds)
                    os_signpost(.end, log: Self.performanceLog, name: "AdjustmentLayerEffects", signpostID: effectSignpostID)
                } catch {
                    os_signpost(.end, log: Self.performanceLog, name: "AdjustmentLayerEffects", signpostID: effectSignpostID)
                    return nil
                }
                continue
            }

            let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame)
            let sourceSignpostID = OSSignpostID(log: Self.performanceLog)
            os_signpost(.begin, log: Self.performanceLog, name: "CompositionSource", signpostID: sourceSignpostID,
                        "layer=%{public}@ source=%{public}@", layer.id.uuidString as NSString, String(describing: layer.source) as NSString)
            let rendered: CIImage?
            if resolvedMediaLayerIDs.contains(layer.id) {
                rendered = resolvedMediaImages[layer.id]
            } else {
                rendered = await image(
                    for: layer,
                    localFrame: localFrame,
                    composition: composition,
                    project: project,
                    repository: repository,
                    cache: cache,
                    depth: depth,
                    requestID: activeRequestID,
                    renderScale: renderScale,
                    usePrecompositionCache: usePrecompositionCache,
                    isRealTimePlayback: isRealTimePlayback,
                    textureQuality: textureQuality,
                    usePreviewProxies: usePreviewProxies
                )
            }
            os_signpost(.end, log: Self.performanceLog, name: "CompositionSource", signpostID: sourceSignpostID)
            guard let rendered else {
                if Self.requiresVisualSource(for: layer, media: project.media) { return nil }
                continue
            }
            guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else { return nil }

            let sourceImage = rendered
            let effectSignpostID = OSSignpostID(log: Self.performanceLog)
            os_signpost(.begin, log: Self.performanceLog, name: "CompositionLayerEffects", signpostID: effectSignpostID,
                        "layer=%{public}@ builtIn=%d package=%d",
                        layer.id.uuidString as NSString, layer.effects?.count ?? 0, layer.packageEffects?.count ?? 0)
            let effected: CIImage
            do {
                effected = try await renderLayerWithEffects(
                    layer,
                    sourceImage: sourceImage,
                    atFrame: frame,
                    composition: composition,
                    project: project,
                    repository: repository,
                    cache: cache,
                    depth: depth,
                    requestID: activeRequestID,
                    renderScale: renderScale,
                    usePrecompositionCache: usePrecompositionCache,
                    isRealTimePlayback: isRealTimePlayback,
                    textureQuality: textureQuality,
                    usePreviewProxies: usePreviewProxies,
                    session: effectLayerSession
                )
                os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerEffects", signpostID: effectSignpostID)
            } catch {
                os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerEffects", signpostID: effectSignpostID)
                return nil
            }
            let compositeSignpostID = OSSignpostID(log: Self.performanceLog)
            os_signpost(.begin, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID,
                        "layer=%{public}@ blend=%{public}@", layer.id.uuidString as NSString, String(describing: layer.blendMode ?? .normal) as NSString)
            guard var layerImage = makeCompositionLayerImage(
                effected,
                for: layer,
                composition: composition,
                frame: frame,
                renderScale: renderScale,
                sourceSize: sourceSize(for: layer, project: project, repository: repository),
                outputBounds: bounds
            ) else {
                os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                continue
            }

            if let matteID = layer.matteSourceLayerID {
                guard let matteLayer = composition.layers.first(where: { $0.id == matteID }),
                      frame >= matteLayer.startFrame,
                      frame < matteLayer.endFrame else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    return nil
                }
                let matteImage: CIImage?
                if resolvedMediaLayerIDs.contains(matteLayer.id) {
                    matteImage = resolvedMediaImages[matteLayer.id]
                } else {
                    matteImage = await image(
                        for: matteLayer,
                        localFrame: TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: matteLayer.startFrame),
                        composition: composition,
                        project: project,
                        repository: repository,
                        cache: cache,
                        depth: depth,
                        requestID: activeRequestID,
                        renderScale: renderScale,
                        usePrecompositionCache: usePrecompositionCache,
                        isRealTimePlayback: isRealTimePlayback,
                        textureQuality: textureQuality,
                        usePreviewProxies: usePreviewProxies
                    )
                }
                guard let matteImage else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    return nil
                }
                guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    return nil
                }
                let matteLayerImage = makeCompositionLayerImage(
                    matteImage,
                    for: matteLayer,
                    composition: composition,
                    frame: frame,
                    renderScale: renderScale,
                    sourceSize: sourceSize(for: matteLayer, project: project, repository: repository),
                    outputBounds: bounds
                )
                guard let matteLayerImage else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    continue
                }
                layerImage = applyMatte(layerImage, matte: matteLayerImage, mode: layer.matteMode ?? .alpha, bounds: bounds)
            }

            composite = blendLayer(
                layerImage,
                over: composite,
                mode: layer.blendMode ?? .normal,
                bounds: bounds
            )
            os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
        }

        guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else { return nil }
        os_signpost(
            .event,
            log: Self.performanceLog,
            name: "CompositionRenderEnvironment",
            "quality=%{public}@ thermal=%{public}@ available_memory=%lld",
            project.previewSettings.quality as NSString,
            String(describing: ProcessInfo.processInfo.thermalState) as NSString,
            Int64(os_proc_available_memory())
        )
        if project.previewSettings.quality == "Auto", requestID == nil {
            previewQualityController.record(
                renderDuration: ProcessInfo.processInfo.systemUptime - renderStartedAt,
                frameRate: composition.frameRate
            )
            let nextDimension = self.previewDimension(for: project.previewSettings.quality)
            let nextScale = min(1, nextDimension / max(CGFloat(composition.width), CGFloat(composition.height)))
            rememberPreviewScale(nextScale, for: composition, project: project, soloLayerID: soloLayerID, hiddenLayerID: hiddenLayerID)
        }
        return composite.cropped(to: bounds)
    }

    func previewPixelBuffer(from image: CIImage) async -> SendablePreviewPixelBuffer? {
        let extent = image.extent.integral
        guard !extent.isEmpty,
              extent.width.isFinite, extent.height.isFinite,
              extent.width > 0, extent.height > 0,
              extent.width <= CGFloat(Int32.max),
              extent.height <= CGFloat(Int32.max) else { return nil }
        let width = Int(extent.width)
        let height = Int(extent.height)
        let pool = previewPixelBufferPool
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "PreviewPixelBufferRender", signpostID: signpostID,
                    "width=%d height=%d", width, height)
        let result = await Task.detached(priority: .userInitiated) {
            guard let pixelBuffer = pool.makeBuffer(width: width, height: height) else { return nil as SendablePreviewPixelBuffer? }
            Self.previewPixelBufferContext.render(image, to: pixelBuffer, bounds: extent, colorSpace: Self.previewPixelBufferColorSpace)
            return SendablePreviewPixelBuffer(pixelBuffer: pixelBuffer)
        }.value
        os_signpost(.end, log: Self.performanceLog, name: "PreviewPixelBufferRender", signpostID: signpostID)
        return result
    }

    func previewCacheImage(from image: CIImage) -> UIImage? {
        let extent = image.extent.integral
        guard !extent.isEmpty, let cgImage = context.createCGImage(image, from: extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
