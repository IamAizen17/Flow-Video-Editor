import CoreGraphics
import CoreImage
import Foundation

enum EffectPackageRenderPlanningError: LocalizedError, Equatable {
    case invalidExtent
    case invalidFrame
    case missingTemporalFrame(offset: Int)
    case missingLayerReference(key: String)
    case invalidLayerReference(key: String)
    case undeclaredLayerReference(key: String)
    case missingLayerDependency(UUID)
    case cyclicLayerDependency(UUID)

    var errorDescription: String? {
        switch self {
        case .invalidExtent: return "The effect render request contains invalid or empty bounds."
        case .invalidFrame: return "The effect render request has an invalid composition frame range."
        case .missingTemporalFrame(let offset): return "The host did not provide the required temporal frame at offset \(offset)."
        case .missingLayerReference(let key): return "The required layer reference for parameter \(key) is empty."
        case .invalidLayerReference(let key): return "The layer reference for parameter \(key) is not a valid layer identifier."
        case .undeclaredLayerReference(let key): return "Layer parameter \(key) has no matching render-contract input declaration."
        case .missingLayerDependency(let id): return "The referenced layer does not exist: \(id.uuidString)."
        case .cyclicLayerDependency(let id): return "The effect layer dependency graph contains a cycle at \(id.uuidString)."
        }
    }
}

struct EffectPackageTemporalFrameRequest: Hashable {
    let offset: Int
    let compositionFrame: Int
}

struct EffectPackageLayerReference: Hashable {
    let parameterKey: String
    let layerID: UUID
    let required: Bool
}

struct EffectPackageRenderPlan {
    let inputRegion: CGRect
    let outputBounds: CGRect
    let sourceExtent: CGRect
    let temporalFrames: [EffectPackageTemporalFrameRequest]
    let layerReferences: [EffectPackageLayerReference]
    let cacheIdentity: String

    func validateResolvedInputs(
        temporalFrames resolvedTemporalFrames: [Int: CIImage],
        layerInputs resolvedLayerInputs: [String: CIImage]
    ) throws {
        for request in temporalFrames where resolvedTemporalFrames[request.offset] == nil {
            throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: request.offset)
        }
        for reference in layerReferences where resolvedLayerInputs[reference.parameterKey] == nil {
            throw EffectPackageRenderPlanningError.missingLayerReference(key: reference.parameterKey)
        }
    }
}

enum EffectPackageRenderPlanner {
    static func makePlan(
        package: CompiledEffectPackage,
        inputExtent: CGRect,
        requestedOutputBounds: CGRect,
        frame: Int,
        compositionFrameCount: Int,
        typedValues: [String: EffectParameterValue]
    ) throws -> EffectPackageRenderPlan {
        try makePlan(
            manifest: package.manifest,
            shaderDigest: package.shaderDigest,
            inputExtent: inputExtent,
            requestedOutputBounds: requestedOutputBounds,
            frame: frame,
            compositionFrameCount: compositionFrameCount,
            typedValues: typedValues
        )
    }

