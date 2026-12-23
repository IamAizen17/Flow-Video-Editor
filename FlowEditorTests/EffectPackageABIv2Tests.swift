import XCTest
@testable import FlowEditor

final class EffectPackageABIv2Tests: XCTestCase {
    func testBundledEffectsFromEditorEffectSetAreAvailable() throws {
        let resourceBundle = Bundle(for: Self.self)
        let bundledDirectory = try XCTUnwrap(resourceBundle.resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true))
        let packages = try EffectPackageService().bundledPackages(from: bundledDirectory)
        let packageIDs = Set(packages.map { $0.manifest.id })
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.brightness-contrast"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.mosaic"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.find-edges"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.levels"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.directional-blur"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.posterize"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.emboss"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.tint"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.sharpen"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.exposure"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.mirror"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.tritone"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.color-balance"))
        XCTAssertTrue(packageIDs.contains("com.flow.builtin.curves"))
    }

    func testBrokenBundledPackageDoesNotBlockHealthyPackageDiscovery() throws {
        let resourceBundle = Bundle(for: Self.self)
        let sourceDirectory = try XCTUnwrap(
            resourceBundle.resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true)
        )
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowEffectIsolation-\(UUID().uuidString)", isDirectory: true)
        let installDirectory = temporaryDirectory.appendingPathComponent("Installed", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        let healthyPackage = sourceDirectory.appendingPathComponent("gaussian-blur.floweffect", isDirectory: true)
        try FileManager.default.copyItem(
            at: healthyPackage,
            to: temporaryDirectory.appendingPathComponent("gaussian-blur.floweffect", isDirectory: true)
        )

        let brokenPackage = temporaryDirectory.appendingPathComponent("broken.floweffect", isDirectory: true)
        try FileManager.default.createDirectory(at: brokenPackage, withIntermediateDirectories: true)
        try Data("{ invalid json".utf8).write(to: brokenPackage.appendingPathComponent("effects.json"))
        try Data("kernel void flow_main() {}".utf8).write(to: brokenPackage.appendingPathComponent("shader.metal"))

        let brokenShaderPackage = temporaryDirectory.appendingPathComponent("broken-shader.floweffect", isDirectory: true)
        try FileManager.default.copyItem(at: healthyPackage, to: brokenShaderPackage)
        let brokenManifestURL = brokenShaderPackage.appendingPathComponent("effects.json")
        var brokenManifest = try String(contentsOf: brokenManifestURL, encoding: .utf8)
        brokenManifest = brokenManifest
            .replacingOccurrences(of: "com.flow.builtin.gaussian-blur", with: "com.flow.test.broken-shader")
            .replacingOccurrences(of: "Gaussian Blur", with: "Broken Shader")
        try brokenManifest.write(to: brokenManifestURL, atomically: true, encoding: .utf8)
        let brokenShaderURL = brokenShaderPackage.appendingPathComponent("shader.metal")
        let validShader = try String(contentsOf: brokenShaderURL, encoding: .utf8)
        try (validShader + "\nthis is deliberately invalid Metal syntax;\n").write(
            to: brokenShaderURL,
            atomically: true,
            encoding: .utf8
        )

        let service = try EffectPackageService(rootDirectory: installDirectory)
        let packages = try service.bundledPackages(from: temporaryDirectory)
        let packageIDs = Set(packages.map { $0.manifest.id })

        XCTAssertTrue(packageIDs.contains("com.flow.builtin.gaussian-blur"))
        XCTAssertFalse(packageIDs.contains("broken"))
        XCTAssertFalse(packageIDs.contains("com.flow.test.broken-shader"))
        XCTAssertTrue(service.lastLoadDiagnostics.contains { $0.contains("broken.floweffect") })
        XCTAssertTrue(service.lastLoadDiagnostics.contains { $0.contains("broken-shader.floweffect") })

        let brokenInstalledPackage = installDirectory.appendingPathComponent("broken-installed.floweffect", isDirectory: true)
        try FileManager.default.createDirectory(at: brokenInstalledPackage, withIntermediateDirectories: true)
        try Data("{ invalid json".utf8).write(to: brokenInstalledPackage.appendingPathComponent("effects.json"))
        try Data("kernel void flow_main() {}".utf8).write(to: brokenInstalledPackage.appendingPathComponent("shader.metal"))

        let installedPackages = try service.installedPackages()
        XCTAssertTrue(installedPackages.contains { $0.manifest.id == "com.flow.builtin.gaussian-blur" })
        XCTAssertTrue(service.lastLoadDiagnostics.contains { $0.contains("broken-installed.floweffect") })
    }

    func testMetalCompileFailureDoesNotBlockHealthyPackageDiscovery() throws {
        let resourceBundle = Bundle(for: Self.self)
        let sourceDirectory = try XCTUnwrap(
            resourceBundle.resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true)
        )
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowEffectMetalIsolation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        let healthySource = sourceDirectory.appendingPathComponent("gaussian-blur.floweffect", isDirectory: true)
        let healthyCopy = temporaryDirectory.appendingPathComponent("healthy.floweffect", isDirectory: true)
        let brokenCopy = temporaryDirectory.appendingPathComponent("broken-metal.floweffect", isDirectory: true)
        try FileManager.default.copyItem(at: healthySource, to: healthyCopy)
        try FileManager.default.copyItem(at: healthySource, to: brokenCopy)

        let manifestURL = brokenCopy.appendingPathComponent("effects.json")
        var manifest = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
        )
        manifest["id"] = "com.flow.test.broken-metal"
        manifest["name"] = "Broken Metal"
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: manifestURL, options: .atomic)

        let shaderURL = brokenCopy.appendingPathComponent("shader.metal")
        var shader = try String(contentsOf: shaderURL, encoding: .utf8)
        shader += "\nthis is not valid Metal source;\n"
        try Data(shader.utf8).write(to: shaderURL, options: .atomic)

        let service = try EffectPackageService()
        let packages = try service.bundledPackages(from: temporaryDirectory)
        XCTAssertTrue(packages.contains { $0.manifest.id == "com.flow.builtin.gaussian-blur" })
        XCTAssertFalse(packages.contains { $0.manifest.id == "com.flow.test.broken-metal" })
        XCTAssertTrue(service.lastLoadDiagnostics.contains { $0.contains("broken-metal.floweffect") })
    }

    func testDuplicateInstalledPackageIdentifiersAreSkippedIndividually() throws {
        let resourceBundle = Bundle(for: Self.self)
        let sourceDirectory = try XCTUnwrap(
            resourceBundle.resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true)
        )
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowEffectDuplicate-\(UUID().uuidString)", isDirectory: true)
        let installDirectory = temporaryDirectory.appendingPathComponent("Installed", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)
        let source = sourceDirectory.appendingPathComponent("gaussian-blur.floweffect", isDirectory: true)
        try FileManager.default.copyItem(
            at: source,
            to: installDirectory.appendingPathComponent("first-copy.floweffect", isDirectory: true)
        )
        try FileManager.default.copyItem(
            at: source,
            to: installDirectory.appendingPathComponent("second-copy.floweffect", isDirectory: true)
        )
        let healthySource = sourceDirectory.appendingPathComponent("sharpen.floweffect", isDirectory: true)
        try FileManager.default.copyItem(
            at: healthySource,
            to: installDirectory.appendingPathComponent("sharpen.floweffect", isDirectory: true)
        )

        let service = try EffectPackageService(rootDirectory: installDirectory)
        let packages = try service.installedPackages()
        XCTAssertEqual(
            packages.filter { $0.manifest.id == "com.flow.builtin.gaussian-blur" }.count,
            1
        )
        XCTAssertTrue(service.lastLoadDiagnostics.contains {
            $0.contains("Duplicate installed package identifier")
        })
        XCTAssertTrue(packages.contains { $0.manifest.id == "com.flow.builtin.sharpen" })
    }

    func testNewEffectPackagesExposeDocumentedAdobeControlLabels() throws {
        let resourceBundle = Bundle(for: Self.self)
        let bundledDirectory = try XCTUnwrap(
            resourceBundle.resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true)
        )
        let packages = try EffectPackageService().bundledPackages(from: bundledDirectory)
        let byName = Dictionary(
            packages.map { ($0.manifest.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let directionalBlur = try XCTUnwrap(byName["Directional Blur"])
        XCTAssertEqual(directionalBlur.manifest.typedParameters?.map(\.title), ["Blur Length", "Direction"])
        XCTAssertEqual(directionalBlur.manifest.typedParameters?.first?.maximum, 1000)

        let posterize = try XCTUnwrap(byName["Posterize"])
        XCTAssertEqual(posterize.manifest.typedParameters?.map(\.title), ["Level"])
        XCTAssertEqual(posterize.manifest.typedParameters?.first?.minimum, 2)
        XCTAssertEqual(posterize.manifest.typedParameters?.first?.maximum, 255)

        let emboss = try XCTUnwrap(byName["Emboss"])
        XCTAssertEqual(emboss.manifest.typedParameters?.map(\.title), [
            "Direction", "Relief", "Contrast", "Blend With Original"
        ])

        let tint = try XCTUnwrap(byName["Tint"])
        XCTAssertEqual(tint.manifest.typedParameters?.map(\.title), [
            "Map Black To", "Map White To", "Amount To Tint"
        ])
        let sharpen = try XCTUnwrap(byName["Sharpen"])
        XCTAssertEqual(sharpen.manifest.typedParameters?.map(\.title), ["Sharpen Amount"])

        let exposure = try XCTUnwrap(byName["Exposure"])
        XCTAssertEqual(exposure.manifest.typedParameters?.map(\.title), [
            "Channel",
            "Exposure", "Offset", "Gamma Correction",
            "Exposure", "Offset", "Gamma Correction",
            "Exposure", "Offset", "Gamma Correction",
            "Exposure", "Offset", "Gamma Correction",
            "Bypass Linear Light Conversion"
        ])
        XCTAssertEqual(exposure.manifest.typedParameters?.first?.options?.map(\.title), [
            "Master", "Individual Channels"
        ])
        XCTAssertEqual(exposure.manifest.typedParameters?.first?.defaultValue?.string, "Master")
        XCTAssertEqual(exposure.manifest.typedParameters?.last?.defaultValue?.boolean, false)
        XCTAssertEqual(
            exposure.manifest.typedParameters?.first(where: { $0.key == "redExposure" })?.visibleWhen?.equals,
            "individualChannels"
        )

        let tritone = try XCTUnwrap(byName["Tritone"])
        XCTAssertEqual(tritone.manifest.typedParameters?.map(\.title), [
            "Highlights", "Midtones", "Shadows", "Blend With Original"
        ])
        XCTAssertEqual(tritone.manifest.typedParameters?.last?.defaultValue?.components?.first, 0)

        let unsharpMask = try XCTUnwrap(byName["Unsharp Mask"])
        XCTAssertEqual(unsharpMask.manifest.typedParameters?.map(\.title), ["Amount", "Radius", "Threshold"])
        XCTAssertEqual(unsharpMask.manifest.rendering?.inputPadding, 8)

        let blackAndWhite = try XCTUnwrap(byName["Black & White"])
        XCTAssertEqual(blackAndWhite.manifest.typedParameters?.map(\.title), [
            "Reds", "Yellows", "Greens", "Cyans", "Blues", "Magentas", "Tint", "Tint Color"
        ])
        let channelMixer = try XCTUnwrap(byName["Channel Mixer"])
        XCTAssertEqual(channelMixer.manifest.typedParameters?.map(\.title), [
            "Red-Red", "Red-Green", "Red-Blue", "Red-Const",
            "Green-Red", "Green-Green", "Green-Blue", "Green-Const",
            "Blue-Red", "Blue-Green", "Blue-Blue", "Blue-Const", "Monochrome"
        ])

        let curves = try XCTUnwrap(byName["Curves"])
        XCTAssertEqual(curves.manifest.typedParameters?.map(\.title), ["Channel", "Curve"])
        XCTAssertEqual(curves.manifest.typedParameters?.first?.options?.map(\.title), ["RGB", "Red", "Green", "Blue"])
        XCTAssertEqual(curves.manifest.typedParameters?.last?.defaultValue?.points, [
            [0, 0], [0.25, 0.25], [0.5, 0.5], [0.75, 0.75], [1, 1]
        ])

        for name in ["Sharpen", "Exposure", "Tint", "Tritone", "Color Balance"] {
            let package = try XCTUnwrap(byName[name])
            XCTAssertTrue(package.manifest.supportsVersion("1.0.0"))
        }

        let colorBalance = try XCTUnwrap(byName["Color Balance"])
        XCTAssertEqual(colorBalance.manifest.typedParameters?.map(\.title), [
            "Shadow Red Balance", "Shadow Green Balance", "Shadow Blue Balance",
            "Midtone Red Balance", "Midtone Green Balance", "Midtone Blue Balance",
            "Highlight Red Balance", "Highlight Green Balance", "Highlight Blue Balance",
            "Preserve Luminosity"
        ])


    }

    func testCurvePathParametersRequireNormalizedIncreasingCoordinates() {
        XCTAssertTrue(EffectParameterValue.path([[0, 0], [0.5, 0.7], [1, 1]]).validated(for: .path))
        XCTAssertFalse(EffectParameterValue.path([[0, 0], [0.7, 0.7], [0.5, 0.8], [1, 1]]).validated(for: .path))
        XCTAssertFalse(EffectParameterValue.path([[0, 0], [0.5, 0.7], [0.5, 0.8], [1, 1]]).validated(for: .path))
        XCTAssertFalse(EffectParameterValue.path([[0, 0], [1, 1.2]]).validated(for: .path))
    }

    func testTypedParameterBufferUsesAlignedStableRecordsAndSeparatePathPayload() throws {
        XCTAssertEqual(MemoryLayout<EffectParameterBufferHeaderV2>.size, 16)
        XCTAssertEqual(MemoryLayout<EffectParameterRecordV2>.size, 32)
        XCTAssertEqual(MemoryLayout<EffectParameterRecordV2>.alignment, 16)

        let definitions = [
            EffectPackageTypedParameter(
                key: "amount", title: "Amount", type: .float, defaultValue: .float(0.5),
                minimum: 0, maximum: 1, step: 0.01, unit: nil, animatable: true,
                interpolation: nil, group: "Blur", options: nil
            ),
            EffectPackageTypedParameter(
                key: "path", title: "Path", type: .path, defaultValue: .path([[0, 0], [1, 1]]),
                minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
                interpolation: nil, group: nil, options: nil
            )
        ]
        let payload = try EffectShaderABIV2.pack(definitions: definitions, overrides: ["amount": .float(0.75)])
        XCTAssertEqual(payload.records.count, 16 + 2 * 32)
        XCTAssertEqual(payload.pathPoints.count, 2 * MemoryLayout<SIMD2<Float>>.size)
    }

    func testTypedParameterPackingRejectsTypeMismatchAndUnknownKeys() {
        let definition = EffectPackageTypedParameter(
            key: "enabled", title: "Enabled", type: .boolean, defaultValue: .boolean(false),
            minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
            interpolation: nil, group: nil, options: nil
        )
        XCTAssertThrowsError(try EffectShaderABIV2.pack(definitions: [definition], overrides: ["enabled": .float(1)]))
        XCTAssertThrowsError(try EffectShaderABIV2.pack(definitions: [definition], overrides: ["unknown": .boolean(true)]))
    }

    func testV2ManifestValidatesAgainstItsTypedMetalContract() throws {
        let parameter = EffectPackageTypedParameter(
            key: "amount", title: "Amount", type: .float, defaultValue: .float(0.5),
            minimum: 0, maximum: 1, step: 0.01, unit: nil, animatable: true,
            interpolation: nil, group: nil, options: nil
        )
        let manifest = EffectPackageManifest(
            schemaVersion: 1, shaderContractVersion: 2, id: "com.flow.test.v2",
            name: "Typed Test", category: "Stylize", version: "2.0.0", description: "",
            entryPoint: "flow_main", shaderFile: "shader.metal", previewFile: nil,
            parameters: [], typedParameters: [parameter], compatibleVersions: ["1.0.0"]
        )
        XCTAssertTrue(manifest.supportsVersion("1.0.0"))
        XCTAssertTrue(manifest.supportsVersion("2.0.0"))
        XCTAssertFalse(manifest.supportsVersion("0.9.0"))
        XCTAssertNoThrow(try EffectPackageValidator.validate(manifest: manifest, shaderSource: validV2Shader))
    }

    func testTypedParameterKeyframesInterpolateAndHoldDiscreteValues() {
        let definitions = [
            EffectPackageTypedParameter(
                key: "amount", title: "Amount", type: .float, defaultValue: .float(0),
                minimum: 0, maximum: 1, step: 0.01, unit: nil, animatable: true,
                interpolation: .linear, group: nil, options: nil
            ),
            EffectPackageTypedParameter(
                key: "enabled", title: "Enabled", type: .boolean, defaultValue: .boolean(false),
                minimum: nil, maximum: nil, step: nil, unit: nil, animatable: true,
                interpolation: .hold, group: nil, options: nil
            )
        ]
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "amount", values: [0], interpolation: .linear),
            TimelineKeyframe(frame: 10, property: "amount", values: [1], interpolation: .linear),
            TimelineKeyframe(frame: 0, property: "enabled", values: [0], interpolation: .linear),
            TimelineKeyframe(frame: 10, property: "enabled", values: [1], interpolation: .linear)
        ]
        let values = EffectShaderABIV2.evaluatedValues(
            definitions: definitions,
            baseValues: ["amount": .float(0), "enabled": .boolean(false)],
            keyframes: keyframes,
            atFrame: 5
        )
        XCTAssertEqual(values["amount"]?.components?.first ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(values["enabled"]?.boolean, false)
    }

    func testBooleanAndEnumerationValuesPackAsDiscreteTypedRecords() throws {
        let definitions = [
            EffectPackageTypedParameter(
                key: "enabled", title: "Enabled", type: .boolean, defaultValue: .boolean(true),
                minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
                interpolation: .hold, group: nil, options: nil
            ),
            EffectPackageTypedParameter(
                key: "mode", title: "Mode", type: .enumeration, defaultValue: .enumeration("spin"),
                minimum: nil, maximum: nil, step: nil, unit: nil, animatable: false,
                interpolation: .hold, group: nil,
                options: [EffectPackageOption(id: "spin", title: "Spin"), EffectPackageOption(id: "zoom", title: "Zoom")]
            )
        ]
        let payload = try EffectShaderABIV2.pack(definitions: definitions, overrides: [
            "enabled": .boolean(false),
            "mode": .enumeration("zoom")
        ])
        XCTAssertEqual(payload.records.count, 16 + 2 * 32)
        let booleanTag = payload.records.withUnsafeBytes { $0.load(fromByteOffset: 16 + 4, as: UInt32.self) }
        let enumTag = payload.records.withUnsafeBytes { $0.load(fromByteOffset: 16 + 32 + 4, as: UInt32.self) }
        XCTAssertEqual(booleanTag, 3)
        XCTAssertEqual(enumTag, 8)
    }

    func testTypedNumericParametersClampKeyframesAndRejectOutOfRangeOverrides() throws {
        let definition = EffectPackageTypedParameter(
            key: "amount", title: "Amount", type: .float, defaultValue: .float(0.5),
            minimum: 0, maximum: 1, step: 0.01, unit: nil, animatable: true,
            interpolation: .linear, group: nil, options: nil
        )
        let frames = [
            TimelineKeyframe(frame: 0, property: "amount", values: [0.5], interpolation: .linear),
            TimelineKeyframe(frame: 10, property: "amount", values: [2.0], interpolation: .linear)
        ]
        let evaluated = EffectShaderABIV2.evaluatedValues(
            definitions: [definition],
            baseValues: ["amount": .float(0.5)],
            keyframes: frames,
            atFrame: 10
        )
        XCTAssertEqual(evaluated["amount"]?.components?.first, 1.0)
        XCTAssertThrowsError(try EffectShaderABIV2.pack(definitions: [definition], overrides: ["amount": .float(1.5)]))
    }

    func testLegacyPackageEffectDecodesWithoutTypedValues() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "packageID": "com.flow.legacy",
          "packageVersion": "1.0.0",
          "isEnabled": true,
          "parameters": { "amount": 0.5 }
        }
        """
        let decoded = try JSONDecoder().decode(TimelinePackageEffect.self, from: Data(json.utf8))
        XCTAssertNil(decoded.typedParameters)
        XCTAssertEqual(decoded.parameters["amount"], 0.5)
    }

    private var validV2Shader: String {
        """
        #include <metal_stdlib>
        using namespace metal;
        struct FlowEffectParameterRecordV2 {
            uint keyHash;
            uint typeTag;
            uint flags;
            uint payloadOffset;
            float4 value;
        };
        struct FlowEffectParameterBufferV2 {
            uint magic;
            uint version;
            uint recordCount;
            uint pathPointCount;
            FlowEffectParameterRecordV2 records[64];
        };
        kernel void flow_main(
            texture2d<half, access::read> inputTexture [[texture(0)]],
            texture2d<half, access::write> outputTexture [[texture(1)]],
            constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
            device const float2 *pathPoints [[buffer(1)]],
            uint2 position [[thread_position_in_grid]]
        ) {
            if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) return;
            outputTexture.write(inputTexture.read(position), position);
        }
        """
    }
}
