import CryptoKit
import Foundation
import Metal

struct EffectPackageParameter: Codable, Equatable {
    let key: String
    let title: String
    let defaultValue: Double
    let minimum: Double
    let maximum: Double
    let step: Double
    let unit: String?
    let animatable: Bool?

    var range: ClosedRange<Double> { minimum...maximum }
    var supportsAnimation: Bool { animatable ?? true }

    init(
        key: String,
        title: String,
        defaultValue: Double,
        minimum: Double,
        maximum: Double,
        step: Double,
        unit: String? = nil,
        animatable: Bool? = nil
    ) {
        self.key = key
        self.title = title
        self.defaultValue = defaultValue
        self.minimum = minimum
        self.maximum = maximum
        self.step = step
        self.unit = unit
        self.animatable = animatable
    }
}

struct EffectPackageManifest: Codable, Equatable {
    let schemaVersion: Int
    let shaderContractVersion: Int
    let id: String
    let name: String
    let category: String
    let version: String
    let description: String
    let entryPoint: String
    let shaderFile: String
    let previewFile: String?
    let parameters: [EffectPackageParameter]
    let typedParameters: [EffectPackageTypedParameter]?
    let rendering: EffectPackageRenderContract?
    let compatibleVersions: [String]?
    init(schemaVersion: Int, shaderContractVersion: Int, id: String, name: String, category: String, version: String,
         description: String, entryPoint: String, shaderFile: String, previewFile: String?, parameters: [EffectPackageParameter],
         typedParameters: [EffectPackageTypedParameter]? = nil, rendering: EffectPackageRenderContract? = nil,
         compatibleVersions: [String]? = nil) {
        self.schemaVersion = schemaVersion; self.shaderContractVersion = shaderContractVersion; self.id = id; self.name = name
        self.category = category; self.version = version; self.description = description; self.entryPoint = entryPoint
        self.shaderFile = shaderFile; self.previewFile = previewFile; self.parameters = parameters
        self.typedParameters = typedParameters; self.rendering = rendering
        self.compatibleVersions = compatibleVersions
    }

    func supportsVersion(_ requiredVersion: String) -> Bool {
        version == requiredVersion || (compatibleVersions ?? []).contains(requiredVersion)
    }
}

enum EffectParameterEvaluator {
    static func evaluate(
        definitions: [EffectPackageParameter],
        baseValues: [String: Double],
        keyframes: [TimelineKeyframe],
        atFrame frame: Int,
        compiledEvaluatorProvider: ((String, [Double], Bool) -> TimelineGraphEngine.Evaluator)? = nil
    ) -> [String: Double] {
        var result = baseValues
        for definition in definitions {
            let supplied = baseValues[definition.key] ?? definition.defaultValue
            let fallback = supplied.isFinite ? supplied : definition.defaultValue
            let evaluated: Double
            if definition.supportsAnimation, !keyframes.isEmpty {
                let evaluator = compiledEvaluatorProvider?(
                    definition.key,
                    [fallback],
                    false
                ) ?? TimelineGraphEngine.makeEvaluator(
                    keyframes: keyframes,
                    property: definition.key,
                    fallback: [fallback]
                )
                let values = evaluator.value(at: Double(max(frame, 0)))
                evaluated = values.first.flatMap { $0.isFinite ? $0 : nil } ?? fallback
            } else {
                evaluated = fallback
            }
            result[definition.key] = min(max(evaluated, definition.minimum), definition.maximum)
        }
        return result
    }
}

struct CompiledEffectPackage {
    let manifest: EffectPackageManifest
    let library: MTLLibrary
    let kernel: MTLFunction
    let packageURL: URL
    let shaderDigest: String
    let usesExtendedRenderContext: Bool

    init(
        manifest: EffectPackageManifest,
        library: MTLLibrary,
        kernel: MTLFunction,
        packageURL: URL,
        shaderDigest: String,
        usesExtendedRenderContext: Bool = false
    ) {
        self.manifest = manifest
        self.library = library
        self.kernel = kernel
        self.packageURL = packageURL
        self.shaderDigest = shaderDigest
        self.usesExtendedRenderContext = usesExtendedRenderContext
    }
}

