import CoreImage
import CoreGraphics
import Foundation
import os

struct RenderGraph {
    typealias Operation = (CIImage, RenderContext) -> CIImage

    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "RenderGraphPerformance"
    )

    private enum Node {
        case operation(label: String, Operation)
        case package(PackageEffectNode)
        case flowPackage(FlowEffectInstance)
    }

    private(set) var nodeCount = 0
    private var nodes: [Node] = []

    mutating func append(_ operation: @escaping Operation, label: String = "CoreImageEffect") {
        nodes.append(.operation(label: label, operation))
        nodeCount += 1
    }

    mutating func appendPackageEffect(
        _ package: CompiledEffectPackage,
        overrides: [String: Double] = [:],
        typedOverrides: [String: EffectParameterValue] = [:],
        renderPlan: EffectPackageRenderPlan? = nil,
        resolvedInputs: EffectPackageResolvedInputs? = nil
    ) {
        appendPackageEffect(PackageEffectNode(
            package: package,
            parameterOverrides: overrides,
            typedParameterOverrides: typedOverrides,
            renderPlan: renderPlan,
            resolvedInputs: resolvedInputs
        ))
    }

    mutating func appendPackageEffect(_ effect: PackageEffectNode) {
        nodes.append(.package(effect))
        nodeCount += 1
    }

    mutating func appendFlowPackageEffect(_ effect: FlowEffectInstance) {
        nodes.append(.flowPackage(effect))
        nodeCount += 1
    }

    func execute(
        input: CIImage,
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CIImage {
        try executeThrowing(
            input: input,
            context: context,
            packageExecutor: nil,
            requestedOutputBounds: requestedOutputBounds
        )
    }

    func executeThrowing(
        input: CIImage,
        context: RenderContext,
        packageExecutor: MetalPackageEffectExecutor?,
        flowPackageExecutor: FlowMetalPackageEffectExecutor? = nil,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CIImage {
        var output = input
        var index = 0
        while index < nodes.count {
            switch nodes[index] {
            case .operation(let label, let operation):
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "CoreImageEffect", signpostID: signpostID,
                            "effect=%{public}@ index=%d", label as NSString, index)
                output = operation(output, context)
                os_signpost(.end, log: Self.performanceLog, name: "CoreImageEffect", signpostID: signpostID)
                index += 1
            case .flowPackage:
                guard let flowPackageExecutor else { throw MetalExecutionError.deviceUnavailable }
                var batch: [FlowEffectInstance] = []
                while index < nodes.count {
                    guard case .flowPackage(let effect) = nodes[index] else { break }
                    batch.append(effect)
                    index += 1
                }
                for (effectIndex, effect) in batch.enumerated() {
                    os_signpost(.event, log: Self.performanceLog, name: "FlowMetalEffectQueued",
                                "effect=%{public}@ batch_index=%d", effect.package.manifest.id as NSString, effectIndex)
                }
                for (effectIndex, effect) in batch.enumerated() {
                    os_signpost(.event, log: Self.performanceLog, name: "FlowMetalEffectQueued",
                                "effect=%{public}@ batch_index=%d", effect.package.manifest.id as NSString, effectIndex)
                }
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "FlowMetalEffectBatch", signpostID: signpostID,
                            "count=%d first=%{public}@", batch.count, (batch.first?.package.manifest.id ?? "none") as NSString)
                output = try flowPackageExecutor.apply(output, packages: batch, context: context, requestedOutputBounds: requestedOutputBounds)
                os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffectBatch", signpostID: signpostID)
            case .package:
                guard let packageExecutor else { throw MetalExecutionError.deviceUnavailable }
                var batch: [PackageEffectNode] = []
                while index < nodes.count {
                    guard case .package(let effect) = nodes[index] else { break }
                    batch.append(effect)
                    index += 1
                }
                for (effectIndex, effect) in batch.enumerated() {
                    os_signpost(.event, log: Self.performanceLog, name: "LegacyMetalEffectQueued",
                                "effect=%{public}@ batch_index=%d", effect.package.manifest.id as NSString, effectIndex)
                }
                for (effectIndex, effect) in batch.enumerated() {
                    os_signpost(.event, log: Self.performanceLog, name: "LegacyMetalEffectQueued",
                                "effect=%{public}@ batch_index=%d", effect.package.manifest.id as NSString, effectIndex)
                }
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "LegacyMetalEffectBatch", signpostID: signpostID,
                            "count=%d first=%{public}@", batch.count, (batch.first?.package.manifest.id ?? "none") as NSString)
                output = try packageExecutor.apply(
                    output,
                    packages: batch,
                    context: context,
                    requestedOutputBounds: requestedOutputBounds
                )
                os_signpost(.end, log: Self.performanceLog, name: "LegacyMetalEffectBatch", signpostID: signpostID)
            }
        }
        return output
    }

    func executeThrowingAsync(
        input: CIImage,
        context: RenderContext,
        packageExecutor: MetalPackageEffectExecutor,
        flowPackageExecutor: FlowMetalPackageEffectExecutor? = nil,
        requestedOutputBounds: CGRect? = nil
    ) async throws -> CIImage {
        var output = input
        var index = 0
        while index < nodes.count {
            switch nodes[index] {
            case .operation(let label, let operation):
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "CoreImageEffect", signpostID: signpostID,
                            "effect=%{public}@ index=%d", label as NSString, index)
                output = operation(output, context)
                os_signpost(.end, log: Self.performanceLog, name: "CoreImageEffect", signpostID: signpostID)
                index += 1
            case .flowPackage:
                guard let flowPackageExecutor else { throw MetalExecutionError.deviceUnavailable }
                var batch: [FlowEffectInstance] = []
                while index < nodes.count {
                    guard case .flowPackage(let effect) = nodes[index] else { break }
                    batch.append(effect)
                    index += 1
                }
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "FlowMetalEffectBatch", signpostID: signpostID,
                            "count=%d first=%{public}@", batch.count, (batch.first?.package.manifest.id ?? "none") as NSString)
                output = try await flowPackageExecutor.applyAsync(output, packages: batch, context: context, requestedOutputBounds: requestedOutputBounds)
                os_signpost(.end, log: Self.performanceLog, name: "FlowMetalEffectBatch", signpostID: signpostID)
            case .package:
                var batch: [PackageEffectNode] = []
                while index < nodes.count {
                    guard case .package(let effect) = nodes[index] else { break }
                    batch.append(effect)
                    index += 1
                }
                let signpostID = OSSignpostID(log: Self.performanceLog)
                os_signpost(.begin, log: Self.performanceLog, name: "LegacyMetalEffectBatch", signpostID: signpostID,
                            "count=%d first=%{public}@", batch.count, (batch.first?.package.manifest.id ?? "none") as NSString)
                output = try await packageExecutor.applyAsync(
                    output,
                    packages: batch,
                    context: context,
                    requestedOutputBounds: requestedOutputBounds
                )
                os_signpost(.end, log: Self.performanceLog, name: "LegacyMetalEffectBatch", signpostID: signpostID)
            }
        }
        return output
    }
}

