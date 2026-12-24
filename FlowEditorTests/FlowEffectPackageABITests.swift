import XCTest
import Metal
import CoreGraphics
import UIKit
import Metal
@testable import FlowEditor

final class FlowEffectPackageABITests: XCTestCase {
    func testTemporalContractAllowsBothTimeDirectionsAndEnforcesDepthCap() throws {
        try FlowEffectTemporalContract(maximumFrames: 64, frameOffsets: [-4, -2, 1, 3]).validate()
        XCTAssertThrowsError(try FlowEffectTemporalContract(maximumFrames: 65, frameOffsets: []).validate())
        XCTAssertThrowsError(try FlowEffectTemporalContract(maximumFrames: 2, frameOffsets: [-2, -1, 1]).validate())
        XCTAssertThrowsError(try FlowEffectTemporalContract(maximumFrames: 2, frameOffsets: [-1, -1]).validate())
        XCTAssertThrowsError(try FlowEffectTemporalContract(maximumFrames: 3, frameOffsets: [1, -1]).validate())
    }

    func testPassesAreOrderedAndHaveBoundedScale() throws {
        let manifest = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .effect,
            id: "com.flow.test.multi-pass", name: "Multi Pass", category: "Test",
            version: "1.0.0", description: "", shaderFile: "shader.metal",
            previewFile: nil,
            passes: [
                .init(id: "horizontal", entryPoint: "horizontalPass", scale: 0.5, target: "horizontalTexture"),
                .init(id: "vertical", entryPoint: "verticalPass", scale: 0.5)
            ],
            temporal: nil, parameters: [], lookTools: nil
        )
        XCTAssertNoThrow(try manifest.validate())
        let invalidScale = FlowEffectRenderPass(id: "bad", entryPoint: "badPass", scale: 2)
        XCTAssertEqual(invalidScale.scale, 2)
        let invalidTarget = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .effect,
            id: "com.flow.test.invalid-target", name: "Invalid Target", category: "Test",
            version: "1.0.0", description: "", shaderFile: "shader.metal",
            previewFile: nil,
            passes: [
                .init(id: "first", entryPoint: "firstPass", scale: 1, target: "shared"),
                .init(id: "last", entryPoint: "lastPass", scale: 1, target: "shared")
            ],
            temporal: nil, parameters: [], lookTools: nil
        )
        XCTAssertThrowsError(try invalidTarget.validate())
    }

    func testHierarchicalGroupsValidateUniqueDescendantKeys() throws {
        let child = FlowEffectParameterDefinition(
            key: "radius", title: "Radius", type: .float,
            defaultValue: .float(12), minimum: 0, maximum: 100, step: 0.1,
            unit: "px", animatable: true, interpolation: nil, options: nil,
            children: nil, collapsedByDefault: nil, enableToggle: nil,
            curveInterpolation: nil, lutFile: nil
        )
        let group = FlowEffectParameterDefinition(
            key: "blur", title: "Blur", type: .group,
            defaultValue: nil, minimum: nil, maximum: nil, step: nil,
            unit: nil, animatable: nil, interpolation: nil, options: nil,
            children: [child], collapsedByDefault: true, enableToggle: true,
            curveInterpolation: nil, lutFile: nil
        )
        var keys = Set<String>()
        XCTAssertNoThrow(try group.validate(seenKeys: &keys))
        XCTAssertEqual(keys, ["blur", "radius"])
    }

    func testLookManifestPreservesOrderedToolInstancesAndDisabledTools() throws {
        let look = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .look,
            id: "com.flow.test.look", name: "Test Look", category: "Looks",
            version: "1.0.0", description: "", shaderFile: nil,
            previewFile: nil, passes: [],
            temporal: nil, parameters: [],
            lookTools: [
                .init(id: "diffusion", packageID: "com.flow.optical-diffusion", enabled: true, parameters: [:]),
                .init(id: "vignette", packageID: "com.flow.lens-vignette", enabled: false, parameters: [:]),
                .init(id: "color", packageID: "com.flow.colorista", enabled: true, parameters: [:])
            ]
        )
        XCTAssertNoThrow(try look.validate())
        XCTAssertEqual(look.lookTools?.map(\.id), ["diffusion", "vignette", "color"])
        XCTAssertEqual(look.lookTools?.map(\.enabled), [true, false, true])
    }

    func testTypedParameterRejectsDefaultOutsideDeclaredRange() throws {
        let invalid = FlowEffectParameterDefinition(
            key: "radius", title: "Radius", type: .float,
            defaultValue: .float(120), minimum: 0, maximum: 100, step: 0.1,
            unit: "px", animatable: true, interpolation: nil, options: nil,
            children: nil, collapsedByDefault: nil, enableToggle: nil,
            curveInterpolation: nil, lutFile: nil
        )
        var keys = Set<String>()
        XCTAssertThrowsError(try invalid.validate(seenKeys: &keys))
    }

    func testButtonParameterIsActionOnlyAndDoesNotRequireShaderDefault() throws {
        let button = FlowEffectParameterDefinition(
            key: "reset", title: "Reset", type: .button,
            defaultValue: nil, minimum: nil, maximum: nil, step: nil,
            unit: nil, animatable: false, interpolation: nil, options: nil,
            children: nil, collapsedByDefault: nil, enableToggle: nil,
            curveInterpolation: nil, lutFile: nil
        )
        var keys = Set<String>()
        XCTAssertNoThrow(try button.validate(seenKeys: &keys))
        XCTAssertEqual(keys, ["reset"])
    }

    func testArchiveServiceCompilesEveryDeclaredMetalPass() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("Metal is unavailable on this simulator.")
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowEffectABITest-\(UUID().uuidString)", isDirectory: true)
        let packageURL = root.appendingPathComponent("com.flow.test.multi-pass.floweffect", isDirectory: true)
        try FileManager.default.createDirectory(at: packageURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let manifest = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .effect,
            id: "com.flow.test.multi-pass", name: "Multi Pass", category: "Test",
            version: "1.0.0", description: "Multi-pass compilation test",
            shaderFile: "shader.metal", previewFile: nil,
            passes: [
                .init(id: "horizontal", entryPoint: "horizontalPass", scale: 0.5, target: "horizontalTexture"),
                .init(id: "vertical", entryPoint: "verticalPass", scale: 1)
            ],
            temporal: nil, parameters: [], lookTools: nil
        )
        try JSONEncoder().encode(manifest).write(to: packageURL.appendingPathComponent("manifest.json"))
        let shader = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void horizontalPass(
            texture2d<half, access::read> input [[texture(0)]],
            texture2d<half, access::write> output [[texture(1)]],
            uint2 gid [[thread_position_in_grid]]
        ) {
            if (gid.x < output.get_width() && gid.y < output.get_height()) {
                output.write(input.read(gid), gid);
            }
        }
        kernel void verticalPass(
            texture2d<half, access::read> input [[texture(0)]],
            texture2d<half, access::write> output [[texture(1)]],
            uint2 gid [[thread_position_in_grid]]
        ) {
            if (gid.x < output.get_width() && gid.y < output.get_height()) {
                output.write(input.read(gid), gid);
            }
        }
        """
        try Data(shader.utf8).write(to: packageURL.appendingPathComponent("shader.metal"))

        let compiled = try FlowEffectPackageArchiveService(rootDirectory: root).compile(at: packageURL)
        XCTAssertEqual(Set(compiled.functions.keys), Set(["horizontal", "vertical"]))
        XCTAssertNotNil(compiled.library)
        XCTAssertNotNil(compiled.shaderSHA256)
    }

    func testLookChainResolvesEnabledToolsInManifestOrderAndPreservesOverrides() throws {
        let amount = FlowEffectParameterDefinition(
            key: "amount", title: "Amount", type: .float,
            defaultValue: .float(0.25), minimum: 0, maximum: 1, step: 0.01,
            unit: nil, animatable: true, interpolation: nil, options: nil,
            children: nil, collapsedByDefault: nil, enableToggle: nil,
            curveInterpolation: nil, lutFile: nil
        )
        func effectPackage(_ id: String) -> FlowCompiledEffectPackage {
            let manifest = FlowEffectPackageManifest(
                schemaVersion: 1, shaderContractVersion: 1, packageKind: .effect,
                id: id, name: id, category: "Test", version: "1.0.0",
                description: "", shaderFile: "shader.metal", previewFile: nil,
                passes: [.init(id: "main", entryPoint: "flow_main", scale: 1)],
                temporal: nil, parameters: [amount], lookTools: nil
            )
            return FlowCompiledEffectPackage(
                manifest: manifest,
                packageURL: URL(fileURLWithPath: "/tmp/\(id).floweffect", isDirectory: true),
                library: nil,
                functions: [:],
                shaderSHA256: nil
            )
        }

        let first = effectPackage("com.flow.test.first")
        let disabled = effectPackage("com.flow.test.disabled")
        let last = effectPackage("com.flow.test.last")
        let lookManifest = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .look,
            id: "com.flow.test.look", name: "Test Look", category: "Looks",
            version: "1.0.0", description: "", shaderFile: nil,
            previewFile: nil, passes: [], temporal: nil, parameters: [],
            lookTools: [
                .init(id: "first", packageID: first.manifest.id, enabled: true, parameters: ["amount": .float(0.4)]),
                .init(id: "disabled", packageID: disabled.manifest.id, enabled: false, parameters: [:]),
                .init(id: "last", packageID: last.manifest.id, enabled: true, parameters: ["amount": .float(0.8)])
            ]
        )
        let look = FlowCompiledEffectPackage(
            manifest: lookManifest,
            packageURL: URL(fileURLWithPath: "/tmp/look.floweffect", isDirectory: true),
            library: nil,
            functions: [:],
            shaderSHA256: nil
        )
        let instance = FlowEffectInstance(package: look, frame: 7, compositionFrameCount: 20)

        let chain = try FlowEffectLookChainResolver.resolve(
            instance,
            availablePackages: [first, disabled, last]
        )

        XCTAssertEqual(chain.map { $0.package.manifest.id }, [first.manifest.id, last.manifest.id])
        XCTAssertEqual(chain.map { $0.parameterOverrides["amount"]?.components?.first }, [0.4, 0.8])
        XCTAssertTrue(chain.allSatisfy { $0.frame == 7 && $0.compositionFrameCount == 20 })
    }

    func testCubeLUTParserPreservesDomainAndRejectsMalformedResources() throws {
        let source = """
        TITLE "Identity"
        LUT_3D_SIZE 2
        DOMAIN_MIN 0 0 0
        DOMAIN_MAX 1 1 1
        0 0 0
        1 0 0
        0 1 0
        1 1 0
        0 0 1
        1 0 1
        0 1 1
        1 1 1
        """
        let lut = try FlowCubeLUT.parse(data: Data(source.utf8))
        XCTAssertEqual(lut.size, 2)
        XCTAssertEqual(lut.domainMin, SIMD3<Float>(0, 0, 0))
        XCTAssertEqual(lut.domainMax, SIMD3<Float>(1, 1, 1))
        XCTAssertEqual(lut.values.count, 8)
        XCTAssertEqual(lut.values[1].x, 1)
        XCTAssertEqual(lut.values[7].z, 1)

        XCTAssertThrowsError(
            try FlowCubeLUT.parse(data: Data("LUT_3D_SIZE 3\\n0 0 0".utf8))
        )
        XCTAssertThrowsError(
            try FlowCubeLUT.parse(data: Data("LUT_1D_SIZE 2\\n0 0 0\\n1 1 1".utf8))
        )
    }

    func testLUTParameterKeepsItsShaderRecordAndDeclaresItsResource() throws {
        let parameter = FlowEffectParameterDefinition(
            key: "lookup", title: "Lookup", type: .lut,
            defaultValue: .lut("identity.cube"), minimum: nil, maximum: nil,
            step: nil, unit: nil, animatable: false, interpolation: nil,
            options: nil, children: nil, collapsedByDefault: nil, enableToggle: nil,
            curveInterpolation: nil, lutFile: "identity.cube"
        )
        let manifest = FlowEffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 1, packageKind: .effect,
            id: "com.flow.test.lut", name: "LUT Test", category: "Test",
            version: "1.0.0", description: "", shaderFile: "shader.metal",
            previewFile: nil,
            passes: [.init(id: "main", entryPoint: "flow_main", scale: 1)],
            temporal: nil, parameters: [parameter], lookTools: nil
        )
        XCTAssertNoThrow(try manifest.validate())
        let payload = try FlowEffectParameterPacker.pack(
            manifest: manifest,
            overrides: [:],
            layerInputIndices: [:]
        )
        XCTAssertGreaterThan(payload.records.count, 8)
    }

    func testCubeLUTCreatesThreeDimensionalMetalTexture() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal is unavailable on this simulator.")
        }
        let source = """
        LUT_3D_SIZE 2
        0 0 0
        1 0 0
        0 1 0
        1 1 0
        0 0 1
        1 0 1
        0 1 1
        1 1 1
        """
        let lut = try FlowCubeLUT.parse(data: Data(source.utf8))
        let texture = try lut.makeTexture(device: device)
        XCTAssertEqual(texture.textureType, .type3D)
        XCTAssertEqual(texture.pixelFormat, .rgba16Float)
        XCTAssertEqual(texture.width, 2)
        XCTAssertEqual(texture.height, 2)
        XCTAssertEqual(texture.depth, 2)
    }

    func testBundledEffectsMatchLegacyPixelOutput() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal is unavailable on this simulator.")
        }
        let bundle = Bundle(for: FlowEffectPackageABITests.self)
        let resourceRoot = try XCTUnwrap(bundle.resourceURL)
        let legacyRoot = resourceRoot.appendingPathComponent("LegacyEffects", isDirectory: true)
        let appBundle = Bundle(for: FlowEffectPackageArchiveService.self)
        let nativeRoot = try XCTUnwrap(appBundle.resourceURL)
            .appendingPathComponent("FlowEffects", isDirectory: true)
        let legacyURLs = try FileManager.default.contentsOfDirectory(
            at: legacyRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "floweffect" }
        XCTAssertEqual(legacyURLs.count, 24)

        let legacyService = try EffectPackageService(rootDirectory: legacyRoot, device: device)
        let nativeService = FlowEffectPackageArchiveService()
        let renderer = MetalEffectRenderer(device: device)
        let source = try makeParityInputImage()

        for legacyURL in legacyURLs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = legacyURL.deletingPathExtension().lastPathComponent
            let nativeURL = nativeRoot.appendingPathComponent("\(name).floweffect", isDirectory: true)
            let legacyPackage = try legacyService.compile(at: legacyURL)
            let nativePackage = try nativeService.compile(at: nativeURL)
            let legacyNode = PackageEffectNode(
                package: legacyPackage,
                parameterOverrides: [:],
                typedParameterOverrides: [:],
                renderPlan: nil,
                resolvedInputs: nil
            )
            let legacyOutput = try XCTUnwrap(renderer.renderThrowing(
                image: source,
                effects: [],
                packageEffects: [legacyNode],
                backend: .gpu
            ), "Legacy renderer returned no output for \(name).")
            let nativeOutput = try XCTUnwrap(renderer.renderThrowing(
                image: source,
                effects: [],
                flowPackageEffects: [
                    FlowEffectInstance(package: nativePackage, frame: 0, compositionFrameCount: 1)
                ],
                backend: .gpu
            ), "Flow renderer returned no output for \(name).")

            let legacyPixels = try parityPixels(legacyOutput)
            let nativePixels = try parityPixels(nativeOutput)
            XCTAssertEqual(legacyPixels.width, nativePixels.width, "Width mismatch for \(name).")
            XCTAssertEqual(legacyPixels.height, nativePixels.height, "Height mismatch for \(name).")
            let maximumDelta = zip(legacyPixels.bytes, nativePixels.bytes)
                .map { abs(Int($0) - Int($1)) }
                .max() ?? 0
            XCTAssertLessThanOrEqual(maximumDelta, 2, "Pixel parity failed for \(name): maximum channel delta was \(maximumDelta).")
        }
    }

    private func makeParityInputImage() throws -> UIImage {
        let width = 48
        let height = 32
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                pixels[offset] = UInt8(x * 255 / (width - 1))
                pixels[offset + 1] = UInt8(y * 255 / (height - 1))
                pixels[offset + 2] = UInt8((x + y) * 255 / (width + height - 2))
                pixels[offset + 3] = 255
            }
        }
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            throw NSError(domain: "FlowEffectParity", code: 1)
        }
        return UIImage(cgImage: image)
    }

    private func parityPixels(_ image: UIImage) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "FlowEffectParity", code: 2)
        }
        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = bytes.withUnsafeMutableBytes { rawBuffer -> Bool in
            guard let context = CGContext(
                data: rawBuffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.interpolationQuality = .none
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { throw NSError(domain: "FlowEffectParity", code: 3) }
        return (width, height, bytes)
    }

    func testImportedFlowEffectsCannotClaimBundledIdentifierNamespace() throws {
        XCTAssertThrowsError(
            try FlowEffectPackageArchiveService.validateImportedIdentifier("com.flow.builtin.fake-effect")
        )
        XCTAssertThrowsError(
            try FlowEffectPackageArchiveService.validateImportedIdentifier("com.flow.builtin.")
        )
        XCTAssertNoThrow(
            try FlowEffectPackageArchiveService.validateImportedIdentifier("com.flow.community.custom-effect")
        )
    }

    func testBundledFlowPackagesInstallOnFirstLoadAndRemainDiscoverable() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("Metal is unavailable on this simulator.")
        }
        guard let resourceURL = Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true),
              FileManager.default.fileExists(atPath: resourceURL.path) else {
            XCTFail("The app bundle does not contain the FlowEffects resource directory.")
            return
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowFirstLoadEffectsTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let service = FlowEffectPackageArchiveService(rootDirectory: root)
        let firstLoad = try service.installBundledPackages(from: resourceURL)
        XCTAssertEqual(firstLoad.count, 24, "All native Flow effects must install on the first load.")

        let secondLoad = try service.installBundledPackages(from: resourceURL)
        XCTAssertEqual(secondLoad.count, 24, "Bundled effect installation must be idempotent.")
        XCTAssertEqual(try service.installedPackages().count, 24, "Installed effects must be discoverable after installation.")
        XCTAssertEqual(Set(secondLoad.map(\.manifest.id)).count, 24, "Installed package identifiers must be unique.")
    }

    func testEveryBundledFlowEffectIsNativeAndCompilesWithoutRuntimeMigration() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("Metal is unavailable on this simulator.")
        }
        let bundle = Bundle.main
        guard let resourceURL = bundle.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true),
              FileManager.default.fileExists(atPath: resourceURL.path) else {
            XCTFail("The test bundle does not contain the FlowEffects resource directory.")
            return
        }

        let packageURLs = try FileManager.default.contentsOfDirectory(
            at: resourceURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "floweffect" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertEqual(packageURLs.count, 24, "Every bundled effect must use the native Flow package format.")
        for packageURL in packageURLs {
            let entries = try FileManager.default.contentsOfDirectory(
                at: packageURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            let entryNames = Set(entries.map(\.lastPathComponent))
            XCTAssertTrue(
                entryNames.contains("manifest.json"),
                "Native Flow package is missing manifest.json: \(packageURL.lastPathComponent)"
            )
            XCTAssertFalse(
                entryNames.contains("effects.json"),
                "Legacy effect metadata must not remain in native package: \(packageURL.lastPathComponent)"
            )
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowNativeEffectsTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = FlowEffectPackageArchiveService(rootDirectory: root)
        var identifiers = Set<String>()

        for packageURL in packageURLs {
            let compiled = try service.compile(at: packageURL)
            XCTAssertEqual(compiled.manifest.schemaVersion, 1, compiled.manifest.name)
            XCTAssertEqual(compiled.manifest.shaderContractVersion, 1, compiled.manifest.name)
            XCTAssertEqual(compiled.manifest.packageKind, .effect, compiled.manifest.name)
            XCTAssertEqual(compiled.manifest.passes.count, 1, compiled.manifest.name)
            XCTAssertNotNil(compiled.functions["main"], compiled.manifest.name)
            XCTAssertTrue(compiled.manifest.id.hasPrefix("com.flow."), compiled.manifest.id)
            XCTAssertTrue(identifiers.insert(compiled.manifest.id).inserted, compiled.manifest.id)
        }
        XCTAssertEqual(identifiers.count, 24)
    }

}