enum EffectPackageError: LocalizedError {
    case invalidPackage(String)
    case unsupportedSchema(Int)
    case unsupportedShaderContract(Int)
    case missingMetalDevice
    case compilationFailed(String)
    case packageAlreadyInstalled(String)
    case packageUnavailable(String)
    case fileOperation(String)

    var errorDescription: String? {
        switch self {
        case .invalidPackage(let reason): return "Invalid effect package: \(reason)"
        case .unsupportedSchema(let version): return "Unsupported effect package schema version: \(version)"
        case .unsupportedShaderContract(let version): return "Unsupported effect shader contract version: \(version)"
        case .missingMetalDevice: return "Metal is not available on this device."
        case .compilationFailed(let reason): return "Metal shader compilation failed: \(reason)"
        case .packageAlreadyInstalled(let id): return "An effect package with ID \(id) is already installed."
        case .packageUnavailable(let id): return "The required effect package or version is not installed: \(id)."
        case .fileOperation(let reason): return "Effect package file operation failed: \(reason)"
        }
    }
}


enum EffectShaderABI {
    static let version = 1
    static let typedVersion = 2
    static let parameterCapacity = 32

    static func packedParameters(
        for manifest: EffectPackageManifest,
        overrides: [String: Double] = [:]
    ) throws -> [Float] {
        guard manifest.parameters.count <= parameterCapacity else {
            throw EffectPackageError.invalidPackage("An effect can define at most 32 parameters.")
        }
        let declaredKeys = Set(manifest.parameters.map(\.key))
        guard Set(overrides.keys).isSubset(of: declaredKeys) else {
            throw EffectPackageError.invalidPackage("Parameter values contain an undeclared key.")
        }

        var packed = [Float](repeating: 0, count: parameterCapacity)
        for (index, parameter) in manifest.parameters.enumerated() {
            let value = overrides[parameter.key] ?? parameter.defaultValue
            guard value.isFinite,
                  value >= parameter.minimum,
                  value <= parameter.maximum else {
                throw EffectPackageError.invalidPackage("Parameter \(parameter.key) is outside its declared range.")
            }
            let floatValue = Float(value)
            guard floatValue.isFinite else {
                throw EffectPackageError.invalidPackage("Parameter \(parameter.key) cannot be represented as float32.")
            }
            packed[index] = floatValue
        }
        return packed
    }

    static func hasExtendedKernelSignature(_ source: String) -> Bool {
        let extended = #"(?s)kernel\s+void\s+flow_main\s*\(\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*read\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*0\s*\)\s*\]\]\s*,\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*write\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*1\s*\)\s*\]\]\s*,\s*array\s*<\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*read\s*>\s*,\s*8\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*2\s*\)\s*\]\]\s*,\s*array\s*<\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*read\s*>\s*,\s*33\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*10\s*\)\s*\]\]\s*,\s*constant\s+FlowEffectRenderContextV2\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*2\s*\)\s*\]\]\s*,\s*constant\s+FlowEffectParameterBufferV2\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*0\s*\)\s*\]\]\s*,\s*device\s+const\s+float2\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*1\s*\)\s*\]\]\s*,\s*uint2\s+\w+\s*\[\[\s*thread_position_in_grid\s*\]\]\s*\)"#
        return source.range(of: extended, options: .regularExpression) != nil
    }

