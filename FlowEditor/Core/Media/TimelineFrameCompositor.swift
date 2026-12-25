import AVFoundation
import CoreImage
import Foundation
import UIKit
import ImageIO
import os

final class EffectLayerRenderSession {
    var activeLayers: Set<UUID> = []
    var renderedLayers: [String: CIImage] = [:]
}


final class CompositionPreviewPixelBufferPool {
    let lock = NSLock()
    var pool: CVPixelBufferPool?
    var dimensions: (width: Int, height: Int)?

    func flush() {
        lock.lock()
        defer { lock.unlock() }
        if let pool { CVPixelBufferPoolFlush(pool, .excessBuffers) }
    }

    func makeBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        if dimensions?.width != width || dimensions?.height != height || pool == nil {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
            var newPool: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &newPool) == kCVReturnSuccess else {
                return nil
            }
            pool = newPool
            dimensions = (width, height)
        }
        var pixelBuffer: CVPixelBuffer?
        guard let pool,
              CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess else {
            return nil
        }
        return pixelBuffer
    }
}

final class TimelineFrameCompositor {
    static let previewProxyMaximumLongEdge: CGFloat = 960

    static func shouldUsePreviewProxy(enabled: Bool, settings: EditorPreviewSettings, renderSize: CGSize) -> Bool {
        guard enabled, settings.useVideoProxies, settings.quality != "Full",
              renderSize.width.isFinite, renderSize.height.isFinite,
              renderSize.width > 0, renderSize.height > 0 else { return false }
        return max(renderSize.width, renderSize.height) <= previewProxyMaximumLongEdge
    }

    static func resolvedRenderScale(
        compositionSize: CGSize,
        outputSize: CGSize?,
        renderScaleOverride: CGFloat?,
        previewDimension: CGFloat
    ) -> CGFloat {
        let width = max(compositionSize.width, 1)
        let height = max(compositionSize.height, 1)
        if let renderScaleOverride, renderScaleOverride.isFinite, renderScaleOverride > 0 {
            return renderScaleOverride
        }
        if let outputSize,
           outputSize.width.isFinite, outputSize.height.isFinite,
           outputSize.width > 0, outputSize.height > 0 {
            return min(outputSize.width / width, outputSize.height / height)
        }
        let dimension = max(previewDimension.isFinite ? previewDimension : 1, 1)
        return min(1, dimension / max(width, height))
    }