    static func makePlan(
        manifest: EffectPackageManifest,
        shaderDigest: String,
        inputExtent: CGRect,
        requestedOutputBounds: CGRect,
        frame: Int,
        compositionFrameCount: Int,
        typedValues: [String: EffectParameterValue]
    ) throws -> EffectPackageRenderPlan {
        guard isFiniteNonEmpty(inputExtent), isFiniteNonEmpty(requestedOutputBounds) else {
            throw EffectPackageRenderPlanningError.invalidExtent
        }
        guard compositionFrameCount > 0, frame >= 0, frame < compositionFrameCount else {
            throw EffectPackageRenderPlanningError.invalidFrame
        }

        let contract = manifest.rendering ?? EffectPackageRenderContract()
        let expansion = CGFloat(contract.outputExpansion)
        let padding = CGFloat(contract.inputPadding)
        let outputBounds = requestedOutputBounds.integral.insetBy(dx: -expansion, dy: -expansion)
        let requiredInput = outputBounds.insetBy(dx: -padding, dy: -padding).integral
        let inputRegion = contract.requiresFullFrame == true
            ? inputExtent.integral
            : requiredInput.intersection(inputExtent.integral)
        guard isFiniteNonEmpty(outputBounds), isFiniteNonEmpty(inputRegion) else {
            throw EffectPackageRenderPlanningError.invalidExtent
        }

        let temporalFrames = contract.temporalFrameOffsets.sorted().map { offset -> EffectPackageTemporalFrameRequest in
            let (unboundedFrame, overflow) = frame.addingReportingOverflow(offset)
            let resolvedFrame = overflow
                ? (offset < 0 ? 0 : compositionFrameCount - 1)
                : min(max(unboundedFrame, 0), compositionFrameCount - 1)
            return EffectPackageTemporalFrameRequest(offset: offset, compositionFrame: resolvedFrame)
        }

        let typedDefinitions = manifest.typedParameters ?? []
        let layerDefinitions = Dictionary(uniqueKeysWithValues: typedDefinitions.filter { $0.type == .layer }.map { ($0.key, $0) })
        let declaredInputs = Dictionary(uniqueKeysWithValues: contract.layerInputs.map { ($0.key, $0) })
        for key in layerDefinitions.keys where declaredInputs[key] == nil {
            throw EffectPackageRenderPlanningError.undeclaredLayerReference(key: key)
        }
        for key in declaredInputs.keys where layerDefinitions[key] == nil {
            throw EffectPackageRenderPlanningError.undeclaredLayerReference(key: key)
        }

        var layerReferences: [EffectPackageLayerReference] = []
        for input in contract.layerInputs.sorted(by: { $0.key < $1.key }) {
            let value = typedValues[input.key] ?? layerDefinitions[input.key]?.defaultValue
            guard let value, value.validated(for: .layer) else {
                if input.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: input.key)
                }
                continue
            }
            guard let rawID = value.string, !rawID.isEmpty else {
                if input.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: input.key)
                }
                continue
            }
            guard let layerID = UUID(uuidString: rawID) else {
                throw EffectPackageRenderPlanningError.invalidLayerReference(key: input.key)
            }
            layerReferences.append(EffectPackageLayerReference(
                parameterKey: input.key,
                layerID: layerID,
                required: input.required
            ))
        }

        let identityPayload = [
            manifest.id,
            manifest.version,
            shaderDigest,
            rectIdentity(inputExtent.integral),
            rectIdentity(inputRegion),
            rectIdentity(outputBounds),
            String(frame),
            temporalFrames.map { "\($0.offset):\($0.compositionFrame)" }.joined(separator: ","),
            layerReferences.map { "\($0.parameterKey):\($0.layerID.uuidString)" }.joined(separator: ",")
        ].joined(separator: "|")
        return EffectPackageRenderPlan(
            inputRegion: inputRegion,
            outputBounds: outputBounds,
            sourceExtent: inputExtent.integral,
            temporalFrames: temporalFrames,
            layerReferences: layerReferences,
            cacheIdentity: stableDigest(identityPayload)
        )
    }

    private static func isFiniteNonEmpty(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite &&
        rect.origin.x.isFinite && rect.origin.y.isFinite &&
        rect.width.isFinite && rect.height.isFinite &&
        rect.width > 0 && rect.height > 0
    }

    private static func rectIdentity(_ rect: CGRect) -> String {
        [rect.origin.x, rect.origin.y, rect.width, rect.height]
            .map { String(format: "%.3f", Double($0)) }
            .joined(separator: ",")
    }

    private static func stableDigest(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }
}