    static func hasValidKernelSignature(
        _ source: String,
        contractVersion: Int = 1,
        requiresRenderContext: Bool = false
    ) -> Bool {
        let v1 = #"(?s)kernel\s+void\s+flow_main\s*\(\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*read\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*0\s*\)\s*\]\]\s*,\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*write\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*1\s*\)\s*\]\]\s*,\s*constant\s+float\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*0\s*\)\s*\]\]\s*,\s*uint2\s+\w+\s*\[\[\s*thread_position_in_grid\s*\]\]\s*\)"#
        let v2 = #"(?s)kernel\s+void\s+flow_main\s*\(\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*read\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*0\s*\)\s*\]\]\s*,\s*texture2d\s*<\s*half\s*,\s*access\s*::\s*write\s*>\s+\w+\s*\[\[\s*texture\s*\(\s*1\s*\)\s*\]\]\s*,\s*constant\s+FlowEffectParameterBufferV2\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*0\s*\)\s*\]\]\s*,\s*device\s+const\s+float2\s*\*\s*\w+\s*\[\[\s*buffer\s*\(\s*1\s*\)\s*\]\]\s*,\s*uint2\s+\w+\s*\[\[\s*thread_position_in_grid\s*\]\]\s*\)"#
        switch contractVersion {
        case 1: return source.range(of: v1, options: .regularExpression) != nil
        case 2:
            if requiresRenderContext { return hasExtendedKernelSignature(source) }
            return hasExtendedKernelSignature(source) || source.range(of: v2, options: .regularExpression) != nil
        default: return false
        }
    }
}

enum EffectPackageValidator {
    static let maximumManifestBytes = 64 * 1024
    static let maximumShaderBytes = 1024 * 1024
    static let maximumPreviewBytes = 4 * 1024 * 1024
    static let maximumParameters = 32

    static func decodeAndValidate(manifestData: Data, shaderSource: String) throws -> EffectPackageManifest {
        guard manifestData.count <= maximumManifestBytes else {
            throw EffectPackageError.invalidPackage("effects.json exceeds the 64 KB limit.")
        }
        let manifest: EffectPackageManifest
        do {
            manifest = try JSONDecoder().decode(EffectPackageManifest.self, from: manifestData)
        } catch {
            throw EffectPackageError.invalidPackage("effects.json is not valid metadata: \(error.localizedDescription)")
        }
        try validate(manifest: manifest, shaderSource: shaderSource)
        return manifest
    }

