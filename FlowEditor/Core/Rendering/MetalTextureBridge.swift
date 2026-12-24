import CoreGraphics
import CoreImage
import Foundation
import Metal

enum MetalTextureQuality {
    case preview
    case final

    var pixelFormat: MTLPixelFormat {
        switch self {
        case .preview: return .rgba16Float
        case .final: return .rgba16Float
        }
    }
}

enum MetalTextureBridgeError: LocalizedError {
    case metalUnavailable, invalidExtent, textureAllocationFailed, imageConversionFailed
    var errorDescription: String? {
        switch self {
        case .metalUnavailable: return "A Metal render context is required for package effects."
        case .invalidExtent: return "The source image has an invalid or unsupported extent."
        case .textureAllocationFailed: return "Unable to allocate the requested Metal texture format."
        case .imageConversionFailed: return "Unable to convert the Metal texture back to a Core Image frame."
        }
    }
}

final class MetalTextureBridge {
    static let pixelFormat: MTLPixelFormat = .rgba16Float

    func makeInputTexture(from image: CIImage, context: RenderContext) throws -> MTLTexture {
        try makeInputTexture(from: image, bounds: image.extent, context: context)
    }

    func makeInputTexture(from image: CIImage, bounds: CGRect, context: RenderContext) throws -> MTLTexture {
        guard context.backend != .cpu, context.metalDevice != nil,
              let imageContext = context.metalImageContext, let pool = context.texturePool,
              let colorSpace = CGColorSpace(name: CGColorSpace.linearSRGB) else {
            throw MetalTextureBridgeError.metalUnavailable
        }
        let extent = bounds.integral
        guard !extent.isNull, !extent.isInfinite,
              extent.minX.isFinite, extent.minY.isFinite,
              extent.width.isFinite, extent.height.isFinite,
              extent.width > 0, extent.height > 0,
              extent.width <= 16_384, extent.height <= 16_384,
              extent.width <= CGFloat(Int.max), extent.height <= CGFloat(Int.max) else {
            throw MetalTextureBridgeError.invalidExtent
        }
        let width = Int(extent.width)
        let height = Int(extent.height)
        guard let texture = pool.acquire(
            width: width,
            height: height,
            pixelFormat: context.texturePixelFormat,
            usage: [.shaderRead, .shaderWrite, .renderTarget],
            storageMode: .private
        ) else {
            throw MetalTextureBridgeError.textureAllocationFailed
        }

        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        let bounded = image.cropped(to: extent).composited(over: clear)
        let normalized = bounded.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let topLeft = normalized.transformed(by: Self.verticalFlip(height: CGFloat(height)))
        imageContext.render(
            topLeft,
            to: texture,
            commandBuffer: nil,
            bounds: CGRect(x: 0, y: 0, width: width, height: height),
            colorSpace: colorSpace
        )
        return texture
    }

    func makeImage(from texture: MTLTexture, origin: CGPoint = .zero) throws -> CIImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearSRGB),
              let image = CIImage(mtlTexture: texture, options: [.colorSpace: colorSpace]) else {
            throw MetalTextureBridgeError.imageConversionFailed
        }
        return image
            .transformed(by: Self.verticalFlip(height: CGFloat(texture.height)))
            .cropped(to: CGRect(x: 0, y: 0, width: texture.width, height: texture.height))
            .transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
    }

    static func verticalFlip(height: CGFloat) -> CGAffineTransform {
        CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
    }
}

struct PackageEffectNode {
    let package: CompiledEffectPackage
    let parameterOverrides: [String: Double]
    let typedParameterOverrides: [String: EffectParameterValue]
    let renderPlan: EffectPackageRenderPlan?
    let resolvedInputs: EffectPackageResolvedInputs?
    let requestedOutputBounds: CGRect?
    let frame: Int
    let compositionFrameCount: Int

    init(
        package: CompiledEffectPackage,
        parameterOverrides: [String: Double] = [:],
        typedParameterOverrides: [String: EffectParameterValue] = [:],
        renderPlan: EffectPackageRenderPlan? = nil,
        resolvedInputs: EffectPackageResolvedInputs? = nil,
        requestedOutputBounds: CGRect? = nil,
        frame: Int = 0,
        compositionFrameCount: Int = 1
    ) {
        self.package = package
        self.parameterOverrides = parameterOverrides
        self.typedParameterOverrides = typedParameterOverrides
        self.renderPlan = renderPlan
        self.resolvedInputs = resolvedInputs
        self.requestedOutputBounds = requestedOutputBounds
        self.frame = max(frame, 0)
        self.compositionFrameCount = max(compositionFrameCount, 1)
    }
}

