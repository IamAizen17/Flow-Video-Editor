import AVFoundation
import CoreImage
import Foundation
import UIKit
import os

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
        let (retainedEndCandidate, retainedEndOverflow) = end.addingReportingOverflow(6)
        let retainedEnd = min(retainedEndOverflow ? Int.max : retainedEndCandidate, maximumFrame)
        await cache.retainPrecompositionFrames(
            projectID: project.id,
            compositionID: composition.id,
            revision: composition.revision,
            keeping: max(start - 6, 0)...retainedEnd,
            cacheVariant: cacheVariant,
            pruneDisk: !isRealTimePlayback
        )
        for layer in composition.layers where layer.source == .media {
            guard let mediaID = layer.sourceMediaID,
                  let asset = project.media.first(where: { $0.id == mediaID }),
                  asset.kind == .video else { continue }
            if let remapKeyframes = layer.timeRemapKeyframes, !remapKeyframes.isEmpty {
                let remapEvaluator = TimelineGraphEngine.compiledEvaluator(
                    compositionID: composition.id,
                    compositionRevision: composition.revision,
                    layerID: layer.id,
                    property: "timeRemap",
                    keyframes: remapKeyframes,
                    fallback: [0]
                )
                let remappedFrames = (start...end).compactMap {
                    TimelineFrameScheduler.sourceFrameSample(
                        for: layer,
                        at: $0,
                        compiledTimeRemapEvaluator: remapEvaluator
                    )
                }
                guard let minimumSource = remappedFrames.map(\.lowerFrame).min(),
                      let maximumSource = remappedFrames.map(\.upperFrame).max() else { continue }
                let lower = max(minimumSource - 3, 0)
                let upper = maximumSource > Int.max - 3 ? Int.max : maximumSource + 3
                await cache.retainMediaFrames(
                    projectID: project.id,
                    mediaID: mediaID,
                    keeping: lower...upper,
                    pruneDisk: !isRealTimePlayback
                )
                continue
            }
            guard let sourceFrame = TimelineFrameScheduler.sourceFrame(for: layer, at: start) else { continue }
            let activeClip = layer.clips.first { start >= $0.startFrame && start < $0.endFrame }
            let playbackRate = activeClip?.playbackRate ?? 1
            let destinationEnd = min(end, activeClip?.endFrame ?? end)
            let sourceDeltaValue = activeClip?.holdsSourceFrame == true
                ? 0
                : (Double(max(destinationEnd - start, 0)) * playbackRate).rounded()
            let sourceDelta = sourceDeltaValue.isFinite && sourceDeltaValue < Double(Int.max)
                ? Int(max(sourceDeltaValue, 0))
                : Int.max
            let sourceEnd: Int
            if activeClip?.reversesPlayback == true {
                let (candidate, overflow) = sourceFrame.subtractingReportingOverflow(sourceDelta)
                sourceEnd = overflow ? 0 : max(candidate, 0)
            } else {
                let (candidate, overflow) = sourceFrame.addingReportingOverflow(sourceDelta)
                let sourceDuration = max(activeClip?.sourceDurationFrames ?? Int.max, 1)
                let upperSourceBound = sourceDuration - 1
                sourceEnd = overflow ? upperSourceBound : min(candidate, upperSourceBound)
            }
            let lowerBound = min(sourceFrame, sourceEnd)
            let upperBound = max(sourceFrame, sourceEnd)
            let lowerWithMargin = max(lowerBound - 3, 0)
            let upperWithMargin = upperBound > Int.max - 3 ? Int.max : upperBound + 3
            await cache.retainMediaFrames(
                projectID: project.id,
                mediaID: mediaID,
                keeping: lowerWithMargin...upperWithMargin,
                pruneDisk: !isRealTimePlayback
            )
        }

        for frame in start..<end {
            guard !Task.isCancelled, requestCoordinator.isCurrent(requestID) else { return }
            let cachedFrame: UIImage?
            if isRealTimePlayback {
                cachedFrame = await cache.cachedPrecompositionFrame(
                    projectID: project.id,
                    compositionID: composition.id,
                    revision: composition.revision,
                    frame: frame,
                    cacheVariant: cacheVariant
                )
            } else {
                cachedFrame = await cache.precompositionFrame(
                    projectID: project.id,
                    compositionID: composition.id,
                    revision: composition.revision,
                    frame: frame,
                    cacheVariant: cacheVariant
                )
            }
            if cachedFrame != nil { continue }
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
        for layer in TimelineFrameScheduler.activeLayers(
            in: composition,
            at: frame,
            excluding: matteLayerIDs,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        ) {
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
            let rendered = await image(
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
            os_signpost(.end, log: Self.performanceLog, name: "CompositionSource", signpostID: sourceSignpostID)
            guard let rendered else {
                if Self.requiresVisualSource(for: layer, media: project.media) { return nil }
                continue
            }
            guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else { return nil }

            guard let sourceImage = coreImage(from: rendered) else { return nil }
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
                      frame < matteLayer.endFrame,
                      let matteImage = await image(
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
                      ),
                      let matteCGImage = matteImage.cgImage else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    return nil
                }
                guard requestCoordinator.isCurrent(activeRequestID), !Task.isCancelled else {
                    os_signpost(.end, log: Self.performanceLog, name: "CompositionLayerTransformBlend", signpostID: compositeSignpostID)
                    return nil
                }
                let matteLayerImage = makeCompositionLayerImage(
                    CIImage(cgImage: matteCGImage),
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