    static let signatureLock = NSLock()
    static var signatureCache: [UUID: (revision: Int, packageSignature: String, signature: String)] = [:]
    static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "PreviewPerformance"
    )
    static var isMainThreadForDiagnostics: Bool { Thread.isMainThread }
    let generatorLock = NSLock()
    var generators: [String: AVAssetImageGenerator] = [:]
    var generatorAccessOrder: [String] = []
    let maximumGeneratorCount = 6
    let effectRenderer = MetalEffectRenderer()
    let previewPixelBufferPool = CompositionPreviewPixelBufferPool()
    static let previewPixelBufferContext = CIContext(options: [.cacheIntermediates: false])
    static let previewPixelBufferColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let videoFrameDecoder = PreviewVideoFrameDecoder()
    let previewQualityController = PreviewQualityController()
    let previewScaleLock = NSLock()
    var lastPreviewScale: (projectID: UUID, compositionID: UUID, revision: Int, quality: String, soloLayerID: UUID?, hiddenLayerID: UUID?, scale: CGFloat)?
    let context: CIContext = TimelineFrameCompositor.previewPixelBufferContext
    let requestCoordinator = RenderRequestCoordinator()
    let packageCacheLock = NSLock()
    let mediaDimensionsLock = NSLock()
    var mediaDimensionsCache: [UUID: CGSize] = [:]
    var compiledPackages: [String: CompiledEffectPackage]?
    var migratedFlowPackages: [String: FlowCompiledEffectPackage] = [:]
    var bundledFlowPackagesForCache: [String: FlowCompiledEffectPackage]?
    var installedFlowPackagesForCache: [String: FlowCompiledEffectPackage]?
    var packageChangeObserver: NSObjectProtocol?
    let effectTemporalFrameCache = EffectPackageTemporalFrameCache()
    init() {
        packageChangeObserver = NotificationCenter.default.addObserver(
            forName: .flowEffectPackagesDidChange,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard notification.userInfo?["source"] as? String != "bundled",
                  let self else { return }
            self.packageCacheLock.lock()
            self.compiledPackages = nil
            self.migratedFlowPackages.removeAll()
            self.bundledFlowPackagesForCache = nil
            self.installedFlowPackagesForCache = nil
            self.packageCacheLock.unlock()
        }
    }

    deinit {
        if let packageChangeObserver {
            NotificationCenter.default.removeObserver(packageChangeObserver)
        }
    }

    let rasterLayerCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 128
        cache.totalCostLimit = 64 * 1_024 * 1_024
        return cache
    }()
    let textGlyphLayoutCache: NSCache<NSString, TextGlyphLayoutBox> = {
        let cache = NSCache<NSString, TextGlyphLayoutBox>()
        cache.countLimit = 96
        return cache
    }()

    func invalidateMediaDimensions(for mediaID: UUID) {
        mediaDimensionsLock.lock()
        mediaDimensionsCache.removeValue(forKey: mediaID)
        mediaDimensionsLock.unlock()
    }

    func reloadInstalledEffectPackages() {
        packageCacheLock.lock()
        compiledPackages = nil
        migratedFlowPackages.removeAll()
        packageCacheLock.unlock()
        Self.signatureLock.lock()
        Self.signatureCache.removeAll(keepingCapacity: true)
        Self.signatureLock.unlock()
        effectTemporalFrameCache.removeAll()
        effectRenderer.reloadBundledEffectPackages()
    }



    func imageGenerator(
        for key: String,
        assetURL: URL,
        maximumSize: CGSize,
        tolerance: CMTime
    ) -> AVAssetImageGenerator {
        generatorLock.lock()
        defer { generatorLock.unlock() }
        if let existing = generators[key] {
            generatorAccessOrder.removeAll { $0 == key }
            generatorAccessOrder.append(key)
            return existing
        }
        if generators.count >= maximumGeneratorCount, let oldest = generatorAccessOrder.first {
            generators.removeValue(forKey: oldest)?.cancelAllCGImageGeneration()
            generatorAccessOrder.removeFirst()
        }
        let created = AVAssetImageGenerator(asset: AVURLAsset(url: assetURL))
        created.appliesPreferredTrackTransform = true
        created.maximumSize = maximumSize
        created.requestedTimeToleranceBefore = tolerance
        created.requestedTimeToleranceAfter = tolerance
        generators[key] = created
        generatorAccessOrder.append(key)
        return created
    }

    var pooledMetalTextureBytes: Int {
        effectRenderer.pooledTextureBytes
    }

    func updateMemoryBudget(metalPoolBytes: Int) {
        let budget = max(4 * 1_024 * 1_024, metalPoolBytes)
        rasterLayerCache.totalCostLimit = budget
        effectRenderer.updateMemoryBudget(maximumPooledBytes: metalPoolBytes)
    }

    func reduceForMemoryPressure(metalPoolBytes: Int, decodedFrameBytes: Int? = nil) {
        updateMemoryBudget(metalPoolBytes: metalPoolBytes)
        effectTemporalFrameCache.removeAll()
        previewPixelBufferPool.flush()
        rasterLayerCache.removeAllObjects()
        textGlyphLayoutCache.removeAllObjects()
        context.clearCaches()
        if let decodedFrameBytes {
            Task { await videoFrameDecoder.trimMemory(to: decodedFrameBytes) }
        } else {
            Task { await videoFrameDecoder.cancelAll() }
        }
        previewQualityController.reduceForMemoryPressure()
    }



    func cancelActiveRender() {
        requestCoordinator.cancel()
        generatorLock.lock()
        let activeGenerators = Array(generators.values)
        generatorLock.unlock()
        activeGenerators.forEach { $0.cancelAllCGImageGeneration() }
        // Keep the decoder's recent-frame ring and reader sessions across ordinary seeks.
        // The cancelled render task stops its own decode loop; memory-pressure and purge
        // paths explicitly release the decoder cache.
    }

    func releaseResources() {
        cancelActiveRender()
        previewPixelBufferPool.flush()
        Task { await videoFrameDecoder.cancelAll() }
        generatorLock.lock()
        generators.removeAll()
        generatorAccessOrder.removeAll()
        generatorLock.unlock()
        context.clearCaches()
        effectTemporalFrameCache.removeAll()
        rasterLayerCache.removeAllObjects()
        effectRenderer.releaseResources()
        previewQualityController.reduceForMemoryPressure()
    }

    static func requiresVisualSource(for layer: TimelineLayer, media: [MediaAsset]) -> Bool {
        switch layer.source {
        case .media:
            guard let mediaID = layer.sourceMediaID,
                  let asset = media.first(where: { $0.id == mediaID }) else {
                return true
            }
            return asset.kind != .audio
        case .shape, .text, .precomposition, .camera:
            return true
        case .null, .adjustment, .group:
            return false
        }
    }

    func beginRequest(projectID: UUID, composition: TimelineComposition, frame: Int, width: Int, height: Int, soloLayerID: UUID? = nil, hiddenLayerID: UUID? = nil) -> UUID {
        return requestCoordinator.begin(RenderRequestIdentity(projectID: projectID, compositionID: composition.id,
            compositionRevision: composition.revision, frame: max(frame, 0), width: max(width, 1), height: max(height, 1),
            colourSpace: "linear-srgb-premultiplied-v2-nv12",
            effectStackRevision: effectStackSignature(for: composition) + (soloLayerID.map { ":solo:\($0.uuidString)" } ?? "") + (hiddenLayerID.map { ":hidden:\($0.uuidString)" } ?? "")))
    }

    func previewRenderScale(
        for composition: TimelineComposition,
        project: EditorProject,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> CGFloat {
        previewScaleLock.lock()
        let cachedScale = lastPreviewScale.flatMap { cached -> CGFloat? in
            guard cached.projectID == project.id,
                  cached.compositionID == composition.id,
                  cached.revision == composition.revision,
                  cached.quality == project.previewSettings.quality,
                  cached.soloLayerID == soloLayerID,
                  cached.hiddenLayerID == hiddenLayerID else { return nil }
            return cached.scale
        }
        previewScaleLock.unlock()
        if let cachedScale { return cachedScale }
        let dimension = previewDimension(for: project.previewSettings.quality)
        return min(1, dimension / max(CGFloat(composition.width), CGFloat(composition.height)))
    }

    func activeCacheVariant(
        for composition: TimelineComposition,
        project: EditorProject,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> String {
        let scale = previewRenderScale(
            for: composition,
            project: project,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        return cacheVariantWithContracts(
            for: composition,
            project: project,
            renderScaleOverride: scale,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
    }

    func rememberPreviewScale(
        _ scale: CGFloat,
        for composition: TimelineComposition,
        project: EditorProject,
        soloLayerID: UUID?,
        hiddenLayerID: UUID?
    ) {
        previewScaleLock.lock()
        lastPreviewScale = (
            project.id,
            composition.id,
            composition.revision,
            project.previewSettings.quality,
            soloLayerID,
            hiddenLayerID,
            scale
        )
        previewScaleLock.unlock()
    }

    static func cacheVariant(for composition: TimelineComposition, project: EditorProject, renderScaleOverride: CGFloat? = nil, soloLayerID: UUID? = nil, hiddenLayerID: UUID? = nil) -> String {
        let dimension: CGFloat
        switch project.previewSettings.quality {
        case "Full": dimension = 1080
        case "Half": dimension = 540
        case "Quarter": dimension = 270
        case "Eighth": dimension = 135
        case "1/16": dimension = 67.5
        default: dimension = 540
        }
        let previewScale = min(1, dimension / max(CGFloat(composition.width), CGFloat(composition.height)))
        let scale = renderScaleOverride.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? previewScale
        let width = max(Int(CGFloat(composition.width) * scale), 1)
        let height = max(Int(CGFloat(composition.height) * scale), 1)
        let resolutionIdentity = project.previewSettings.quality == "Auto" ? "auto" : "w\(width)-h\(height)"
        let soloVariant = soloLayerID.map { "-solo-\($0.uuidString)" } ?? ""
        let hiddenVariant = hiddenLayerID.map { "-hidden-\($0.uuidString)" } ?? ""
        let proxyDescriptor = project.previewSettings.useVideoProxies
            ? project.media.filter { $0.kind == .video }.sorted { $0.id.uuidString < $1.id.uuidString }
                .map { "\($0.id.uuidString):\($0.previewProxyPath ?? "original")" }.joined(separator: "|")
            : "disabled"
        let proxyHash = proxyDescriptor.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return "\(resolutionIdentity)-linear-srgb-v2-nv12-p\(String(proxyHash, radix: 16))-e\(Self.staticEffectStackSignature(for: composition))\(soloVariant)\(hiddenVariant)"
    }

    func installedPackageSnapshot() -> [String: CompiledEffectPackage] {
        packageCacheLock.lock()
        let cached = compiledPackages
        packageCacheLock.unlock()
        if let cached { return cached }
        let loaded = (try? FlowEffectPackageCatalogCache.shared.load().legacyPackages) ?? []
        let packages = Dictionary(uniqueKeysWithValues: loaded.map { ($0.manifest.id, $0) })
        packageCacheLock.lock()
        if compiledPackages == nil { compiledPackages = packages }
        let result = compiledPackages ?? packages
        packageCacheLock.unlock()
        return result
    }

    func bundledPackageSnapshot() -> [String: CompiledEffectPackage] {
        installedPackageSnapshot()
    }

    func installedFlowPackageSnapshot() -> [String: FlowCompiledEffectPackage] {
        packageCacheLock.lock()
        let cached = installedFlowPackagesForCache
        packageCacheLock.unlock()
        if let cached { return cached }

        let loaded = (try? FlowEffectPackageCatalogCache.shared.load().flowPackages) ?? []
        let packages = Dictionary(uniqueKeysWithValues: loaded.map { ($0.manifest.id, $0) })
        packageCacheLock.lock()
        if installedFlowPackagesForCache == nil { installedFlowPackagesForCache = packages }
        let result = installedFlowPackagesForCache ?? packages
        packageCacheLock.unlock()
        return result
    }

    func bundledFlowPackageSnapshot() -> [String: FlowCompiledEffectPackage] {
        installedFlowPackageSnapshot()
    }

    func packageContractSignature(for composition: TimelineComposition) -> String {
        let installedReferences = composition.layers.flatMap { $0.packageEffects ?? [] }
        let builtInEffects = composition.layers.flatMap { ($0.effects ?? []).filter(\.isEnabled) }
        guard !installedReferences.isEmpty || !builtInEffects.isEmpty else { return "" }

        let installedFlow = installedReferences.isEmpty ? [:] : installedFlowPackageSnapshot()
        let installedLegacy = installedReferences.isEmpty ? [:] : installedPackageSnapshot()
        let bundled = builtInEffects.isEmpty ? [:] : bundledFlowPackageSnapshot()
        var descriptors: [String] = []

        for layer in composition.layers {
            for reference in layer.packageEffects ?? [] {
                let normalizedID = FlowEffectParameterValueBridge.normalizedPackageID(reference.packageID)
                if let package = installedFlow[normalizedID] {
                    let manifest = package.manifest
                    let offsets = (manifest.temporal?.frameOffsets ?? []).sorted().map(String.init).joined(separator: ",")
                    let inputs = (manifest.layerInputs ?? []).map { "\($0.key):\($0.required)" }.joined(separator: ",")
                    descriptors.append([
                        "installed-flow", layer.id.uuidString, normalizedID, reference.packageVersion,
                        manifest.version, package.shaderSHA256 ?? "",
                        String(manifest.inputPadding ?? 0), String(manifest.outputExpansion ?? 0),
                        String(manifest.requiresFullFrame == true), offsets, inputs
                    ].joined(separator: ":"))
                } else if let package = installedLegacy[reference.packageID] {
                    let contract = package.manifest.rendering ?? EffectPackageRenderContract()
                    let offsets = contract.temporalFrameOffsets.sorted().map(String.init).joined(separator: ",")
                    let inputs = contract.layerInputs.map { "\($0.key):\($0.required)" }.joined(separator: ",")
                    descriptors.append([
                        "installed-legacy", layer.id.uuidString, reference.packageID, reference.packageVersion,
                        package.manifest.version, package.shaderDigest,
                        String(contract.inputPadding), String(contract.outputExpansion), String(contract.requiresFullFrame == true), offsets, inputs
                    ].joined(separator: ":"))
                } else {
                    descriptors.append("installed:\(layer.id):\(reference.packageID):\(reference.packageVersion):unavailable")
                }
            }
            for effect in (layer.effects ?? []).filter(\.isEnabled) {
                let packageID = effect.kind.builtInPackageID.replacingOccurrences(
                    of: "com.flow.",
                    with: "com.flow."
                )
                guard let package = bundled[packageID] else {
                    descriptors.append("builtin:\(layer.id):\(packageID):unavailable")
                    continue
                }
                let manifest = package.manifest
                let offsets = (manifest.temporal?.frameOffsets ?? []).sorted().map(String.init).joined(separator: ",")
                let inputs = (manifest.layerInputs ?? []).map { "\($0.key):\($0.required)" }.joined(separator: ",")
                descriptors.append([
                    "builtin", layer.id.uuidString, packageID,
                    manifest.version, package.shaderSHA256 ?? "",
                    String(manifest.inputPadding ?? 0), String(manifest.outputExpansion ?? 0),
                    String(manifest.requiresFullFrame == true), offsets, inputs
                ].joined(separator: ":"))
            }
        }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in descriptors.joined(separator: "|").utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    func effectStackSignature(for composition: TimelineComposition) -> String {
        let packageSignature = packageContractSignature(for: composition)
        Self.signatureLock.lock()
        if let cached = Self.signatureCache[composition.id],
           cached.revision == composition.revision,
           cached.packageSignature == packageSignature {
            Self.signatureLock.unlock()
            return cached.signature
        }
        struct Descriptor: Codable {
            let layerID: UUID
            let effects: [TimelineEffect]?
            let packageEffects: [TimelinePackageEffect]?
        }
        let descriptors = composition.layers.map {
            Descriptor(layerID: $0.id, effects: $0.effects, packageEffects: $0.packageEffects)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = (try? encoder.encode(descriptors)) ?? Data()
        data.append(Data(packageSignature.utf8))
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        let signature = String(hash, radix: 16)
        if Self.signatureCache.count >= 128 && Self.signatureCache[composition.id] == nil {
            Self.signatureCache.removeAll(keepingCapacity: true)
        }
        Self.signatureCache[composition.id] = (composition.revision, packageSignature, signature)
        Self.signatureLock.unlock()
        return signature
    }

    func cacheVariantWithContracts(
        for composition: TimelineComposition,
        project: EditorProject,
        renderScaleOverride: CGFloat? = nil,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> String {
        let dimension: CGFloat
        switch project.previewSettings.quality {
        case "Full": dimension = 1080
        case "Half": dimension = 540
        case "Quarter": dimension = 270
        case "Eighth": dimension = 135
        case "1/16": dimension = 67.5
        default: dimension = 540
        }
        let previewScale = min(1, dimension / max(CGFloat(composition.width), CGFloat(composition.height)))
        let scale = renderScaleOverride.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? previewScale
        let width = max(Int(CGFloat(composition.width) * scale), 1)
        let height = max(Int(CGFloat(composition.height) * scale), 1)
        let resolutionIdentity = project.previewSettings.quality == "Auto" ? "auto" : "w\(width)-h\(height)"
        let soloVariant = soloLayerID.map { "-solo-\($0.uuidString)" } ?? ""
        let hiddenVariant = hiddenLayerID.map { "-hidden-\($0.uuidString)" } ?? ""
        let proxyDescriptor = project.previewSettings.useVideoProxies
            ? project.media.filter { $0.kind == .video }.sorted { $0.id.uuidString < $1.id.uuidString }
                .map { "\($0.id.uuidString):\($0.previewProxyPath ?? "original")" }.joined(separator: "|")
            : "disabled"
        let proxyHash = proxyDescriptor.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return "\(resolutionIdentity)-linear-srgb-v2-nv12-p\(String(proxyHash, radix: 16))-e\(effectStackSignature(for: composition))\(soloVariant)\(hiddenVariant)"
    }

    static func staticEffectStackSignature(for composition: TimelineComposition) -> String {
        struct Descriptor: Codable {
            let layerID: UUID
            let effects: [TimelineEffect]?
            let packageEffects: [TimelinePackageEffect]?
        }
        let descriptors = composition.layers.map {
            Descriptor(layerID: $0.id, effects: $0.effects, packageEffects: $0.packageEffects)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(descriptors)) ?? Data()
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }

    func makeRenderer(size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    func transparentCanvas(using renderer: UIGraphicsImageRenderer, size: CGSize) -> UIImage {
        renderer.image { output in
            output.cgContext.clear(CGRect(origin: .zero, size: size))
        }
    }

    static func previewDimension(for quality: String, autoDimension: CGFloat) -> CGFloat {
        switch quality {
        case "Full": return 1080
        case "Half": return 540
        case "Quarter": return 270
        case "Eighth": return 135
        case "1/16": return 67.5
        default: return autoDimension
        }
    }


}
