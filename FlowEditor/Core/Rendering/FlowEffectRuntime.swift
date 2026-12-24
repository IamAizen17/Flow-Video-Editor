import CoreGraphics
import CryptoKit
import CoreImage
import Foundation
import Metal
import os

struct FlowEffectPackageCatalogSnapshot {
    let legacyPackages: [CompiledEffectPackage]
    let legacyDiagnostics: [String]
    let flowPackages: [FlowCompiledEffectPackage]
}

final class FlowEffectPackageCatalogCache {
    static let shared = FlowEffectPackageCatalogCache()
    private let condition = NSCondition()
    private var cachedSnapshot: FlowEffectPackageCatalogSnapshot?
    private var didInstallBundledPackages = false
    private var isLoading = false
    private var invalidationGeneration: UInt64 = 0
    private var packageChangeObserver: NSObjectProtocol?

    private init() {
        packageChangeObserver = NotificationCenter.default.addObserver(
            forName: .flowEffectPackagesDidChange, object: nil, queue: nil
        ) { [weak self] notification in
            guard notification.userInfo?["source"] as? String != "bundled" else { return }
            self?.invalidate()
        }
    }

    deinit {
        if let packageChangeObserver { NotificationCenter.default.removeObserver(packageChangeObserver) }
    }

    func load() throws -> FlowEffectPackageCatalogSnapshot {
        condition.lock()
        while isLoading { condition.wait() }
        if let cachedSnapshot {
            condition.unlock()
            return cachedSnapshot
        }
        isLoading = true
        let loadGeneration = invalidationGeneration
        condition.unlock()

        do {
            let legacyPackages: [CompiledEffectPackage]
            let legacyDiagnostics: [String]
            do {
                let service = try EffectPackageService()
                legacyPackages = try service.installedPackages()
                legacyDiagnostics = service.lastLoadDiagnostics
            } catch {
                legacyPackages = []
                legacyDiagnostics = [error.localizedDescription]
            }
            let archiveService = FlowEffectPackageArchiveService()
            let flowPackages: [FlowCompiledEffectPackage]
            if didInstallBundledPackages {
                flowPackages = try archiveService.installedPackages()
            } else {
                flowPackages = try archiveService.installBundledPackages()
                didInstallBundledPackages = true
            }
            let snapshot = FlowEffectPackageCatalogSnapshot(
                legacyPackages: legacyPackages,
                legacyDiagnostics: legacyDiagnostics,
                flowPackages: flowPackages
            )
            condition.lock()
            guard invalidationGeneration == loadGeneration else {
                condition.unlock()
                throw EffectPackageError.fileOperation("The effect catalog changed while loading.")
            }
            cachedSnapshot = snapshot
            isLoading = false
            condition.broadcast()
            condition.unlock()
            return snapshot
        } catch {
            condition.lock()
            let shouldRetry = invalidationGeneration != loadGeneration
            isLoading = false
            condition.broadcast()
            condition.unlock()
            if shouldRetry { return try load() }
            throw error
        }
    }

    func snapshotIfLoaded() -> FlowEffectPackageCatalogSnapshot? {
        condition.lock()
        defer { condition.unlock() }
        return cachedSnapshot
    }

    func preload() { _ = try? load() }

    func invalidate() {
        condition.lock()
        invalidationGeneration &+= 1
        cachedSnapshot = nil
        condition.unlock()
    }
}

struct FlowEffectInstance {
    let package: FlowCompiledEffectPackage
    let parameterOverrides: [String: FlowEffectParameterValue]
    let temporalFrames: [Int: CIImage]
    let layerInputs: [String: CIImage]
    let frame: Int
    let compositionFrameCount: Int

    init(
        package: FlowCompiledEffectPackage,
        parameterOverrides: [String: FlowEffectParameterValue] = [:],
        temporalFrames: [Int: CIImage] = [:],
        layerInputs: [String: CIImage] = [:],
        frame: Int = 0,
        compositionFrameCount: Int = 1
    ) {
        self.package = package
        self.parameterOverrides = parameterOverrides
        self.temporalFrames = temporalFrames
        self.layerInputs = layerInputs
        self.frame = max(frame, 0)
        self.compositionFrameCount = max(compositionFrameCount, 1)
    }
}