final class MetalPackageEffectExecutor {
    private let bridge = MetalTextureBridge()

    func apply(
        _ image: CIImage,
        package: CompiledEffectPackage,
        parameterOverrides: [String: Double],
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CIImage {
        try apply(
            image,
            packages: [PackageEffectNode(package: package, parameterOverrides: parameterOverrides)],
            context: context,
            requestedOutputBounds: requestedOutputBounds
        )
    }

    func apply(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CIImage {
        guard !packages.isEmpty else { return image }
        let requestsPartialRegion = requestedOutputBounds.map { $0.integral != image.extent.integral } ?? false
        if requestsPartialRegion {
            let regionCompatible = packages.filter { $0.package.usesExtendedRenderContext }
            let skippedCount = packages.count - regionCompatible.count
            if skippedCount > 0 {
                NSLog("Flow skipped %d legacy effect(s) that do not declare region-based rendering.", skippedCount)
            }
            guard !regionCompatible.isEmpty else { return image }
            return try applySequential(
                image,
                packages: regionCompatible,
                context: context,
                requestedOutputBounds: requestedOutputBounds
            )
        }
        if packages.contains(where: { $0.package.usesExtendedRenderContext }) {
            return try applySequential(image, packages: packages, context: context, requestedOutputBounds: requestedOutputBounds)
        }
        do {
            return try applyLegacy(image, packages: packages, context: context)
        } catch {
            NSLog("Flow effect batch failed; retrying effects independently: %@", error.localizedDescription)
            return try applyLegacyIndividually(image, packages: packages, context: context)
        }
    }

    func applyAsync(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) async throws -> CIImage {
        guard !packages.isEmpty else { return image }
        let requestsPartialRegion = requestedOutputBounds.map { $0.integral != image.extent.integral } ?? false
        if requestsPartialRegion {
            let regionCompatible = packages.filter { $0.package.usesExtendedRenderContext }
            let skippedCount = packages.count - regionCompatible.count
            if skippedCount > 0 {
                NSLog("Flow skipped %d legacy effect(s) that do not declare region-based rendering.", skippedCount)
            }
            guard !regionCompatible.isEmpty else { return image }
            return try await applySequentialAsync(
                image,
                packages: regionCompatible,
                context: context,
                requestedOutputBounds: requestedOutputBounds
            )
        }
        if packages.contains(where: { $0.package.usesExtendedRenderContext }) {
            return try await applySequentialAsync(image, packages: packages, context: context, requestedOutputBounds: requestedOutputBounds)
        }
        do {
            return try await applyLegacyAsync(image, packages: packages, context: context)
        } catch {
            NSLog("Flow async effect batch failed; retrying effects independently: %@", error.localizedDescription)
            return try await applyLegacyIndividuallyAsync(image, packages: packages, context: context)
        }
    }

    private func applyLegacyIndividually(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext
    ) throws -> CIImage {
        var output = image
        for effect in packages {
            do {
                output = try applyLegacy(output, packages: [effect], context: context)
            } catch {
                NSLog("Flow skipped effect %@ after render failure: %@", effect.package.manifest.name, error.localizedDescription)
            }
        }
        return output
    }

    private func applyLegacyIndividuallyAsync(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext
    ) async throws -> CIImage {
        var output = image
        for effect in packages {
            do {
                output = try await applyLegacyAsync(output, packages: [effect], context: context)
            } catch {
                NSLog("Flow skipped effect %@ after async render failure: %@", effect.package.manifest.name, error.localizedDescription)
            }
        }
        return output
    }

    private func applySequential(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) throws -> CIImage {
        guard let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }
        var currentImage = image
        var retainedOutput: MTLTexture?
        for effect in packages {
            do {
                if effect.package.usesExtendedRenderContext {
                    let result = try renderExtended(
                        currentImage,
                        effect: effect,
                        context: context,
                        requestedOutputBounds: requestedOutputBounds
                    )
                    let previous = retainedOutput
                    currentImage = result.image
                    if let previous { pool.recycle(previous) }
                    retainedOutput = result.texture
                } else {
                    let next = try applyLegacy(currentImage, packages: [effect], context: context)
                    let previous = retainedOutput
                    currentImage = next
                    if let previous { pool.recycle(previous) }
                    retainedOutput = nil
                }
            } catch {
                NSLog("Flow skipped effect %@ after render failure: %@", effect.package.manifest.name, error.localizedDescription)
            }
        }
        return currentImage
    }

    private func applySequentialAsync(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) async throws -> CIImage {
        guard let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }
        var currentImage = image
        var retainedOutput: MTLTexture?
        for effect in packages {
            do {
                if effect.package.usesExtendedRenderContext {
                    let result = try await renderExtendedAsync(
                        currentImage,
                        effect: effect,
                        context: context,
                        requestedOutputBounds: requestedOutputBounds
                    )
                    let previous = retainedOutput
                    currentImage = result.image
                    if let previous { pool.recycle(previous) }
                    retainedOutput = result.texture
                } else {
                    let next = try await applyLegacyAsync(currentImage, packages: [effect], context: context)
                    let previous = retainedOutput
                    currentImage = next
                    if let previous { pool.recycle(previous) }
                    retainedOutput = nil
                }
            } catch {
                NSLog("Flow skipped effect %@ after async render failure: %@", effect.package.manifest.name, error.localizedDescription)
            }
        }
        return currentImage
    }

