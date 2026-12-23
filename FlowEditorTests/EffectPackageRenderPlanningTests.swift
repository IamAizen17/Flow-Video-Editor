import CoreImage
import XCTest
@testable import FlowEditor

final class EffectPackageRenderPlanningTests: XCTestCase {
    private func manifest(
        inputPadding: Int = 0,
        outputExpansion: Int = 0,
        temporalOffsets: [Int] = [],
        layerInputs: [EffectPackageLayerInput] = [],
        typedParameters: [EffectPackageTypedParameter] = [],
        requiresFullFrame: Bool = false
    ) -> EffectPackageManifest {
        EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 2,
            id: "com.flow.test.render-plan",
            name: "Render Plan",
            category: "Test",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: [],
            typedParameters: typedParameters,
            rendering: EffectPackageRenderContract(
                inputPadding: inputPadding,
                outputExpansion: outputExpansion,
                temporalFrameOffsets: temporalOffsets,
                layerInputs: layerInputs,
                requiresFullFrame: requiresFullFrame
            )
        )
    }

    func testRegionPlanExpandsInputAndOutputWithoutRequestingWholeFrame() throws {
        let plan = try EffectPackageRenderPlanner.makePlan(
            manifest: manifest(inputPadding: 12, outputExpansion: 4),
            shaderDigest: "test-digest",
            inputExtent: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            requestedOutputBounds: CGRect(x: 100, y: 200, width: 320, height: 180),
            frame: 30,
            compositionFrameCount: 300,
            typedValues: [:]
        )
        XCTAssertEqual(plan.outputBounds, CGRect(x: 96, y: 196, width: 328, height: 188))
        XCTAssertEqual(plan.inputRegion, CGRect(x: 84, y: 184, width: 352, height: 212))
        XCTAssertNotEqual(plan.inputRegion, CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    func testTemporalDependenciesClampAtCompositionEdgesAndAffectIdentity() throws {
        let manifest = manifest(temporalOffsets: [-2, 1, 3])
        let plan = try EffectPackageRenderPlanner.makePlan(
            manifest: manifest,
            shaderDigest: "test-digest",
            inputExtent: CGRect(x: 0, y: 0, width: 640, height: 360),
            requestedOutputBounds: CGRect(x: 0, y: 0, width: 640, height: 360),
            frame: 1,
            compositionFrameCount: 10,
            typedValues: [:]
        )
        XCTAssertEqual(plan.temporalFrames, [
            .init(offset: -2, compositionFrame: 0),
            .init(offset: 1, compositionFrame: 2),
            .init(offset: 3, compositionFrame: 4)
        ])
        let otherFrame = try EffectPackageRenderPlanner.makePlan(
            manifest: manifest,
            shaderDigest: "test-digest",
            inputExtent: CGRect(x: 0, y: 0, width: 640, height: 360),
            requestedOutputBounds: CGRect(x: 0, y: 0, width: 640, height: 360),
            frame: 2,
            compositionFrameCount: 10,
            typedValues: [:]
        )
        XCTAssertNotEqual(plan.cacheIdentity, otherFrame.cacheIdentity)
    }

    func testRequiredLayerReferenceMustBePresentAndValid() throws {
        let definition = EffectPackageTypedParameter(
            key: "matte", title: "Matte", type: .layer, defaultValue: .layer(nil),
            minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
            interpolation: .hold, group: nil, options: nil
        )
        let manifest = manifest(layerInputs: [.init(key: "matte", title: "Matte", required: true)], typedParameters: [definition])
        XCTAssertThrowsError(try EffectPackageRenderPlanner.makePlan(
            manifest: manifest,
            shaderDigest: "test-digest",
            inputExtent: CGRect(x: 0, y: 0, width: 100, height: 100),
            requestedOutputBounds: CGRect(x: 0, y: 0, width: 100, height: 100),
            frame: 0,
            compositionFrameCount: 1,
            typedValues: [:]
        )) { XCTAssertEqual($0 as? EffectPackageRenderPlanningError, .missingLayerReference(key: "matte")) }
    }

    func testLayerDependenciesRenderInTopologicalOrderAndRejectCycles() throws {
        let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let third = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        let order = try EffectPackageLayerDependencyGraph.renderOrder(
            layerIDs: [first, second, third],
            dependencies: [third: [second], second: [first]]
        )
        XCTAssertEqual(order, [first, second, third])
        XCTAssertThrowsError(try EffectPackageLayerDependencyGraph.renderOrder(
            layerIDs: [first, second],
            dependencies: [first: [second], second: [first]]
        ))
    }

    func testTemporalFrameCacheSeparatesProjectRevisionAndRenderIdentity() {
        let cache = EffectPackageTemporalFrameCache()
        let image = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        let key = EffectPackageTemporalFrameCacheKey(
            projectID: UUID(), compositionID: UUID(), compositionRevision: 1,
            layerID: UUID(), frame: 3, width: 16, height: 16, renderIdentity: "effect-a"
        )
        cache.insert(image, for: key)
        XCTAssertNotNil(cache.image(for: key))
        XCTAssertNil(cache.image(for: .init(
            projectID: key.projectID, compositionID: key.compositionID, compositionRevision: 2,
            layerID: key.layerID, frame: 3, width: 16, height: 16, renderIdentity: "effect-a"
        )))
        XCTAssertNil(cache.image(for: .init(
            projectID: key.projectID, compositionID: key.compositionID, compositionRevision: 1,
            layerID: key.layerID, frame: 3, width: 16, height: 16, renderIdentity: "effect-b"
        )))
    }
    func testExecutionContextUsesFixedMetalLayoutAndIncludesTemporalOffsets() throws {
        let plan = try EffectPackageRenderPlanner.makePlan(
            manifest: manifest(inputPadding: 4, temporalOffsets: [-2, 2]),
            shaderDigest: "test-digest",
            inputExtent: CGRect(x: 0, y: 0, width: 320, height: 180),
            requestedOutputBounds: CGRect(x: 20, y: 30, width: 100, height: 60),
            frame: 8,
            compositionFrameCount: 20,
            typedValues: [:]
        )
        let data = try EffectPackageExecutionContextV2.pack(plan, layerInputCount: 0)
        XCTAssertEqual(data.count, 208)
    }

    func testLayerParameterPackingUsesResolvedTextureSlotAndRejectsMissingBinding() throws {
        let layerID = UUID().uuidString
        let definition = EffectPackageTypedParameter(
            key: "matte", title: "Matte", type: .layer, defaultValue: .layer(layerID),
            minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
            interpolation: .hold, group: nil, options: nil
        )
        XCTAssertNoThrow(try EffectShaderABIV2.pack(
            definitions: [definition],
            overrides: [:],
            layerInputIndices: ["matte": 3]
        ))
        XCTAssertThrowsError(try EffectShaderABIV2.pack(
            definitions: [definition],
            overrides: [:]
        ))
    }

    func testExtendedV2KernelSignatureRequiresRegionAndAuxiliaryBindings() {
        let shader = """
        kernel void flow_main(
            texture2d<half, access::read> inputTexture [[texture(0)]],
            texture2d<half, access::write> outputTexture [[texture(1)]],
            array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
            array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
            constant FlowEffectRenderContextV2 *renderContext [[buffer(2)]],
            constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
            device const float2 *pathPoints [[buffer(1)]],
            uint2 position [[thread_position_in_grid]]
        )
        """
        XCTAssertTrue(EffectShaderABI.hasExtendedKernelSignature(shader))
        XCTAssertTrue(EffectShaderABI.hasValidKernelSignature(shader, contractVersion: 2, requiresRenderContext: true))
    }

    func testFullFrameEffectsKeepFullInputForPartialOutputRequests() throws {
        let plan = try EffectPackageRenderPlanner.makePlan(
            manifest: manifest(requiresFullFrame: true),
            shaderDigest: "full-frame",
            inputExtent: CGRect(x: 0, y: 0, width: 320, height: 180),
            requestedOutputBounds: CGRect(x: 20, y: 30, width: 100, height: 60),
            frame: 4,
            compositionFrameCount: 12,
            typedValues: [:]
        )
        XCTAssertEqual(plan.inputRegion, CGRect(x: 0, y: 0, width: 320, height: 180))
        XCTAssertEqual(plan.outputBounds, CGRect(x: 20, y: 30, width: 100, height: 60))
    }
    func testFlowV1ExecutionContextAppendsPassScale() throws {
        let plan = EffectPackageRenderPlan(
            inputRegion: CGRect(x: 0, y: 0, width: 320, height: 180),
            outputBounds: CGRect(x: 0, y: 0, width: 160, height: 90),
            sourceExtent: CGRect(x: 0, y: 0, width: 320, height: 180),
            temporalFrames: [],
            layerReferences: [],
            cacheIdentity: "scale-test"
        )
        let data = try FlowEffectExecutionContextV1.pack(plan, layerInputCount: 0)
        XCTAssertEqual(data.count, 224)
        let scaleData = Data(data.suffix(16))
        let scale = scaleData.withUnsafeBytes { source -> SIMD4<Float> in
            var value = SIMD4<Float>(repeating: 0)
            withUnsafeMutableBytes(of: &value) { destination in
                destination.copyBytes(from: source)
            }
            return value
        }
        XCTAssertEqual(scale.x, 2, accuracy: 0.0001)
        XCTAssertEqual(scale.y, 2, accuracy: 0.0001)
        XCTAssertEqual(scale.z, 0.5, accuracy: 0.0001)
        XCTAssertEqual(scale.w, 0.5, accuracy: 0.0001)
    }


}