enum FlowEffectExecutionContextV1 {
    static func pack(_ plan: EffectPackageRenderPlan, layerInputCount: Int) throws -> Data {
        guard plan.inputRegion.width > 0, plan.inputRegion.height > 0,
              plan.outputBounds.width > 0, plan.outputBounds.height > 0 else {
            throw EffectPackageError.invalidPackage("Flow ABI v1 render dimensions must be positive.")
        }
        let base = try EffectPackageExecutionContextV2.pack(plan, layerInputCount: layerInputCount)
        let scale = SIMD4<Float>(
            Float(plan.inputRegion.width / plan.outputBounds.width),
            Float(plan.inputRegion.height / plan.outputBounds.height),
            Float(plan.outputBounds.width / max(plan.sourceExtent.width, 1)),
            Float(plan.outputBounds.height / max(plan.sourceExtent.height, 1))
        )
        guard [scale.x, scale.y, scale.z, scale.w].allSatisfy(\.isFinite) else {
            throw EffectPackageError.invalidPackage("Flow ABI v1 render scale exceeds float32 range.")
        }
        var data = base
        var packedScale = scale
        withUnsafeBytes(of: &packedScale) { data.append(contentsOf: $0) }
        return data
    }
}

enum FlowEffectParameterPacker {
    static func pack(
        manifest: FlowEffectPackageManifest,
        overrides: [String: FlowEffectParameterValue],
        layerInputIndices: [String: Int]
    ) throws -> EffectParameterBufferPayloadV2 {
        let definitions = flatten(manifest.parameters)
        let keys = Set(definitions.map(\.key))
        guard keys.count == definitions.count, Set(overrides.keys).isSubset(of: keys) else {
            throw EffectPackageError.invalidPackage("Flow effect parameters contain duplicate or undeclared keys.")
        }
        let legacyDefinitions = try definitions.compactMap { definition -> EffectPackageTypedParameter? in
            guard definition.type != .group, definition.type != .button else { return nil }
            guard let type = legacyType(definition.type),
                  let value = definition.defaultValue,
                  let legacyDefault = legacyValue(value, as: type) else {
                throw EffectPackageError.invalidPackage("Parameter \(definition.key) is not supported by the current Metal value layout.")
            }
            let options: [EffectPackageOption]
            if let declaredOptions = definition.options, !declaredOptions.isEmpty {
                options = declaredOptions
            } else if definition.type == .channelSelector {
                options = ["rgba", "luminance", "red", "green", "blue", "alpha"].map {
                    EffectPackageOption(id: $0, title: $0.capitalized)
                }
            } else if definition.type == .lut, let path = definition.lutFile {
                options = [EffectPackageOption(id: path, title: "LUT")]
            } else {
                options = []
            }
            return EffectPackageTypedParameter(
                key: definition.key,
                title: definition.title,
                type: type,
                defaultValue: legacyDefault,
                minimum: definition.minimum,
                maximum: definition.maximum,
                step: definition.step,
                unit: definition.unit,
                animatable: definition.animatable,
                interpolation: definition.interpolation,
                group: nil,
                options: options.isEmpty ? nil : options.map { EffectPackageOption(id: $0.id, title: $0.title) }
            )
        }
        var values: [String: EffectParameterValue] = [:]
        for (key, value) in overrides {
            guard let definition = definitions.first(where: { $0.key == key }) else {
                throw EffectPackageError.invalidPackage("Parameter \(key) cannot be converted to the Flow shader value layout.")
            }
            if definition.type == .lut {
                guard value.validated(for: .lut), value.string == definition.lutFile else {
                    throw EffectPackageError.invalidPackage("LUT parameter \(key) must reference its declared package resource.")
                }
            }
            guard let type = legacyType(definition.type),
                  let converted = legacyValue(value, as: type) else {
                throw EffectPackageError.invalidPackage("Parameter \(key) cannot be converted to the Flow shader value layout.")
            }
            values[key] = converted
        }
        let payload = try EffectShaderABIV2.pack(
            definitions: legacyDefinitions,
            overrides: values,
            layerInputIndices: layerInputIndices
        )
        var records = payload.records
        var magic = UInt32(0x41535452).littleEndian
        var version = UInt32(1).littleEndian
        withUnsafeBytes(of: &magic) { records.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: &version) { records.replaceSubrange(4..<8, with: $0) }
        return .init(records: records, pathPoints: payload.pathPoints)
    }

    static func flatten(_ definitions: [FlowEffectParameterDefinition]) -> [FlowEffectParameterDefinition] {
        definitions.flatMap { definition in
            definition.type == .group ? flatten(definition.children ?? []) : [definition]
        }
    }