enum FlowEffectRenderPlanner {
    static func makePlan(
        package: FlowCompiledEffectPackage,
        inputExtent: CGRect,
        requestedOutputBounds: CGRect,
        frame: Int,
        compositionFrameCount: Int,
        typedValues: [String: FlowEffectParameterValue]
    ) throws -> EffectPackageRenderPlan {
        let manifest = package.manifest
        guard isFiniteNonEmpty(inputExtent), isFiniteNonEmpty(requestedOutputBounds) else {
            throw EffectPackageRenderPlanningError.invalidExtent
        }
        guard compositionFrameCount > 0, frame >= 0, frame < compositionFrameCount else {
            throw EffectPackageRenderPlanningError.invalidFrame
        }

        let outputBounds = requestedOutputBounds.integral.insetBy(
            dx: -CGFloat(manifest.outputExpansion ?? 0),
            dy: -CGFloat(manifest.outputExpansion ?? 0)
        )
        let requiredInput = outputBounds.insetBy(
            dx: -CGFloat(manifest.inputPadding ?? 0),
            dy: -CGFloat(manifest.inputPadding ?? 0)
        ).integral
        let inputRegion = manifest.requiresFullFrame == true
            ? inputExtent.integral
            : requiredInput.intersection(inputExtent.integral)
        guard isFiniteNonEmpty(outputBounds), isFiniteNonEmpty(inputRegion) else {
            throw EffectPackageRenderPlanningError.invalidExtent
        }

        let temporalFrames = (manifest.temporal?.frameOffsets ?? []).sorted().map { offset -> EffectPackageTemporalFrameRequest in
            let (unboundedFrame, overflow) = frame.addingReportingOverflow(offset)
            let resolvedFrame = overflow
                ? (offset < 0 ? 0 : compositionFrameCount - 1)
                : min(max(unboundedFrame, 0), compositionFrameCount - 1)
            return EffectPackageTemporalFrameRequest(offset: offset, compositionFrame: resolvedFrame)
        }

        let definitions = FlowEffectParameterPacker.flatten(manifest.parameters)
        let layerDefinitions = Dictionary(uniqueKeysWithValues: definitions.filter { $0.type == .layer }.map { ($0.key, $0) })
        let declaredInputs = Dictionary(uniqueKeysWithValues: (manifest.layerInputs ?? []).map { ($0.key, $0) })
        guard Set(layerDefinitions.keys) == Set(declaredInputs.keys) else {
            throw EffectPackageRenderPlanningError.undeclaredLayerReference(
                key: Set(layerDefinitions.keys).symmetricDifference(Set(declaredInputs.keys)).sorted().first ?? "unknown"
            )
        }

        var layerReferences: [EffectPackageLayerReference] = []
        for input in (manifest.layerInputs ?? []).sorted(by: { $0.key < $1.key }) {
            let value = typedValues[input.key] ?? layerDefinitions[input.key]?.defaultValue
            guard let value, value.validated(for: .layer) else {
                if input.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: input.key)
                }
                continue
            }
            guard let rawID = value.string, !rawID.isEmpty else {
                if input.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: input.key)
                }
                continue
            }
            guard let layerID = UUID(uuidString: rawID) else {
                throw EffectPackageRenderPlanningError.invalidLayerReference(key: input.key)
            }
            layerReferences.append(.init(parameterKey: input.key, layerID: layerID, required: input.required))
        }

        let identity = [
            manifest.id,
            manifest.version,
            package.shaderSHA256 ?? "",
            rectIdentity(inputExtent.integral),
            rectIdentity(inputRegion),
            rectIdentity(outputBounds),
            String(frame),
            temporalFrames.map { "\($0.offset):\($0.compositionFrame)" }.joined(separator: ","),
            layerReferences.map { "\($0.parameterKey):\($0.layerID.uuidString)" }.joined(separator: ",")
        ].joined(separator: "|")
        return EffectPackageRenderPlan(
            inputRegion: inputRegion,
            outputBounds: outputBounds,
            sourceExtent: inputExtent.integral,
            temporalFrames: temporalFrames,
            layerReferences: layerReferences,
            cacheIdentity: stableDigest(identity)
        )
    }

    private static func isFiniteNonEmpty(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite &&
        rect.origin.x.isFinite && rect.origin.y.isFinite &&
        rect.width.isFinite && rect.height.isFinite &&
        rect.width > 0 && rect.height > 0
    }

    private static func rectIdentity(_ rect: CGRect) -> String {
        [rect.origin.x, rect.origin.y, rect.width, rect.height]
            .map { String(format: "%.3f", Double($0)) }
            .joined(separator: ",")
    }

    private static func stableDigest(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }
}

enum EffectPackageLayerDependencyGraph {
    static func renderOrder(
        layerIDs: Set<UUID>,
        dependencies: [UUID: Set<UUID>]
    ) throws -> [UUID] {
        var marks: [UUID: UInt8] = [:]
        var result: [UUID] = []

        func visit(_ layerID: UUID) throws {
            if marks[layerID] == 2 { return }
            if marks[layerID] == 1 {
                throw EffectPackageRenderPlanningError.cyclicLayerDependency(layerID)
            }
            guard layerIDs.contains(layerID) else {
                throw EffectPackageRenderPlanningError.missingLayerDependency(layerID)
            }
            marks[layerID] = 1
            for dependency in (dependencies[layerID] ?? []).sorted(by: { $0.uuidString < $1.uuidString }) {
                guard layerIDs.contains(dependency) else {
                    throw EffectPackageRenderPlanningError.missingLayerDependency(dependency)
                }
                try visit(dependency)
            }
            marks[layerID] = 2
            result.append(layerID)
        }

        for layerID in layerIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            try visit(layerID)
        }
        return result
    }
}

struct EffectPackageTemporalFrameCacheKey: Hashable {
    let projectID: UUID
    let compositionID: UUID
    let compositionRevision: Int
    let layerID: UUID
    let frame: Int
    let width: Int
    let height: Int
    let renderIdentity: String

