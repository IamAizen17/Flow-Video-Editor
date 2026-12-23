import AVFoundation
import CoreImage
import Foundation
import UIKit
import os

extension TimelineFrameCompositor {
    func coreImage(from image: UIImage) -> CIImage? {
        if let converted = CIImage(image: image) { return converted }
        return image.cgImage.map { CIImage(cgImage: $0) }
    }

    func evaluatedEffects(
        for layer: TimelineLayer,
        composition: TimelineComposition,
        atFrame frame: Int
    ) -> [TimelineEffect] {
        (layer.effects ?? []).map { sourceEffect in
            guard let keyframes = sourceEffect.keyframes, !keyframes.isEmpty else { return sourceEffect }
            var effect = sourceEffect
            var parameters = effect.kind.defaultParameters.merging(effect.parameters) { _, supplied in supplied }
            let animatedProperties = Set(keyframes.map(\.property))
            let properties = Set(parameters.keys).union(animatedProperties)
            for property in properties {
                let fallback = parameters[property] ?? effect.kind.defaultParameters[property] ?? 0
                let evaluator = TimelineGraphEngine.compiledEvaluator(
                    compositionID: composition.id,
                    compositionRevision: composition.revision,
                    layerID: layer.id,
                    property: "effect:\(effect.id.uuidString):\(property)",
                    keyframes: keyframes,
                    fallback: [fallback]
                )
                if let value = evaluator.value(at: Double(max(frame, 0))).first, value.isFinite {
                    parameters[property] = value
                }
            }
            effect.parameters = parameters
            effect.keyframes = nil
            return effect
        }
    }

    func effectLayerCacheKey(
        layer: TimelineLayer,
        frame: Int,
        composition: TimelineComposition,
        project: EditorProject,
        renderScale: CGFloat
    ) -> String {
        [
            project.id.uuidString,
            composition.id.uuidString,
            String(composition.revision),
            layer.id.uuidString,
            String(frame),
            String(Int(renderScale * 10_000)),
            String(composition.width),
            String(composition.height)
        ].joined(separator: ":")
    }