    private func applyLegacy(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext
    ) throws -> CIImage {
        guard context.backend != .cpu, let device = context.metalDevice,
              let pipelineCache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }

        let inputExtent = image.extent.integral
        let input = try bridge.makeInputTexture(from: image, bounds: inputExtent, context: context)
        var outputTextures: [MTLTexture] = []
        var retainedOutput: MTLTexture?
        var parameterBuffers: [MTLBuffer] = []
        defer {
            if input !== retainedOutput { pool.recycle(input) }
            for texture in outputTextures where texture !== retainedOutput { pool.recycle(texture) }
        }

        let commandBuffer = try dispatcher.makeCommandBuffer()
        var current = input
        for effect in packages {
            let buffers: [Int: MTLBuffer]
            if effect.package.manifest.shaderContractVersion == 2 {
                let typed = resolvedTypedValues(for: effect)
                let payload = try EffectShaderABIV2.pack(
                    definitions: effect.package.manifest.typedParameters ?? [],
                    overrides: typed
                )
                guard let records = makeBuffer(payload.records, device: device) else {
                    throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 parameter records.")
                }
                let paths = makeBuffer(payload.pathPoints, device: device)
                guard let paths else { throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 path buffer.") }
                buffers = [0: records, 1: paths]
                parameterBuffers.append(records)
                parameterBuffers.append(paths)
            } else {
                let values = try EffectShaderABI.packedParameters(for: effect.package.manifest, overrides: effect.parameterOverrides)
                guard let buffer = makeBuffer(values, device: device) else {
                    throw MetalExecutionError.commandExecutionFailed("Unable to allocate the effect parameter buffer.")
                }
                buffers = [0: buffer]
                parameterBuffers.append(buffer)
            }

            let pipeline = try makePipeline(for: effect.package, cache: pipelineCache)
            guard let output = pool.acquire(
                width: input.width,
                height: input.height,
                pixelFormat: context.texturePixelFormat,
                usage: [.shaderRead, .shaderWrite],
                storageMode: .private
            ) else { throw MetalTextureBridgeError.textureAllocationFailed }
            outputTextures.append(output)
            try dispatcher.encode(
                pipeline: pipeline,
                threadCount: MTLSize(width: output.width, height: output.height, depth: 1),
                textures: [0: current, 1: output],
                buffers: buffers,
                into: commandBuffer
            )
            current = output
        }

        commandBuffer.commit()
        try dispatcher.waitForCompletion(commandBuffer)
        let outputImage = try bridge.makeImage(from: current, origin: inputExtent.origin)
        retainedOutput = current
        return outputImage
    }

    private func applyLegacyAsync(
        _ image: CIImage,
        packages: [PackageEffectNode],
        context: RenderContext
    ) async throws -> CIImage {
        guard context.backend != .cpu, let device = context.metalDevice,
              let pipelineCache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }

        let inputExtent = image.extent.integral
        let input = try bridge.makeInputTexture(from: image, bounds: inputExtent, context: context)
        var outputTextures: [MTLTexture] = []
        var retainedOutput: MTLTexture?
        var parameterBuffers: [MTLBuffer] = []
        defer {
            if input !== retainedOutput { pool.recycle(input) }
            for texture in outputTextures where texture !== retainedOutput { pool.recycle(texture) }
        }