    static func legacyType(_ type: FlowEffectParameterKind) -> EffectPackageParameterType? {
        switch type {
        case .gradientCurve: return .path
        case .qualifier: return .color
        case .channelSelector, .lut: return .enumeration
        default: return EffectPackageParameterType(rawValue: type.rawValue)
        }
    }

    static func legacyValue(_ value: FlowEffectParameterValue, as type: EffectPackageParameterType) -> EffectParameterValue? {
        switch type {
        case .float: return value.components?.first.map(EffectParameterValue.float)
        case .angle: return value.components?.first.map(EffectParameterValue.angle)
        case .integer: return value.integer.map(EffectParameterValue.integer)
        case .boolean: return value.boolean.map(EffectParameterValue.boolean)
        case .color: return value.components.flatMap { $0.count == 4 ? .color($0[0], $0[1], $0[2], $0[3]) : nil }
        case .point: return value.components.flatMap { $0.count == 2 ? .point($0[0], $0[1]) : nil }
        case .point3D: return value.components.flatMap { $0.count == 3 ? .point3D($0[0], $0[1], $0[2]) : nil }
        case .enumeration: return value.string.map(EffectParameterValue.enumeration)
        case .path: return value.points.map(EffectParameterValue.path)
        case .layer: return .layer(value.string ?? "")
        case .group, .button: return nil
        }
    }
}