    static func validate(manifest: EffectPackageManifest, shaderSource: String) throws {
        guard manifest.schemaVersion == 1 else {
            throw EffectPackageError.unsupportedSchema(manifest.schemaVersion)
        }
        guard manifest.shaderContractVersion == EffectShaderABI.version || manifest.shaderContractVersion == EffectShaderABI.typedVersion else {
            throw EffectPackageError.unsupportedShaderContract(manifest.shaderContractVersion)
        }
        guard manifest.id.range(of: "^[a-z0-9]+(?:[.-][a-z0-9]+)*$", options: .regularExpression) != nil else {
            throw EffectPackageError.invalidPackage("The package ID must use lowercase letters, numbers, dots or hyphens.")
        }
        guard !manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.name.count <= 80 else {
            throw EffectPackageError.invalidPackage("The effect name must contain 1 to 80 characters.")
        }
        guard !manifest.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.category.count <= 48 else {
            throw EffectPackageError.invalidPackage("The category must contain 1 to 48 characters.")
        }
        guard !manifest.version.isEmpty, manifest.version.count <= 32,
              manifest.description.count <= 500 else {
            throw EffectPackageError.invalidPackage("Version or description exceeds its allowed length.")
        }
        guard manifest.entryPoint == "flow_main" else {
            throw EffectPackageError.invalidPackage("The Metal entry point must be flow_main.")
        }
        guard manifest.shaderFile == "shader.metal" else {
            throw EffectPackageError.invalidPackage("The shader file must be shader.metal.")
        }
        if let previewFile = manifest.previewFile, previewFile != "preview.png" {
            throw EffectPackageError.invalidPackage("The preview file must be preview.png.")
        }
        guard shaderSource.utf8.count <= maximumShaderBytes else {
            throw EffectPackageError.invalidPackage("shader.metal exceeds the 1 MB limit.")
        }
        let renderContract = manifest.rendering ?? EffectPackageRenderContract()
        let requiresRenderContext = manifest.shaderContractVersion == 2 && (
            renderContract.inputPadding > 0 ||
            renderContract.outputExpansion > 0 ||
            renderContract.requiresFullFrame == true ||
            !renderContract.temporalFrameOffsets.isEmpty ||
            !renderContract.layerInputs.isEmpty
        )
        guard EffectShaderABI.hasValidKernelSignature(
            shaderSource,
            contractVersion: manifest.shaderContractVersion,
            requiresRenderContext: requiresRenderContext
        ) else {
            throw EffectPackageError.invalidPackage("flow_main does not match shader ABI v\\(manifest.shaderContractVersion) render contract.")
        }
        guard manifest.parameters.count <= maximumParameters else {
            throw EffectPackageError.invalidPackage("An effect can define at most 32 parameters.")
        }
        if let compatibleVersions = manifest.compatibleVersions {
            guard compatibleVersions.count <= 16,
                  Set(compatibleVersions).count == compatibleVersions.count,
                  compatibleVersions.allSatisfy({ $0.count <= 32 && !$0.isEmpty && $0 != manifest.version }) else {
                throw EffectPackageError.invalidPackage("Compatible package versions are invalid.")
            }
        }
        if manifest.shaderContractVersion == 2 {
            guard let typed = manifest.typedParameters, typed.count <= EffectShaderABIV2.parameterCapacity,
                  Set(typed.map(\.key)).count == typed.count else {
                throw EffectPackageError.invalidPackage("ABI v2 requires at most 64 unique typed parameters.")
            }
            let typedByKey = Dictionary(uniqueKeysWithValues: typed.map { ($0.key, $0) })
            for parameter in typed {
                if let condition = parameter.visibleWhen {
                    guard condition.parameter != parameter.key,
                          (condition.equals != nil) != (condition.isEnabled != nil),
                          let controller = typedByKey[condition.parameter] else {
                        throw EffectPackageError.invalidPackage("Typed parameter visibility condition is invalid.")
                    }
                    if let equals = condition.equals {
                        guard controller.type == .enumeration,
                              controller.options?.contains(where: { $0.id == equals }) == true else {
                            throw EffectPackageError.invalidPackage("Visibility conditions must reference a valid enumeration option.")
                        }
                    } else if controller.type != .boolean {
                        throw EffectPackageError.invalidPackage("Boolean visibility conditions must reference a Boolean parameter.")
                    }
                }
                guard parameter.key.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil,
                      !parameter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, parameter.title.count <= 80,
                      (parameter.group?.count ?? 0) <= 80, (parameter.unit?.count ?? 0) <= 16 else {
                    throw EffectPackageError.invalidPackage("Typed parameter identity or display metadata is invalid.")
                }
                if parameter.type.isShaderValue {
                    guard let value = parameter.defaultValue, value.validated(for: parameter.type) else {
                        throw EffectPackageError.invalidPackage("Typed parameter \(parameter.key) has an invalid default.")
                    }
                } else if parameter.defaultValue != nil {
                    throw EffectPackageError.invalidPackage("Group and button controls cannot declare shader defaults.")
                }
                if let minimum = parameter.minimum, let maximum = parameter.maximum {
                    guard minimum.isFinite, maximum.isFinite, minimum < maximum, let step = parameter.step, step.isFinite, step > 0 else {
                        throw EffectPackageError.invalidPackage("Typed numeric bounds are invalid.")
                    }
                } else if parameter.minimum != nil || parameter.maximum != nil || parameter.step != nil {
                    throw EffectPackageError.invalidPackage("Typed numeric bounds must be declared together.")
                }
                if let value = parameter.defaultValue,
                   let minimum = parameter.minimum, let maximum = parameter.maximum,
                   parameter.type == .float || parameter.type == .angle || parameter.type == .integer {
                    let scalar = value.components?.first ?? value.integer.map(Double.init)
                    guard let scalar, scalar.isFinite, scalar >= minimum, scalar <= maximum else {
                        throw EffectPackageError.invalidPackage("Typed parameter \(parameter.key) default is outside its declared range.")
                    }
                }
                if parameter.type == .enumeration {
                    let options = parameter.options ?? []
                    guard !options.isEmpty, options.count <= 128,
                          Set(options.map(\.id)).count == options.count,
                          options.allSatisfy({ $0.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 80 }),
                          options.contains(where: { $0.id == parameter.defaultValue?.string }) else {
                        throw EffectPackageError.invalidPackage("Enumeration options or default are invalid.")
                    }
                }
            }
            let render = manifest.rendering ?? EffectPackageRenderContract()
            let typedLayerKeys = Set(typed.filter { $0.type == .layer }.map(\.key))
            let declaredLayerKeys = Set(render.layerInputs.map(\.key))
            guard typedLayerKeys == declaredLayerKeys else {
                throw EffectPackageError.invalidPackage("Every ABI v2 layer parameter must have exactly one matching render-contract input.")
            }
            guard (0...256).contains(render.inputPadding), (0...256).contains(render.outputExpansion),
                  render.temporalFrameOffsets.count <= 32, render.temporalFrameOffsets.allSatisfy({ (-16...16).contains($0) && $0 != 0 }),
                  Set(render.temporalFrameOffsets).count == render.temporalFrameOffsets.count,
                  render.layerInputs.count <= EffectShaderABIV2.maximumLayerInputs,
                  Set(render.layerInputs.map(\.key)).count == render.layerInputs.count,
                  render.layerInputs.allSatisfy({ $0.key.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 80 }) else {
                throw EffectPackageError.invalidPackage("ABI v2 render dependencies or region declarations exceed limits.")
            }
        }
        var keys = Set<String>()
        for parameter in manifest.parameters {
            guard parameter.key.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil,
                  keys.insert(parameter.key).inserted else {
                throw EffectPackageError.invalidPackage("Parameter keys must be unique identifiers.")
            }
            guard !parameter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  parameter.title.count <= 48,
                  parameter.minimum.isFinite,
                  parameter.maximum.isFinite,
                  parameter.defaultValue.isFinite,
                  parameter.step.isFinite,
                  parameter.minimum < parameter.maximum,
                  parameter.defaultValue >= parameter.minimum,
                  parameter.defaultValue <= parameter.maximum,
                  parameter.step > 0,
                  (parameter.unit?.count ?? 0) <= 12 else {
                throw EffectPackageError.invalidPackage("Parameter \(parameter.key) has an invalid range or default.")
            }
        }
    }
}