        let commandBuffer = try dispatcher.makeCommandBuffer()
        var current = input
        for effect in packages {
            let buffers: [Int: MTLBuffer]
            if effect.package.manifest.shaderContractVersion == 2 {
                let typed = resolvedTypedValues(for: effect)
                let payload = try EffectShaderABIV2.pack(
                    definitions: effect.package.manifest.typedParameters ?? [],
                    overrides: typed
                )
                guard let records = makeBuffer(payload.records, device: device) else {
                    throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 parameter records.")
                }
                let paths = makeBuffer(payload.pathPoints, device: device)
                guard let paths else { throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 path buffer.") }
                buffers = [0: records, 1: paths]
                parameterBuffers.append(records)
                parameterBuffers.append(paths)
            } else {
                let values = try EffectShaderABI.packedParameters(for: effect.package.manifest, overrides: effect.parameterOverrides)
                guard let buffer = makeBuffer(values, device: device) else {
                    throw MetalExecutionError.commandExecutionFailed("Unable to allocate the effect parameter buffer.")
                }
                buffers = [0: buffer]
                parameterBuffers.append(buffer)
            }

            let pipeline = try makePipeline(for: effect.package, cache: pipelineCache)
            guard let output = pool.acquire(
                width: input.width,
                height: input.height,
                pixelFormat: context.texturePixelFormat,
                usage: [.shaderRead, .shaderWrite],
                storageMode: .private
            ) else { throw MetalTextureBridgeError.textureAllocationFailed }
            outputTextures.append(output)
            try dispatcher.encode(
                pipeline: pipeline,
                threadCount: MTLSize(width: output.width, height: output.height, depth: 1),
                textures: [0: current, 1: output],
                buffers: buffers,
                into: commandBuffer
            )
            current = output
        }

        try await dispatcher.commitAndWaitAsync(commandBuffer)
        let outputImage = try bridge.makeImage(from: current, origin: inputExtent.origin)
        retainedOutput = current
        return outputImage
    }

    private func renderExtended(
        _ image: CIImage,
        effect: PackageEffectNode,
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) throws -> (image: CIImage, texture: MTLTexture) {
        guard context.backend != .cpu, let device = context.metalDevice,
              let pipelineCache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }

        let typed = resolvedTypedValues(for: effect)
        let plan = try renderPlan(for: effect, image: image, requestedOutputBounds: requestedOutputBounds, typedValues: typed)
        let resolved = effect.resolvedInputs ?? EffectPackageResolvedInputs(temporalFrames: [:], layerInputs: [:])
        try plan.validateResolvedInputs(temporalFrames: resolved.temporalFrames, layerInputs: resolved.layerInputs)

        let layerDeclarations = effect.package.manifest.rendering?.layerInputs ?? []
        var layerIndices: [String: Int] = [:]
        for (index, declaration) in layerDeclarations.enumerated() where resolved.layerInputs[declaration.key] != nil {
            layerIndices[declaration.key] = index
        }
        let payload = try EffectShaderABIV2.pack(
            definitions: effect.package.manifest.typedParameters ?? [],
            overrides: typed,
            layerInputIndices: layerIndices
        )
        let contextData = try EffectPackageExecutionContextV2.pack(
            plan,
            layerInputCount: layerIndices.values.max().map { $0 + 1 } ?? 0
        )

        let input = try bridge.makeInputTexture(from: image, bounds: plan.inputRegion, context: context)
        var auxiliary: [MTLTexture] = []
        var outputTexture: MTLTexture?
        var keepOutput = false
        defer {
            pool.recycle(input)
            for texture in auxiliary { pool.recycle(texture) }
            if !keepOutput, let outputTexture { pool.recycle(outputTexture) }
        }