final class FlowMetalPackageEffectExecutor {
    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "FlowEffectPerformance"
    )
    private let bridge = MetalTextureBridge()
    private let lutTextureCache = FlowEffectLUTTextureCache()

    private func installedPackagesForLook() throws -> [FlowCompiledEffectPackage] {
        try FlowEffectPackageCatalogCache.shared.load().flowPackages
    }

    func apply(
        _ image: CIImage,
        packages: [FlowEffectInstance],
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CIImage {
        var output = image
        for instance in packages {
            let chain = try resolvedLookChain(for: instance)
            for effect in chain {
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID,
                            "effect=%{public}@ frame=%d", effect.package.manifest.id as NSString, effect.frame)
                do {
                    output = try apply(effect, to: output, context: context, requestedOutputBounds: requestedOutputBounds)
                    os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID)
                } catch {
                    os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID)
                    throw error
                }
            }
        }
        return output
    }

    func applyAsync(
        _ image: CIImage,
        packages: [FlowEffectInstance],
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) async throws -> CIImage {
        var output = image
        for instance in packages {
            let chain = try resolvedLookChain(for: instance)
            for effect in chain {
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID,
                            "effect=%{public}@ frame=%d", effect.package.manifest.id as NSString, effect.frame)
                do {
                    output = try await applyAsync(effect, to: output, context: context, requestedOutputBounds: requestedOutputBounds)
                    os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID)
                } catch {
                    os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffect", signpostID: signpostID)
                    throw error
                }
            }
        }
        return output
    }

    private func resolvedLookChain(for instance: FlowEffectInstance) throws -> [FlowEffectInstance] {
        guard instance.package.manifest.packageKind == .look else {
            return [instance]
        }
        let installed = try installedPackagesForLook()
        return try FlowEffectLookChainResolver.resolve(instance, availablePackages: installed)
    }

    private func apply(
        _ instance: FlowEffectInstance,
        to image: CIImage,
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) throws -> CIImage {
        guard context.backend != .cpu, let device = context.metalDevice,
              let cache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }
        let manifest = instance.package.manifest
        guard manifest.packageKind == .effect, !manifest.passes.isEmpty else {
            throw EffectPackageError.invalidPackage("Look packages must be expanded into their ordered effect tools before execution.")
        }
        let lutBindings = try lutTextureCache.bindings(
            for: manifest,
            packageURL: instance.package.packageURL,
            device: device
        )
        let lutContextBuffer = makeLUTContextBuffer(lutBindings, device: device)
        let values = resolvedValues(manifest: manifest, overrides: instance.parameterOverrides)
        let layerDeclarations = manifest.layerInputs ?? []
        var layerIndices: [String: Int] = [:]
        for (index, declaration) in layerDeclarations.enumerated() where instance.layerInputs[declaration.key] != nil {
            layerIndices[declaration.key] = index
        }
        let payload = try FlowEffectParameterPacker.pack(manifest: manifest, overrides: values, layerInputIndices: layerIndices)
        let baseExtent = image.extent.integral
        let requestedBounds = (requestedOutputBounds ?? baseExtent).integral
        let outputBounds = requestedBounds.insetBy(
            dx: -CGFloat(manifest.outputExpansion ?? 0),
            dy: -CGFloat(manifest.outputExpansion ?? 0)
        )
        guard !outputBounds.isNull, !outputBounds.isInfinite,
              outputBounds.width.isFinite, outputBounds.height.isFinite,
              outputBounds.width > 0, outputBounds.height > 0 else {
            throw MetalTextureBridgeError.invalidExtent
        }
        var outputImage = image
        var outputTextures: [MTLTexture] = []
        for pass in manifest.passes {
            guard let function = instance.package.functions[pass.id] else {
                throw EffectPackageError.invalidPackage("Render pass \(pass.id) was not compiled.")
            }
            let inputExtent = outputImage.extent.integral
            let input = try bridge.makeInputTexture(from: outputImage, bounds: inputExtent, context: context)
            defer { pool.recycle(input) }
            var textures: [Int: MTLTexture] = [0: input]
            for (index, binding) in lutBindings.enumerated() {
                textures[FlowEffectLUTBinding.textureBaseIndex + index] = binding.texture
            }
            var auxiliary: [MTLTexture] = []
            defer { for texture in auxiliary { pool.recycle(texture) } }
            for (index, declaration) in layerDeclarations.enumerated() {
                guard let layer = instance.layerInputs[declaration.key] else {
                    if declaration.required { throw EffectPackageRenderPlanningError.missingLayerReference(key: declaration.key) }
                    continue
                }
                let texture = try bridge.makeInputTexture(from: layer, context: context)
                auxiliary.append(texture)
                textures[2 + index] = texture
            }
            let offsets = (manifest.temporal?.frameOffsets ?? []).sorted()
            for (index, offset) in offsets.enumerated() {
                guard let temporal = instance.temporalFrames[offset] else {
                    throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: offset)
                }
                let texture = try bridge.makeInputTexture(from: temporal, context: context)
                auxiliary.append(texture)
                textures[10 + index] = texture
            }
            let scale = pass.scale
            let width = max(1, Int((outputBounds.width * scale).rounded()))
            let height = max(1, Int((outputBounds.height * scale).rounded()))
            guard width <= 16_384, height <= 16_384,
                  let output = pool.acquire(width: width, height: height, pixelFormat: context.texturePixelFormat,
                                            usage: [.shaderRead, .shaderWrite], storageMode: .private) else {
                throw MetalTextureBridgeError.textureAllocationFailed
            }
            outputTextures.append(output)
            textures[1] = output
            let bounds = CGRect(x: outputBounds.minX, y: outputBounds.minY, width: CGFloat(width), height: CGFloat(height))
            let temporalRequests = offsets.map { offset in
                EffectPackageTemporalFrameRequest(
                    offset: offset,
                    compositionFrame: min(max(instance.frame + offset, 0), instance.compositionFrameCount - 1)
                )
            }
            let layerReferences = layerDeclarations.compactMap { declaration -> EffectPackageLayerReference? in
                guard let rawID = values[declaration.key]?.string, let id = UUID(uuidString: rawID) else { return nil }
                return .init(parameterKey: declaration.key, layerID: id, required: declaration.required)
            }
            let plan = EffectPackageRenderPlan(
                inputRegion: inputExtent,
                outputBounds: bounds,
                sourceExtent: baseExtent,
                temporalFrames: temporalRequests,
                layerReferences: layerReferences,
                cacheIdentity: "\(manifest.id):\(manifest.version):\(pass.id)"
            )
            let contextData = try FlowEffectExecutionContextV1.pack(plan, layerInputCount: layerIndices.values.max().map { $0 + 1 } ?? 0)
            guard let records = makeBuffer(payload.records, device: device),
                  let paths = makeBuffer(payload.pathPoints, device: device),
                  let renderContext = makeBuffer(contextData, device: device) else {
                throw MetalExecutionError.commandExecutionFailed("Unable to allocate Flow ABI v1 execution buffers.")
            }
            let pipeline = try cache.pipeline(
                library: instance.package.library!,
                functionName: pass.entryPoint,
                cacheKey: "\(manifest.id):\(manifest.version):\(instance.package.shaderSHA256 ?? ""):\(pass.id)"
            )
            _ = function
            let commandBuffer = try dispatcher.makeCommandBuffer()
            var buffers: [Int: MTLBuffer] = [0: records, 1: paths, 2: renderContext]
            if let lutContextBuffer { buffers[FlowEffectLUTBinding.contextBufferIndex] = lutContextBuffer }
            try dispatcher.encode(
                pipeline: pipeline,
                threadCount: MTLSize(width: width, height: height, depth: 1),
                textures: textures,
                buffers: buffers,
                into: commandBuffer
            )
            commandBuffer.commit()
            try dispatcher.waitForCompletion(commandBuffer)
            outputImage = try bridge.makeImage(from: output, origin: bounds.origin)
        }
        guard let finalTexture = outputTextures.last else { return image }
        for texture in outputTextures.dropLast() { pool.recycle(texture) }
        if requestedOutputBounds != nil {
            outputImage = outputImage.cropped(to: requestedBounds)
        }
        _ = finalTexture
        return outputImage
    }
    private func applyAsync(
        _ instance: FlowEffectInstance,
        to image: CIImage,
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) async throws -> CIImage {
        guard context.backend != .cpu, let device = context.metalDevice,
              let cache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }
        let manifest = instance.package.manifest
        guard manifest.packageKind == .effect, !manifest.passes.isEmpty else {
            throw EffectPackageError.invalidPackage("Look packages must be expanded into their ordered effect tools before execution.")
        }
        let lutBindings = try lutTextureCache.bindings(
            for: manifest,
            packageURL: instance.package.packageURL,
            device: device
        )
        let lutContextBuffer = makeLUTContextBuffer(lutBindings, device: device)
        let values = resolvedValues(manifest: manifest, overrides: instance.parameterOverrides)
        let layerDeclarations = manifest.layerInputs ?? []
        var layerIndices: [String: Int] = [:]
        for (index, declaration) in layerDeclarations.enumerated() where instance.layerInputs[declaration.key] != nil {
            layerIndices[declaration.key] = index
        }
        let payload = try FlowEffectParameterPacker.pack(manifest: manifest, overrides: values, layerInputIndices: layerIndices)
        let baseExtent = image.extent.integral
        let requestedBounds = (requestedOutputBounds ?? baseExtent).integral
        let outputBounds = requestedBounds.insetBy(
            dx: -CGFloat(manifest.outputExpansion ?? 0),
            dy: -CGFloat(manifest.outputExpansion ?? 0)
        )
        guard !outputBounds.isNull, !outputBounds.isInfinite,
              outputBounds.width.isFinite, outputBounds.height.isFinite,
              outputBounds.width > 0, outputBounds.height > 0 else {
            throw MetalTextureBridgeError.invalidExtent
        }

        // Upload the source and auxiliary inputs once. Consecutive passes consume the
        // previous pass's private Metal texture directly, avoiding a CIImage round-trip.
        let initialInput = try bridge.makeInputTexture(from: image, bounds: baseExtent, context: context)
        var auxiliaryTextures: [MTLTexture] = []
        var outputTextures: [MTLTexture] = []
        var executionBuffers: [MTLBuffer] = []
        var didComplete = false
        defer {
            for buffer in executionBuffers { context.bufferPool?.recycle(buffer) }
            pool.recycle(initialInput)
            for texture in auxiliaryTextures { pool.recycle(texture) }
            if didComplete {
                for texture in outputTextures.dropLast() { pool.recycle(texture) }
            } else {
                for texture in outputTextures { pool.recycle(texture) }
            }
        }

        var sharedTextures: [Int: MTLTexture] = [:]
        for (index, binding) in lutBindings.enumerated() {
            sharedTextures[FlowEffectLUTBinding.textureBaseIndex + index] = binding.texture
        }
        for (index, declaration) in layerDeclarations.enumerated() {
            guard let layer = instance.layerInputs[declaration.key] else {
                if declaration.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: declaration.key)
                }
                continue
            }
            let texture = try bridge.makeInputTexture(from: layer, context: context)
            auxiliaryTextures.append(texture)
            sharedTextures[2 + index] = texture
        }
        let offsets = (manifest.temporal?.frameOffsets ?? []).sorted()
        for (index, offset) in offsets.enumerated() {
            guard let temporal = instance.temporalFrames[offset] else {
                throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: offset)
            }
            let texture = try bridge.makeInputTexture(from: temporal, context: context)
            auxiliaryTextures.append(texture)
            sharedTextures[10 + index] = texture
        }

        // Parameter and path records are invariant across this effect's passes.
        // Allocate them once and keep them alive until the shared command buffer completes.
        let recordsBuffer = context.bufferPool?.acquire(data: payload.records) ?? makeBuffer(payload.records, device: device)
        if let recordsBuffer { executionBuffers.append(recordsBuffer) }
        let pathsBuffer = context.bufferPool?.acquire(data: payload.pathPoints) ?? makeBuffer(payload.pathPoints, device: device)
        if let pathsBuffer { executionBuffers.append(pathsBuffer) }
        guard let records = recordsBuffer, let paths = pathsBuffer else {
            throw MetalExecutionError.commandExecutionFailed("Unable to allocate Flow ABI v1 parameter buffers.")
        }
        let commandBuffer = try dispatcher.makeCommandBuffer()
        var currentTexture = initialInput
        var currentExtent = baseExtent
        var finalBounds = baseExtent

        for pass in manifest.passes {
            guard instance.package.functions[pass.id] != nil else {
                throw EffectPackageError.invalidPackage("Render pass \(pass.id) was not compiled.")
            }
            let scale = pass.scale
            let width = max(1, Int((outputBounds.width * scale).rounded()))
            let height = max(1, Int((outputBounds.height * scale).rounded()))
            guard width <= 16_384, height <= 16_384,
                  let output = pool.acquire(width: width, height: height, pixelFormat: context.texturePixelFormat,
                                            usage: [.shaderRead, .shaderWrite], storageMode: .private) else {
                throw MetalTextureBridgeError.textureAllocationFailed
            }
            outputTextures.append(output)
            let bounds = CGRect(x: outputBounds.minX, y: outputBounds.minY, width: CGFloat(width), height: CGFloat(height))
            finalBounds = bounds

            let temporalRequests = offsets.map { offset in
                EffectPackageTemporalFrameRequest(
                    offset: offset,
                    compositionFrame: min(max(instance.frame + offset, 0), instance.compositionFrameCount - 1)
                )
            }
            let layerReferences = layerDeclarations.compactMap { declaration -> EffectPackageLayerReference? in
                guard let rawID = values[declaration.key]?.string, let id = UUID(uuidString: rawID) else { return nil }
                return .init(parameterKey: declaration.key, layerID: id, required: declaration.required)
            }
            let plan = EffectPackageRenderPlan(
                inputRegion: currentExtent,
                outputBounds: bounds,
                sourceExtent: baseExtent,
                temporalFrames: temporalRequests,
                layerReferences: layerReferences,
                cacheIdentity: "\(manifest.id):\(manifest.version):\(pass.id)"
            )
            let contextData = try FlowEffectExecutionContextV1.pack(
                plan,
                layerInputCount: layerIndices.values.max().map { $0 + 1 } ?? 0
            )
            guard let renderContext = makeBuffer(contextData, device: device) else {
                throw MetalExecutionError.commandExecutionFailed("Unable to allocate Flow ABI v1 render-context buffer.")
            }
            executionBuffers.append(renderContext)

            let pipeline = try cache.pipeline(
                library: instance.package.library!,
                functionName: pass.entryPoint,
                cacheKey: "\(manifest.id):\(manifest.version):\(instance.package.shaderSHA256 ?? ""):\(pass.id)"
            )
            var textures = sharedTextures
            textures[0] = currentTexture
            textures[1] = output
            var buffers: [Int: MTLBuffer] = [0: records, 1: paths, 2: renderContext]
            if let lutContextBuffer {
                buffers[FlowEffectLUTBinding.contextBufferIndex] = lutContextBuffer
            }
            try dispatcher.encode(
                pipeline: pipeline,
                threadCount: MTLSize(width: width, height: height, depth: 1),
                textures: textures,
                buffers: buffers,
                into: commandBuffer
            )
            currentTexture = output
            currentExtent = bounds
        }

        // Encoded compute passes execute in command-buffer order. Waiting once here
        // preserves dependencies while eliminating one CPU/GPU synchronization per pass.
        try await dispatcher.commitAndWaitAsync(commandBuffer)
        let outputImage = try bridge.makeImage(from: currentTexture, origin: finalBounds.origin)
        didComplete = true
        return requestedOutputBounds != nil ? outputImage.cropped(to: requestedBounds) : outputImage
    }

    private func resolvedValues(
        manifest: FlowEffectPackageManifest,
        overrides: [String: FlowEffectParameterValue]
    ) -> [String: FlowEffectParameterValue] {
        var result = overrides
        for definition in FlowEffectParameterPacker.flatten(manifest.parameters) where result[definition.key] == nil {
            if let value = definition.defaultValue { result[definition.key] = value }
        }
        return result
    }

    private func makeLUTContextBuffer(
        _ bindings: [FlowEffectLUTTextureBinding],
        device: MTLDevice
    ) -> MTLBuffer? {
        guard !bindings.isEmpty else { return nil }
        var data = Data()
        var count = UInt32(bindings.count)
        withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
        for _ in 0..<3 {
            var padding: UInt32 = 0
            withUnsafeBytes(of: &padding) { data.append(contentsOf: $0) }
        }
        for index in 0..<FlowEffectLUTBinding.maximumResources {
            var domainMin = SIMD4<Float>(repeating: 0)
            var domainMax = SIMD4<Float>(repeating: 1)
            if bindings.indices.contains(index) {
                let binding = bindings[index]
                domainMin = SIMD4<Float>(binding.domainMin.x, binding.domainMin.y, binding.domainMin.z, 0)
                domainMax = SIMD4<Float>(binding.domainMax.x, binding.domainMax.y, binding.domainMax.z, 0)
            }
            withUnsafeBytes(of: &domainMin) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &domainMax) { data.append(contentsOf: $0) }
        }
        return makeBuffer(data, device: device)
    }

    private func makeBuffer(_ data: Data, device: MTLDevice) -> MTLBuffer? {
        data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return nil }
            return device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
        }
    }
}