    var cacheKey: String {
        [
            projectID.uuidString, compositionID.uuidString, String(compositionRevision),
            layerID.uuidString, String(frame), String(width), String(height), renderIdentity
        ].joined(separator: ":")
    }
}

final class EffectPackageTemporalFrameCache {
    private let images = NSCache<NSString, CIImage>()

    init(countLimit: Int = 64, costLimit: Int = 96 * 1_024 * 1_024) {
        images.countLimit = max(countLimit, 1)
        images.totalCostLimit = max(costLimit, 1)
    }

    func image(for key: EffectPackageTemporalFrameCacheKey) -> CIImage? {
        images.object(forKey: key.cacheKey as NSString)
    }

    func insert(_ image: CIImage, for key: EffectPackageTemporalFrameCacheKey) {
        let width = max(Int(image.extent.integral.width), 1)
        let height = max(Int(image.extent.integral.height), 1)
        let (pixels, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (cost, costOverflow) = pixels.multipliedReportingOverflow(by: 8)
        images.setObject(image, forKey: key.cacheKey as NSString, cost: pixelOverflow || costOverflow ? Int.max : cost)
    }

    func removeAll() {
        images.removeAllObjects()
    }
}

protocol EffectPackageTemporalFrameProviding {
    func renderTemporalFrame(layerID: UUID, compositionFrame: Int) async throws -> CIImage
}

protocol EffectPackageLayerReferenceProviding {
    func renderLayerReference(layerID: UUID, compositionFrame: Int) async throws -> CIImage?
}

struct EffectPackageResolvedInputs {
    let temporalFrames: [Int: CIImage]
    let layerInputs: [String: CIImage]
}

enum EffectPackageRenderHost {
    static func resolveInputs(
        for plan: EffectPackageRenderPlan,
        temporalLayerID: UUID,
        currentFrame: Int,
        projectID: UUID,
        compositionID: UUID,
        compositionRevision: Int,
        outputSize: CGSize,
        temporalCache: EffectPackageTemporalFrameCache,
        temporalProvider: EffectPackageTemporalFrameProviding?,
        layerProvider: EffectPackageLayerReferenceProviding?
    ) async throws -> EffectPackageResolvedInputs {
        var temporal: [Int: CIImage] = [:]
        for request in plan.temporalFrames {
            guard let temporalProvider else {
                throw EffectPackageRenderPlanningError.missingTemporalFrame(offset: request.offset)
            }
            let key = EffectPackageTemporalFrameCacheKey(
                projectID: projectID,
                compositionID: compositionID,
                compositionRevision: compositionRevision,
                layerID: temporalLayerID,
                frame: request.compositionFrame,
                width: max(Int(outputSize.width), 1),
                height: max(Int(outputSize.height), 1),
                renderIdentity: plan.cacheIdentity
            )
            if let cached = temporalCache.image(for: key) {
                temporal[request.offset] = cached
            } else {
                let rendered = try await temporalProvider.renderTemporalFrame(
                    layerID: temporalLayerID,
                    compositionFrame: request.compositionFrame
                )
                temporalCache.insert(rendered, for: key)
                temporal[request.offset] = rendered
            }
        }

        var layers: [String: CIImage] = [:]
        for reference in plan.layerReferences {
            guard let layerProvider else {
                if reference.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: reference.parameterKey)
                }
                continue
            }
            guard let image = try await layerProvider.renderLayerReference(
                layerID: reference.layerID,
                compositionFrame: currentFrame
            ) else {
                if reference.required {
                    throw EffectPackageRenderPlanningError.missingLayerReference(key: reference.parameterKey)
                }
                continue
            }
            layers[reference.parameterKey] = image
        }

        try plan.validateResolvedInputs(temporalFrames: temporal, layerInputs: layers)
        return EffectPackageResolvedInputs(temporalFrames: temporal, layerInputs: layers)
    }
}


struct EffectPackageTemporalFrameClosure: EffectPackageTemporalFrameProviding {
    let render: (UUID, Int) async throws -> CIImage

    func renderTemporalFrame(layerID: UUID, compositionFrame: Int) async throws -> CIImage {
        try await render(layerID, compositionFrame)
    }
}

struct EffectPackageLayerReferenceClosure: EffectPackageLayerReferenceProviding {
    let render: (UUID, Int) async throws -> CIImage?

    func renderLayerReference(layerID: UUID, compositionFrame: Int) async throws -> CIImage? {
        try await render(layerID, compositionFrame)
    }
}