        var textures: [Int: MTLTexture] = [0: input]
        for declaration in layerDeclarations {
            guard let index = layerDeclarations.firstIndex(where: { $0.key == declaration.key }),
                  let layerImage = resolved.layerInputs[declaration.key] else { continue }
            let texture = try bridge.makeInputTexture(from: layerImage, bounds: plan.inputRegion, context: context)
            auxiliary.append(texture)
            textures[2 + index] = texture
        }
        let temporalOffsets = (effect.package.manifest.rendering?.temporalFrameOffsets ?? []).sorted()
        for (index, offset) in temporalOffsets.enumerated() {
            guard let temporalImage = resolved.temporalFrames[offset] else {
                throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: offset)
            }
            let texture = try bridge.makeInputTexture(from: temporalImage, bounds: plan.inputRegion, context: context)
            auxiliary.append(texture)
            textures[10 + index] = texture
        }

        let outputBounds = plan.outputBounds.integral
        guard outputBounds.width.isFinite, outputBounds.height.isFinite,
              outputBounds.width > 0, outputBounds.height > 0,
              outputBounds.width <= 16_384, outputBounds.height <= 16_384 else {
            throw MetalTextureBridgeError.invalidExtent
        }
        let outputWidth = Int(outputBounds.width)
        let outputHeight = Int(outputBounds.height)
        guard outputWidth > 0, outputHeight > 0,
              let output = pool.acquire(
                width: outputWidth,
                height: outputHeight,
                pixelFormat: context.texturePixelFormat,
                usage: [.shaderRead, .shaderWrite],
                storageMode: .private
              ) else { throw MetalTextureBridgeError.textureAllocationFailed }
        outputTexture = output
        textures[1] = output

        guard let records = makeBuffer(payload.records, device: device),
              let paths = makeBuffer(payload.pathPoints, device: device),
              let renderContext = makeBuffer(contextData, device: device) else {
            throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 execution buffers.")
        }
        let buffers: [Int: MTLBuffer] = [0: records, 1: paths, 2: renderContext]
        let pipeline = try makePipeline(for: effect.package, cache: pipelineCache)
        let commandBuffer = try dispatcher.makeCommandBuffer()
        try dispatcher.encode(
            pipeline: pipeline,
            threadCount: MTLSize(width: outputWidth, height: outputHeight, depth: 1),
            textures: textures,
            buffers: buffers,
            into: commandBuffer
        )
        commandBuffer.commit()
        try dispatcher.waitForCompletion(commandBuffer)
        let outputImage = try bridge.makeImage(from: output, origin: plan.outputBounds.origin)
        keepOutput = true
        return (outputImage, output)
    }

    private func renderExtendedAsync(
        _ image: CIImage,
        effect: PackageEffectNode,
        context: RenderContext,
        requestedOutputBounds: CGRect?
    ) async throws -> (image: CIImage, texture: MTLTexture) {
        guard context.backend != .cpu, let device = context.metalDevice,
              let pipelineCache = context.pipelineCache, let dispatcher = context.computeDispatcher,
              let pool = context.texturePool else { throw MetalExecutionError.deviceUnavailable }

        let typed = resolvedTypedValues(for: effect)
        let plan = try renderPlan(for: effect, image: image, requestedOutputBounds: requestedOutputBounds, typedValues: typed)
        let resolved = effect.resolvedInputs ?? EffectPackageResolvedInputs(temporalFrames: [:], layerInputs: [:])
        try plan.validateResolvedInputs(temporalFrames: resolved.temporalFrames, layerInputs: resolved.layerInputs)

        let layerDeclarations = effect.package.manifest.rendering?.layerInputs ?? []
        var layerIndices: [String: Int] = [:]
        for (index, declaration) in layerDeclarations.enumerated() where resolved.layerInputs[declaration.key] != nil {
            layerIndices[declaration.key] = index
        }
        let payload = try EffectShaderABIV2.pack(
            definitions: effect.package.manifest.typedParameters ?? [],
            overrides: typed,
            layerInputIndices: layerIndices
        )
        let contextData = try EffectPackageExecutionContextV2.pack(
            plan,
            layerInputCount: layerIndices.values.max().map { $0 + 1 } ?? 0
        )

        let input = try bridge.makeInputTexture(from: image, bounds: plan.inputRegion, context: context)
        var auxiliary: [MTLTexture] = []
        var outputTexture: MTLTexture?
        var keepOutput = false
        defer {
            pool.recycle(input)
            for texture in auxiliary { pool.recycle(texture) }
            if !keepOutput, let outputTexture { pool.recycle(outputTexture) }
        }

        var textures: [Int: MTLTexture] = [0: input]
        for (index, declaration) in layerDeclarations.enumerated() {
            guard let layerImage = resolved.layerInputs[declaration.key] else { continue }
            let texture = try bridge.makeInputTexture(from: layerImage, bounds: plan.inputRegion, context: context)
            auxiliary.append(texture)
            textures[2 + index] = texture
        }
        let temporalOffsets = (effect.package.manifest.rendering?.temporalFrameOffsets ?? []).sorted()
        for (index, offset) in temporalOffsets.enumerated() {
            guard let temporalImage = resolved.temporalFrames[offset] else {
                throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: offset)
            }
            let texture = try bridge.makeInputTexture(from: temporalImage, bounds: plan.inputRegion, context: context)
            auxiliary.append(texture)
            textures[10 + index] = texture
        }

        let outputBounds = plan.outputBounds.integral
        guard outputBounds.width.isFinite, outputBounds.height.isFinite,
              outputBounds.width > 0, outputBounds.height > 0,
              outputBounds.width <= 16_384, outputBounds.height <= 16_384 else {
            throw MetalTextureBridgeError.invalidExtent
        }
        let outputWidth = Int(outputBounds.width)
        let outputHeight = Int(outputBounds.height)
        guard outputWidth > 0, outputHeight > 0,
              let output = pool.acquire(
                width: outputWidth,
                height: outputHeight,
                pixelFormat: context.texturePixelFormat,
                usage: [.shaderRead, .shaderWrite],
                storageMode: .private
              ) else { throw MetalTextureBridgeError.textureAllocationFailed }
        outputTexture = output
        textures[1] = output

        guard let records = makeBuffer(payload.records, device: device),
              let paths = makeBuffer(payload.pathPoints, device: device),
              let renderContext = makeBuffer(contextData, device: device) else {
            throw MetalExecutionError.commandExecutionFailed("Unable to allocate ABI v2 execution buffers.")
        }
        let buffers: [Int: MTLBuffer] = [0: records, 1: paths, 2: renderContext]
        let pipeline = try makePipeline(for: effect.package, cache: pipelineCache)
        let commandBuffer = try dispatcher.makeCommandBuffer()
        try dispatcher.encode(
            pipeline: pipeline,
            threadCount: MTLSize(width: outputWidth, height: outputHeight, depth: 1),
            textures: textures,
            buffers: buffers,
            into: commandBuffer
        )
        try await dispatcher.commitAndWaitAsync(commandBuffer)
        let outputImage = try bridge.makeImage(from: output, origin: plan.outputBounds.origin)
        keepOutput = true
        return (outputImage, output)
    }

    private func renderPlan(
        for effect: PackageEffectNode,
        image: CIImage,
        requestedOutputBounds: CGRect?,
        typedValues: [String: EffectParameterValue]
    ) throws -> EffectPackageRenderPlan {
        if let plan = effect.renderPlan { return plan }
        return try EffectPackageRenderPlanner.makePlan(
            package: effect.package,
            inputExtent: image.extent,
            requestedOutputBounds: effect.requestedOutputBounds ?? requestedOutputBounds ?? image.extent,
            frame: effect.frame,
            compositionFrameCount: effect.compositionFrameCount,
            typedValues: typedValues
        )
    }

    private func resolvedTypedValues(for effect: PackageEffectNode) -> [String: EffectParameterValue] {
        var typed = effect.typedParameterOverrides
        for definition in effect.package.manifest.typedParameters ?? [] where typed[definition.key] == nil {
            guard let legacy = effect.parameterOverrides[definition.key] else { continue }
            if definition.type == .float { typed[definition.key] = .float(legacy) }
            else if definition.type == .angle { typed[definition.key] = .angle(legacy) }
            else if definition.type == .integer { typed[definition.key] = .integer(Int(legacy.rounded())) }
        }
        return typed
    }

    private func makePipeline(
        for package: CompiledEffectPackage,
        cache: MetalPipelineCache
    ) throws -> MTLComputePipelineState {
        let key = "\(package.manifest.id):\(package.manifest.version):\(package.shaderDigest)"
        return try cache.pipeline(
            library: package.library,
            functionName: package.manifest.entryPoint,
            cacheKey: key
        )
    }

    private func makeBuffer(_ data: Data, device: MTLDevice) -> MTLBuffer? {
        data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return nil }
            return device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
        }
    }

    private func makeBuffer<T>(_ values: [T], device: MTLDevice) -> MTLBuffer? {
        values.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return nil }
            return device.makeBuffer(bytes: base, length: bytes.count, options: .storageModeShared)
        }
    }
}