enum FlowEffectLookChainResolver {
    static func resolve(
        _ instance: FlowEffectInstance,
        availablePackages: [FlowCompiledEffectPackage]
    ) throws -> [FlowEffectInstance] {
        let manifest = instance.package.manifest
        guard manifest.packageKind == .look else { return [instance] }

        var packagesByID: [String: FlowCompiledEffectPackage] = [:]
        for package in availablePackages where package.manifest.packageKind == .effect {
            packagesByID[package.manifest.id] = package
        }

        var chain: [FlowEffectInstance] = []
        for tool in manifest.lookTools ?? [] where tool.enabled {
            guard let package = packagesByID[tool.packageID] else {
                throw EffectPackageError.packageUnavailable(tool.packageID)
            }
            chain.append(
                FlowEffectInstance(
                    package: package,
                    parameterOverrides: tool.parameters,
                    temporalFrames: instance.temporalFrames,
                    layerInputs: instance.layerInputs,
                    frame: instance.frame,
                    compositionFrameCount: instance.compositionFrameCount
                )
            )
        }
        return chain
    }
}


enum FlowEffectLegacyMigrator {
    static func compile(_ package: CompiledEffectPackage) throws -> FlowCompiledEffectPackage {
        guard package.manifest.shaderContractVersion == 2 else {
            throw EffectPackageError.unsupportedShaderContract(package.manifest.shaderContractVersion)
        }
        let sourceURL = package.packageURL.appendingPathComponent(package.manifest.shaderFile)
        var source = try String(contentsOf: sourceURL, encoding: .utf8)
        source = source
            .replacingOccurrences(of: package.manifest.entryPoint, with: "flow_main")
            .replacingOccurrences(of: "FlowEffectParameterBufferV2", with: "FlowEffectParameterBufferV1")
            .replacingOccurrences(of: "FlowEffectParameterRecordV2", with: "FlowEffectParameterRecordV1")
            .replacingOccurrences(of: "FlowEffectRenderContextV2", with: "FlowEffectRenderContextV1")
            .replacingOccurrences(of: "flow_main", with: "flow_main")
        guard let device = MTLCreateSystemDefaultDevice() else { throw EffectPackageError.missingMetalDevice }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: source, options: nil)
        } catch {
            throw EffectPackageError.compilationFailed("ABI v1 shader migration failed: \(error.localizedDescription)")
        }
        guard let kernel = library.makeFunction(name: "flow_main"), kernel.functionType == .kernel else {
            throw EffectPackageError.compilationFailed("Migrated package does not expose the Flow ABI v1 kernel.")
        }
        let manifest = try makeManifest(from: package.manifest)
        try manifest.validate()
        let digest = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        return FlowCompiledEffectPackage(
            manifest: manifest,
            packageURL: package.packageURL,
            library: library,
            functions: ["main": kernel],
            shaderSHA256: digest
        )
    }

    private static func makeManifest(from old: EffectPackageManifest) throws -> FlowEffectPackageManifest {
        let typed = old.typedParameters ?? old.parameters.map {
            EffectPackageTypedParameter(
                key: $0.key, title: $0.title, type: .float,
                defaultValue: .float($0.defaultValue), minimum: $0.minimum,
                maximum: $0.maximum, step: $0.step, unit: $0.unit,
                animatable: $0.animatable, interpolation: nil, group: nil, options: nil
            )
        }
        let definitions = try typed.compactMap { parameter -> FlowEffectParameterDefinition? in
            guard parameter.type != .group else { return nil }
            let kind = FlowEffectParameterKind(rawValue: parameter.type.rawValue)
            guard let kind else {
                throw EffectPackageError.invalidPackage("Legacy parameter \(parameter.key) has no Flow ABI v1 type.")
            }
            let value = parameter.defaultValue.flatMap { convert($0, to: kind) }
            if kind != .button && value == nil {
                throw EffectPackageError.invalidPackage("Legacy parameter \(parameter.key) has an unsupported default value.")
            }
            return FlowEffectParameterDefinition(
                key: parameter.key, title: parameter.title, type: kind,
                defaultValue: value, minimum: parameter.minimum, maximum: parameter.maximum,
                step: parameter.step, unit: parameter.unit, animatable: parameter.animatable,
                interpolation: parameter.interpolation,
                options: parameter.options,
                children: nil, collapsedByDefault: nil, enableToggle: nil,
                curveInterpolation: nil, lutFile: nil
            )
        }
        let render = old.rendering
        let offsets = render?.temporalFrameOffsets ?? []
        let maximumTemporalOffset = offsets.map { $0 == Int.min ? Int.max : abs($0) }.max() ?? 0
        let temporal = offsets.isEmpty ? nil : FlowEffectTemporalContract(
            maximumFrames: maximumTemporalOffset,
            frameOffsets: offsets
        )
        let id = old.id.replacingOccurrences(of: "com.flow.", with: "com.flow.")
        return FlowEffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            packageKind: .effect,
            id: id,
            name: old.name,
            category: old.category,
            version: old.version,
            description: old.description,
            shaderFile: "shader.metal",
            previewFile: old.previewFile,
            passes: [.init(id: "main", entryPoint: "flow_main", scale: 1)],
            temporal: temporal,
            parameters: definitions,
            lookTools: nil,
            inputPadding: render?.inputPadding ?? 0,
            outputExpansion: render?.outputExpansion ?? 0,
            requiresFullFrame: render?.requiresFullFrame ?? false,
            layerInputs: render?.layerInputs.map {
                FlowEffectLayerInput(key: $0.key, title: $0.title, required: $0.required)
            }
        )
    }

    static func convert(_ value: EffectParameterValue, to kind: FlowEffectParameterKind) -> FlowEffectParameterValue? {
        switch kind {
        case .float, .angle:
            guard let scalar = value.components?.first else { return nil }
            return kind == .float ? .float(scalar) : .angle(scalar)
        case .integer: return value.integer.map(FlowEffectParameterValue.integer)
        case .boolean: return value.boolean.map(FlowEffectParameterValue.boolean)
        case .color: return value.components.flatMap { $0.count == 4 ? .color($0[0], $0[1], $0[2], $0[3]) : nil }
        case .point: return value.components.flatMap { $0.count == 2 ? .point($0[0], $0[1]) : nil }
        case .point3D: return value.components.flatMap { $0.count == 3 ? .point3D($0[0], $0[1], $0[2]) : nil }
        case .enumeration: return value.string.map(FlowEffectParameterValue.enumeration)
        case .path: return value.points.map(FlowEffectParameterValue.path)
        case .layer: return .layer(value.string ?? "")
        case .gradientCurve: return value.points.map(FlowEffectParameterValue.gradientCurve)
        case .lut: return value.string.map(FlowEffectParameterValue.lut)
        case .qualifier: return value.components.map(FlowEffectParameterValue.qualifier)
        case .channelSelector: return value.string.map(FlowEffectParameterValue.channelSelector)
        case .group, .button: return nil
        }
    }
}