    func renderLayerWithEffects(
        _ layer: TimelineLayer,
        sourceImage: CIImage,
        atFrame frame: Int,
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
        usePreviewProxies: Bool,
        session: EffectLayerRenderSession
    ) async throws -> CIImage {
        let cacheKey = effectLayerCacheKey(
            layer: layer,
            frame: frame,
            composition: composition,
            project: project,
            renderScale: renderScale
        )
        if let cached = session.renderedLayers[cacheKey] { return cached }
        guard session.activeLayers.insert(layer.id).inserted else {
            throw EffectPackageRenderPlanningError.cyclicLayerDependency(layer.id)
        }
        defer { session.activeLayers.remove(layer.id) }

        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame)
        let packageEffects = try await resolvedPackageEffectNodes(
            for: layer,
            inputImage: sourceImage,
            atFrame: frame,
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
            usePreviewProxies: usePreviewProxies,
            session: session,
            allowTemporalFrames: true
        )
        guard requestCoordinator.isCurrent(requestID), !Task.isCancelled else {
            throw CancellationError()
        }
        let output = try await effectRenderer.renderImageThrowing(
            image: sourceImage,
            effects: evaluatedEffects(for: layer, composition: composition, atFrame: localFrame),
            flowPackageEffects: packageEffects,
            atFrame: localFrame,
            textureQuality: textureQuality,
            requestedOutputBounds: sourceImage.extent
        )
        session.renderedLayers[cacheKey] = output
        return output
    }

    func renderLayerReferenceImage(
        layerID: UUID,
        atFrame frame: Int,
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
        usePreviewProxies: Bool,
        session: EffectLayerRenderSession
    ) async throws -> CIImage? {
        guard let target = composition.layers.first(where: { $0.id == layerID }) else {
            throw EffectPackageRenderPlanningError.missingLayerDependency(layerID)
        }
        guard target.source != .adjustment,
              frame >= target.startFrame,
              frame < target.endFrame else {
            return nil
        }
        let cacheKey = effectLayerCacheKey(
            layer: target,
            frame: frame,
            composition: composition,
            project: project,
            renderScale: renderScale
        )
        if let cached = session.renderedLayers[cacheKey] { return cached }

        let localFrame = frame - target.startFrame
        guard let source = await image(
            for: target,
            localFrame: localFrame,
            composition: composition,
            project: project,
            repository: repository,
            cache: cache,
            depth: depth + 1,
            requestID: requestID,
            renderScale: renderScale,
            usePrecompositionCache: usePrecompositionCache,
            isRealTimePlayback: isRealTimePlayback,
            textureQuality: textureQuality,
            usePreviewProxies: usePreviewProxies
        ), let sourceImage = coreImage(from: source) else {
            return nil
        }
        return try await renderLayerWithEffects(
            target,
            sourceImage: sourceImage,
            atFrame: frame,
            composition: composition,
            project: project,
            repository: repository,
            cache: cache,
            depth: depth + 1,
            requestID: requestID,
            renderScale: renderScale,
            usePrecompositionCache: usePrecompositionCache,
            isRealTimePlayback: isRealTimePlayback,
            textureQuality: textureQuality,
            usePreviewProxies: usePreviewProxies,
            session: session
        )
    }

    func resolvedPackageEffectNodes(
        for layer: TimelineLayer,
        inputImage: CIImage,
        atFrame frame: Int,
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
        usePreviewProxies: Bool,
        session: EffectLayerRenderSession,
        allowTemporalFrames: Bool
    ) async throws -> [FlowEffectInstance] {
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame)
        let compositionFrameCount = TimelineEngine.timelineDurationFrames(for: composition)
        let nativePackages = installedFlowPackageSnapshot()
        let legacyPackages = installedPackageSnapshot()
        var resolvedNodes: [FlowEffectInstance] = []

        for reference in (layer.packageEffects ?? []).filter(\.isEnabled) {
            let compiledEvaluatorProvider: (String, [Double], Bool) -> TimelineGraphEngine.Evaluator = { property, fallback, forceHold in
                TimelineGraphEngine.compiledEvaluator(
                    compositionID: composition.id,
                    compositionRevision: composition.revision,
                    layerID: layer.id,
                    property: "package:\(reference.id.uuidString):\(property)",
                    keyframes: reference.keyframes ?? [],
                    fallback: fallback,
                    forceHold: forceHold
                )
            }
            let normalizedID = FlowEffectParameterValueBridge.normalizedPackageID(reference.packageID)
            if let package = nativePackages[normalizedID] {
                guard package.manifest.version == reference.packageVersion else {
                    NSLog("Flow skipped package %@ because project version %@ does not match installed version %@.",
                          reference.packageID, reference.packageVersion, package.manifest.version)
                    continue
                }
                let values = FlowEffectParameterValueBridge.evaluatedValues(
                    for: reference,
                    manifest: package.manifest,
                    atFrame: localFrame,
                    compiledEvaluatorProvider: compiledEvaluatorProvider
                )
                let lookInstance = FlowEffectInstance(
                    package: package,
                    parameterOverrides: values,
                    frame: frame,
                    compositionFrameCount: compositionFrameCount
                )
                let chain: [FlowEffectInstance]
                do {
                    chain = try FlowEffectLookChainResolver.resolve(
                        lookInstance,
                        availablePackages: Array(nativePackages.values)
                    )
                } catch {
                    NSLog("Flow skipped Look %@: %@", package.manifest.name, error.localizedDescription)
                    continue
                }
                for effectInstance in chain {
                    do {
                        let resolved = try await resolveFlowEffectInstance(
                            effectInstance,
                            inputImage: inputImage,
                            atFrame: frame,
                            layer: layer,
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
                            usePreviewProxies: usePreviewProxies,
                            session: session,
                            allowTemporalFrames: allowTemporalFrames
                        )
                        resolvedNodes.append(resolved)
                    } catch {
                        NSLog("Flow skipped native effect %@ during render planning: %@",
                              effectInstance.package.manifest.name, error.localizedDescription)
                    }
                }
                continue
            }

            guard let legacyPackage = legacyPackages[reference.packageID],
                  legacyPackage.manifest.supportsVersion(reference.packageVersion) else {
                NSLog("Flow skipped unavailable effect instance %@", reference.packageID)
                continue
            }

            do {
                let parameterOverrides = EffectParameterEvaluator.evaluate(
                    definitions: legacyPackage.manifest.parameters,
                    baseValues: reference.parameters,
                    keyframes: reference.keyframes ?? [],
                    atFrame: localFrame,
                    compiledEvaluatorProvider: compiledEvaluatorProvider
                )
                var typedParameterOverrides = EffectShaderABIV2.evaluatedValues(
                    definitions: legacyPackage.manifest.typedParameters ?? [],
                    baseValues: reference.typedParameters ?? [:],
                    keyframes: reference.keyframes ?? [],
                    atFrame: localFrame,
                    compiledEvaluatorProvider: compiledEvaluatorProvider
                )
                if legacyPackage.manifest.id == "com.flow.soft-glow",
                   reference.packageVersion == "2.0.0" || reference.packageVersion == "1.0.0" {
                    let oldThreshold = typedParameterOverrides["threshold"]?.components?.first
                        ?? reference.parameters["threshold"]
                    if let oldThreshold, oldThreshold.isFinite {
                        typedParameterOverrides["threshold"] = .float(oldThreshold * 100.0)
                    }
                }
                if legacyPackage.manifest.id == "com.flow.builtin.color-invert",
                   reference.packageVersion != "2.2.0" {
                    let oldBlend = typedParameterOverrides["blendWithOriginal"]?.components?.first
                        ?? reference.parameters["blendWithOriginal"]
                    if let oldBlend, oldBlend.isFinite {
                        typedParameterOverrides["blendWithOriginal"] = .float(100.0 - min(max(oldBlend, 0.0), 100.0))
                    }
                }

                let migrated = try migratedPackage(for: legacyPackage)
                var flowValues: [String: FlowEffectParameterValue] = [:]
                for (key, value) in typedParameterOverrides {
                    guard let definition = legacyPackage.manifest.typedParameters?.first(where: { $0.key == key }),
                          let kind = FlowEffectParameterKind(rawValue: definition.type.rawValue),
                          let converted = FlowEffectLegacyMigrator.convert(value, to: kind) else { continue }
                    flowValues[key] = converted
                }
                for (key, value) in parameterOverrides where flowValues[key] == nil {
                    flowValues[key] = .float(value)
                }
                let instance = FlowEffectInstance(
                    package: migrated,
                    parameterOverrides: flowValues,
                    frame: frame,
                    compositionFrameCount: compositionFrameCount
                )
                let resolved = try await resolveFlowEffectInstance(
                    instance,
                    inputImage: inputImage,
                    atFrame: frame,
                    layer: layer,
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
                    usePreviewProxies: usePreviewProxies,
                    session: session,
                    allowTemporalFrames: allowTemporalFrames
                )
                resolvedNodes.append(resolved)
            } catch {
                NSLog("Flow skipped legacy effect %@ during compatibility rendering: %@",
                      reference.packageID, error.localizedDescription)
            }
        }
        return resolvedNodes
    }

    func resolveFlowEffectInstance(
        _ instance: FlowEffectInstance,
        inputImage: CIImage,
        atFrame frame: Int,
        layer: TimelineLayer,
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
        usePreviewProxies: Bool,
        session: EffectLayerRenderSession,
        allowTemporalFrames: Bool
    ) async throws -> FlowEffectInstance {
        let compositionFrameCount = TimelineEngine.timelineDurationFrames(for: composition)
        let plan = try FlowEffectRenderPlanner.makePlan(
            package: instance.package,
            inputExtent: inputImage.extent,
            requestedOutputBounds: inputImage.extent,
            frame: frame,
            compositionFrameCount: compositionFrameCount,
            typedValues: instance.parameterOverrides
        )
        let dependencies = Set(plan.layerReferences.map(\.layerID))
        if !dependencies.isEmpty {
            _ = try EffectPackageLayerDependencyGraph.renderOrder(
                layerIDs: Set(composition.layers.map(\.id)),
                dependencies: [layer.id: dependencies]
            )
        }

        let temporalProvider: EffectPackageTemporalFrameClosure?
        if allowTemporalFrames && layer.source != .adjustment {
            temporalProvider = EffectPackageTemporalFrameClosure { [weak self] layerID, compositionFrame in
                guard let self, layerID == layer.id else {
                    throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: compositionFrame - frame)
                }
                let maximumLocalFrame = max(layer.durationFrames - 1, 0)
                let localFrame = min(max(compositionFrame - layer.startFrame, 0), maximumLocalFrame)
                guard let temporalImage = await self.image(
                    for: layer,
                    localFrame: localFrame,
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
                ), let converted = self.coreImage(from: temporalImage) else {
                    throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: compositionFrame - frame)
                }
                return converted
            }
        } else {
            temporalProvider = nil
        }

        let layerProvider = EffectPackageLayerReferenceClosure { [weak self] layerID, compositionFrame in
            guard let self else {
                throw EffectPackageRenderPlanningError.missingLayerDependency(layerID)
            }
            return try await self.renderLayerReferenceImage(
                layerID: layerID,
                atFrame: compositionFrame,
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
                usePreviewProxies: usePreviewProxies,
                session: session
            )
        }

        let resolved = try await EffectPackageRenderHost.resolveInputs(
            for: plan,
            temporalLayerID: layer.id,
            currentFrame: frame,
            projectID: project.id,
            compositionID: composition.id,
            compositionRevision: composition.revision,
            outputSize: inputImage.extent.size,
            temporalCache: effectTemporalFrameCache,
            temporalProvider: temporalProvider,
            layerProvider: layerProvider
        )
        return FlowEffectInstance(
            package: instance.package,
            parameterOverrides: instance.parameterOverrides,
            temporalFrames: resolved.temporalFrames,
            layerInputs: resolved.layerInputs,
            frame: frame,
            compositionFrameCount: compositionFrameCount
        )
    }

    func migratedPackage(for package: CompiledEffectPackage) throws -> FlowCompiledEffectPackage {
        packageCacheLock.lock()
        if let cached = migratedFlowPackages[package.manifest.id] {
            packageCacheLock.unlock()
            return cached
        }
        packageCacheLock.unlock()
        let migrated = try FlowEffectLegacyMigrator.compile(package)
        packageCacheLock.lock()
        if let cached = migratedFlowPackages[package.manifest.id] {
            packageCacheLock.unlock()
            return cached
        }
        migratedFlowPackages[package.manifest.id] = migrated
        packageCacheLock.unlock()
        return migrated
    }

    func packageEffectNodes(for layer: TimelineLayer, atFrame frame: Int) throws -> [PackageEffectNode] {
        let references = (layer.packageEffects ?? []).filter(\.isEnabled)
        guard !references.isEmpty else { return [] }
        packageCacheLock.lock()
        let cached = compiledPackages
        packageCacheLock.unlock()
        let packages: [String: CompiledEffectPackage]
        if let cached {
            packages = cached
        } else {
            let installed = try FlowEffectPackageCatalogCache.shared.load().legacyPackages
            let loaded = Dictionary(uniqueKeysWithValues: installed.map { ($0.manifest.id, $0) })
            packageCacheLock.lock()
            if compiledPackages == nil { compiledPackages = loaded }
            packages = compiledPackages ?? loaded
            packageCacheLock.unlock()
        }
        var nodes: [PackageEffectNode] = []
        for reference in references {
            do {
                guard let package = packages[reference.packageID],
                      package.manifest.supportsVersion(reference.packageVersion) else {
                    throw EffectPackageError.packageUnavailable(reference.packageID)
                }
                let parameterOverrides = EffectParameterEvaluator.evaluate(
                    definitions: package.manifest.parameters,
                    baseValues: reference.parameters,
                    keyframes: reference.keyframes ?? [],
                    atFrame: frame
                )
                var typedParameterOverrides = EffectShaderABIV2.evaluatedValues(
                    definitions: package.manifest.typedParameters ?? [],
                    baseValues: reference.typedParameters ?? [:],
                    keyframes: reference.keyframes ?? [],
                    atFrame: frame
                )
                if package.manifest.id == "com.flow.soft-glow",
                   reference.packageVersion == "2.0.0" || reference.packageVersion == "1.0.0" {
                    let oldThreshold = typedParameterOverrides["threshold"]?.components?.first
                        ?? reference.parameters["threshold"]
                    if let oldThreshold, oldThreshold.isFinite {
                        typedParameterOverrides["threshold"] = .float(oldThreshold * 100.0)
                    }
                }
                if package.manifest.id == "com.flow.builtin.color-invert",
                   reference.packageVersion != "2.2.0" {
                    let oldBlend = typedParameterOverrides["blendWithOriginal"]?.components?.first
                        ?? reference.parameters["blendWithOriginal"]
                    if let oldBlend, oldBlend.isFinite {
                        typedParameterOverrides["blendWithOriginal"] = .float(100.0 - min(max(oldBlend, 0.0), 100.0))
                    }
                }
                nodes.append(PackageEffectNode(
                    package: package,
                    parameterOverrides: parameterOverrides,
                    typedParameterOverrides: typedParameterOverrides
                ))
            } catch {
                NSLog("Flow skipped unavailable effect instance %@: %@", reference.packageID, error.localizedDescription)
            }
        }
        return nodes
    }
}