final class FlowRenderEngine {
    private let packageExecutor = MetalPackageEffectExecutor()
    private let flowPackageExecutor = FlowMetalPackageEffectExecutor()

    func render(
        input: CIImage,
        graph: RenderGraph,
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) -> CGImage? {
        try? renderThrowing(
            input: input,
            graph: graph,
            context: context,
            requestedOutputBounds: requestedOutputBounds
        )
    }

    func renderImageThrowing(
        input: CIImage,
        graph: RenderGraph,
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) async throws -> CIImage {
        try await graph.executeThrowingAsync(
            input: input,
            context: context,
            packageExecutor: packageExecutor,
            flowPackageExecutor: flowPackageExecutor,
            requestedOutputBounds: requestedOutputBounds
        )
    }

    func renderThrowing(
        input: CIImage,
        graph: RenderGraph,
        context: RenderContext,
        requestedOutputBounds: CGRect? = nil
    ) throws -> CGImage? {
        let output = try graph.executeThrowing(
            input: input,
            context: context,
            packageExecutor: packageExecutor,
            flowPackageExecutor: flowPackageExecutor,
            requestedOutputBounds: requestedOutputBounds
        )
        let extent = output.extent.integral
        guard !extent.isNull, !extent.isInfinite, extent.width > 0, extent.height > 0 else { return nil }
        return context.imageContext.createCGImage(output, from: extent)
    }
}