final class EffectPackageService {
    private static let bundledInstallLock = NSLock()
    private let fileManager: FileManager
    private let device: MTLDevice?
    private let rootDirectory: URL
    private let diagnosticsLock = NSLock()
    private var loadDiagnostics: [String] = []

    var lastLoadDiagnostics: [String] {
        diagnosticsLock.lock()
        defer { diagnosticsLock.unlock() }
        return loadDiagnostics
    }

    private func resetLoadDiagnostics() {
        diagnosticsLock.lock()
        loadDiagnostics.removeAll(keepingCapacity: true)
        diagnosticsLock.unlock()
    }

    private func recordLoadIssue(packageURL: URL, error: Error) {
        let message = "\(packageURL.lastPathComponent): \(error.localizedDescription)"
        diagnosticsLock.lock()
        loadDiagnostics.append(message)
        diagnosticsLock.unlock()
        NSLog("Flow skipped effect package %@: %@", packageURL.lastPathComponent, error.localizedDescription)
    }

    init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        device: MTLDevice? = MTLCreateSystemDefaultDevice()
    ) throws {
        self.fileManager = fileManager
        self.device = device
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            let support = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            self.rootDirectory = support.appendingPathComponent("Flow/Effects", isDirectory: true)
        }
        try fileManager.createDirectory(at: self.rootDirectory, withIntermediateDirectories: true)
    }

    func validate(at packageURL: URL) throws -> EffectPackageManifest {
        let root = packageURL.standardizedFileURL
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              root.pathExtension == "floweffect" else {
            throw EffectPackageError.invalidPackage("Expected a real .floweffect directory package.")
        }

        let allowedFiles: Set<String> = ["effects.json", "shader.metal", "preview.png"]
        let children = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .fileSizeKey], options: [])
        let names = Set(children.map(\.lastPathComponent))
        guard names.isSubset(of: allowedFiles), names.contains("effects.json"), names.contains("shader.metal") else {
            throw EffectPackageError.invalidPackage("The package must contain effects.json and shader.metal only, with optional preview.png.")
        }

        for child in children {
            let childValues = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            guard childValues.isDirectory != true, childValues.isSymbolicLink != true else {
                throw EffectPackageError.invalidPackage("Nested folders and symbolic links are not allowed.")
            }
            let expectedURL = root.appendingPathComponent(child.lastPathComponent).standardizedFileURL
            guard expectedURL.deletingLastPathComponent() == root else {
                throw EffectPackageError.invalidPackage("Package paths must remain at the package root.")
            }
            let size = childValues.fileSize ?? 0
            if child.lastPathComponent == "effects.json", size > EffectPackageValidator.maximumManifestBytes {
                throw EffectPackageError.invalidPackage("effects.json exceeds the 64 KB limit.")
            }
            if child.lastPathComponent == "shader.metal", size > EffectPackageValidator.maximumShaderBytes {
                throw EffectPackageError.invalidPackage("shader.metal exceeds the 1 MB limit.")
            }
            if child.lastPathComponent == "preview.png", size > EffectPackageValidator.maximumPreviewBytes {
                throw EffectPackageError.invalidPackage("preview.png exceeds the 4 MB limit.")
            }
        }

        let manifestURL = root.appendingPathComponent("effects.json")
        let shaderURL = root.appendingPathComponent("shader.metal")
        let manifestData = try Data(contentsOf: manifestURL, options: [.mappedIfSafe])
        let shaderData = try Data(contentsOf: shaderURL, options: [.mappedIfSafe])
        guard let shaderSource = String(data: shaderData, encoding: .utf8) else {
            throw EffectPackageError.invalidPackage("shader.metal must be UTF-8 text.")
        }
        let manifest = try EffectPackageValidator.decodeAndValidate(manifestData: manifestData, shaderSource: shaderSource)
        if let previewFile = manifest.previewFile, !names.contains(previewFile) {
            throw EffectPackageError.invalidPackage("The manifest declares a preview image that is missing from the package.")
        }
        return manifest
    }

    func compile(at packageURL: URL) throws -> CompiledEffectPackage {
        let manifest = try validate(at: packageURL)
        guard let device else { throw EffectPackageError.missingMetalDevice }
        let shaderURL = packageURL.appendingPathComponent(manifest.shaderFile)
        let source = try String(contentsOf: shaderURL, encoding: .utf8)
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: source, options: nil)
        } catch {
            throw EffectPackageError.compilationFailed(error.localizedDescription)
        }
        guard let kernel = library.makeFunction(name: manifest.entryPoint), kernel.functionType == .kernel else {
            throw EffectPackageError.compilationFailed("flow_main must be a Metal kernel function.")
        }
        let digest = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        return CompiledEffectPackage(
            manifest: manifest,
            library: library,
            kernel: kernel,
            packageURL: packageURL,
            shaderDigest: digest,
            usesExtendedRenderContext: EffectShaderABI.hasExtendedKernelSignature(source)
        )
    }

    func install(at packageURL: URL, replacingExisting: Bool = false) throws -> CompiledEffectPackage {
        let compiled = try compile(at: packageURL)
        let destination = rootDirectory.appendingPathComponent(compiled.manifest.id + ".floweffect", isDirectory: true)
        let exists = fileManager.fileExists(atPath: destination.path)
        guard !exists || replacingExisting else {
            throw EffectPackageError.packageAlreadyInstalled(compiled.manifest.id)
        }

        let staging = rootDirectory.appendingPathComponent(".install-\(UUID().uuidString).floweffect", isDirectory: true)
        let backup = rootDirectory.appendingPathComponent(".backup-\(UUID().uuidString).floweffect", isDirectory: true)
        do {
            try fileManager.copyItem(at: packageURL, to: staging)
            if exists { try fileManager.moveItem(at: destination, to: backup) }
            do {
                try fileManager.moveItem(at: staging, to: destination)
                if exists { try? fileManager.removeItem(at: backup) }
            } catch {
                if exists, fileManager.fileExists(atPath: backup.path) {
                    try? fileManager.moveItem(at: backup, to: destination)
                }
                throw error
            }
        } catch {
            try? fileManager.removeItem(at: staging)
            throw EffectPackageError.fileOperation(error.localizedDescription)
        }
        return try compile(at: destination)
    }

    func installBundledPackages(from bundledDirectory: URL? = nil) throws {
        resetLoadDiagnostics()
        Self.bundledInstallLock.lock()
        defer { Self.bundledInstallLock.unlock() }
        let directory = bundledDirectory ?? Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true)
        guard let directory, fileManager.fileExists(atPath: directory.path) else { return }

        let packageURLs = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "floweffect" }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        var installedIdentifiers = Set<String>()
        for packageURL in packageURLs {
            do {
                let manifest = try validate(at: packageURL)
                guard !installedIdentifiers.contains(manifest.id) else {
                    throw EffectPackageError.invalidPackage("Bundled packages contain duplicate ID: \(manifest.id)")
                }
                let shaderURL = packageURL.appendingPathComponent(manifest.shaderFile)
                let shaderData = try Data(contentsOf: shaderURL, options: [.mappedIfSafe])
                let bundledDigest = SHA256.hash(data: shaderData).map { String(format: "%02x", $0) }.joined()
                let bundledPreviewDigest = manifest.previewFile.flatMap { previewFile -> String? in
                    guard let data = try? Data(contentsOf: packageURL.appendingPathComponent(previewFile)) else { return nil }
                    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                }
                let destination = rootDirectory.appendingPathComponent(manifest.id + ".floweffect", isDirectory: true)
                let destinationExists = fileManager.fileExists(atPath: destination.path)
                if destinationExists,
                   let installedManifest = try? validate(at: destination),
                   let installedShader = try? Data(
                       contentsOf: destination.appendingPathComponent(installedManifest.shaderFile),
                       options: [.mappedIfSafe]
                   ) {
                    let installedDigest = SHA256.hash(data: installedShader).map { String(format: "%02x", $0) }.joined()
                    let installedPreviewDigest = installedManifest.previewFile.flatMap { previewFile -> String? in
                        guard let data = try? Data(contentsOf: destination.appendingPathComponent(previewFile)) else { return nil }
                        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    }
                    if installedManifest == manifest &&
                        installedDigest == bundledDigest &&
                        installedPreviewDigest == bundledPreviewDigest {
                        installedIdentifiers.insert(manifest.id)
                        continue
                    }
                }
                _ = try install(at: packageURL, replacingExisting: destinationExists)
                installedIdentifiers.insert(manifest.id)
            } catch {
                recordLoadIssue(packageURL: packageURL, error: error)
            }
        }
    }

    func bundledPackages(from bundledDirectory: URL? = nil) throws -> [CompiledEffectPackage] {
        let directory = bundledDirectory ?? Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true)
        guard let directory, fileManager.fileExists(atPath: directory.path) else { return [] }
        try installBundledPackages(from: directory)
        let packageURLs = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "floweffect" }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var identifiers = Set<String>()
        var compiled: [CompiledEffectPackage] = []
        for packageURL in packageURLs {
            do {
                let manifest = try validate(at: packageURL)
                guard !identifiers.contains(manifest.id) else {
                    throw EffectPackageError.invalidPackage("Bundled packages contain duplicate ID: \(manifest.id)")
                }
                let package = try compile(at: packageURL)
                identifiers.insert(manifest.id)
                compiled.append(package)
            } catch {
                recordLoadIssue(packageURL: packageURL, error: error)
            }
        }
        return compiled
    }

    func installedPackages() throws -> [CompiledEffectPackage] {
        try installBundledPackages()
        let urls = try fileManager.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [])
            .filter { $0.pathExtension == "floweffect" && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var compiled: [CompiledEffectPackage] = []
        var identifiers = Set<String>()
        for url in urls {
            do {
                let package = try compile(at: url)
                guard identifiers.insert(package.manifest.id).inserted else {
                    recordLoadIssue(
                        packageURL: url,
                        error: EffectPackageError.invalidPackage(
                            "Duplicate installed package identifier: \(package.manifest.id)"
                        )
                    )
                    continue
                }
                compiled.append(package)
            } catch {
                recordLoadIssue(packageURL: url, error: error)
            }
        }
        return compiled
    }
}
