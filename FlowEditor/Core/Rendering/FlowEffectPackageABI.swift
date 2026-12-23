import Foundation

enum FlowEffectPackageKind: String, Codable {
    case effect
    case look
}

enum FlowEffectParameterKind: String, Codable {
    case float, integer, boolean, angle, color, point, point3D
    case enumeration, path, layer, group, button
    case gradientCurve, lut, qualifier, channelSelector
}

enum FlowEffectCurveInterpolation: String, Codable {
    case linear
    case smooth
}

struct FlowEffectRenderPass: Codable, Equatable, Identifiable {
    let id: String
    let entryPoint: String
    let scale: Double
    let target: String?

    init(id: String, entryPoint: String, scale: Double, target: String? = nil) {
        self.id = id
        self.entryPoint = entryPoint
        self.scale = scale
        self.target = target
    }

    var isFullResolution: Bool { scale == 1 }
}

struct FlowEffectTemporalContract: Codable, Equatable {
    static let maximumArrayDepth = 64

    let maximumFrames: Int
    let frameOffsets: [Int]?

    func validate() throws {
        guard (0...Self.maximumArrayDepth).contains(maximumFrames) else {
            throw EffectPackageError.invalidPackage("Temporal array depth must be between 0 and 64.")
        }
        if let frameOffsets {
            guard frameOffsets.count <= maximumFrames,
                  frameOffsets.allSatisfy({ $0 != 0 && $0 != Int.min && abs($0) <= maximumFrames }),
                  frameOffsets == frameOffsets.sorted(),
                  Set(frameOffsets).count == frameOffsets.count else {
                throw EffectPackageError.invalidPackage("Temporal offsets must be unique, non-zero and within the declared array depth.")
            }
        }
    }

}

struct FlowEffectCurvePoint: Codable, Equatable {
    let position: Double
    let value: Double
}

struct FlowEffectParameterValue: Codable, Equatable {
    let type: FlowEffectParameterKind
    var components: [Double]? = nil
    var integer: Int? = nil
    var boolean: Bool? = nil
    var string: String? = nil
    var points: [[Double]]? = nil

    static func float(_ value: Double) -> Self { .init(type: .float, components: [value]) }
    static func integer(_ value: Int) -> Self { .init(type: .integer, integer: value) }
    static func boolean(_ value: Bool) -> Self { .init(type: .boolean, boolean: value) }
    static func angle(_ value: Double) -> Self { .init(type: .angle, components: [value]) }
    static func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> Self {
        .init(type: .color, components: [red, green, blue, alpha])
    }
    static func point(_ x: Double, _ y: Double) -> Self { .init(type: .point, components: [x, y]) }
    static func point3D(_ x: Double, _ y: Double, _ z: Double) -> Self { .init(type: .point3D, components: [x, y, z]) }
    static func enumeration(_ value: String) -> Self { .init(type: .enumeration, string: value) }
    static func path(_ points: [[Double]]) -> Self { .init(type: .path, points: points) }
    static func layer(_ id: String?) -> Self { .init(type: .layer, string: id) }
    static func gradientCurve(_ points: [[Double]]) -> Self { .init(type: .gradientCurve, points: points) }
    static func lut(_ path: String) -> Self { .init(type: .lut, string: path) }
    static func qualifier(_ components: [Double]) -> Self { .init(type: .qualifier, components: components) }
    static func channelSelector(_ channel: String) -> Self { .init(type: .channelSelector, string: channel) }

    func validated(for expected: FlowEffectParameterKind) -> Bool {
        guard type == expected else { return false }
        switch expected {
        case .float, .angle:
            return components?.count == 1 && components?.allSatisfy(\.isFinite) == true
        case .integer:
            return integer != nil
        case .boolean:
            return boolean != nil
        case .color, .qualifier:
            return components?.count == 4 && components?.allSatisfy(\.isFinite) == true
        case .point:
            return components?.count == 2 && components?.allSatisfy(\.isFinite) == true
        case .point3D:
            return components?.count == 3 && components?.allSatisfy(\.isFinite) == true
        case .enumeration:
            return string?.isEmpty == false
        case .path, .gradientCurve:
            guard let points, (2...256).contains(points.count),
                  points.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isFinite) && (0...1).contains($0[0]) }),
                  zip(points, points.dropFirst()).allSatisfy({ $0.0[0] < $0.1[0] }) else { return false }
            if expected == .path {
                return points.allSatisfy { (0...1).contains($0[1]) }
            }
            return true
        case .layer:
            return string != nil
        case .lut:
            return string?.isEmpty == false
        case .channelSelector:
            return ["rgba", "luminance", "red", "green", "blue", "alpha"].contains(string ?? "")
        case .group, .button:
            return false
        }
    }
}

struct FlowEffectLookTool: Codable, Equatable, Identifiable {
    let id: String
    let packageID: String
    let enabled: Bool
    let parameters: [String: FlowEffectParameterValue]
}

struct FlowEffectParameterVisibilityCondition: Codable, Equatable {
    let parameter: String
    let equals: String?
    let isEnabled: Bool?
}

struct FlowEffectParameterDefinition: Codable, Equatable, Identifiable {
    let key: String
    let title: String
    let type: FlowEffectParameterKind
    let defaultValue: FlowEffectParameterValue?
    let minimum: Double?
    let maximum: Double?
    let step: Double?
    let unit: String?
    let animatable: Bool?
    let interpolation: TimelineInterpolation?
    let options: [EffectPackageOption]?
    let children: [FlowEffectParameterDefinition]?
    let collapsedByDefault: Bool?
    let enableToggle: Bool?
    let curveInterpolation: FlowEffectCurveInterpolation?
    let lutFile: String?
    let group: String?
    let visibleWhen: FlowEffectParameterVisibilityCondition?

    var id: String { key }
    var isContainer: Bool { type == .group }

    init(
        key: String,
        title: String,
        type: FlowEffectParameterKind,
        defaultValue: FlowEffectParameterValue?,
        minimum: Double?,
        maximum: Double?,
        step: Double?,
        unit: String?,
        animatable: Bool?,
        interpolation: TimelineInterpolation?,
        options: [EffectPackageOption]?,
        children: [FlowEffectParameterDefinition]?,
        collapsedByDefault: Bool?,
        enableToggle: Bool?,
        curveInterpolation: FlowEffectCurveInterpolation?,
        lutFile: String?,
        group: String? = nil,
        visibleWhen: FlowEffectParameterVisibilityCondition? = nil
    ) {
        self.key = key
        self.title = title
        self.type = type
        self.defaultValue = defaultValue
        self.minimum = minimum
        self.maximum = maximum
        self.step = step
        self.unit = unit
        self.animatable = animatable
        self.interpolation = interpolation
        self.options = options
        self.children = children
        self.collapsedByDefault = collapsedByDefault
        self.enableToggle = enableToggle
        self.curveInterpolation = curveInterpolation
        self.lutFile = lutFile
        self.group = group
        self.visibleWhen = visibleWhen
    }

    func validate(depth: Int = 0, seenKeys: inout Set<String>) throws {
        guard depth <= 8,
              key.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil,
              seenKeys.insert(key).inserted,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 80,
              group == nil || (!group!.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && group!.count <= 80),
              visibleWhen == nil || (
                  visibleWhen!.parameter.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil
                  && ((visibleWhen!.equals == nil) != (visibleWhen!.isEnabled == nil))
              ) else {
            throw EffectPackageError.invalidPackage("Effect parameter identity, nesting depth or title is invalid.")
        }

        if type == .button {
            guard defaultValue == nil, children == nil, minimum == nil, maximum == nil, step == nil,
                  unit == nil, animatable != true, interpolation == nil, options == nil,
                  collapsedByDefault == nil, enableToggle == nil, curveInterpolation == nil, lutFile == nil else {
                throw EffectPackageError.invalidPackage("A button is an action control and cannot declare a shader value or child parameters.")
            }
            return
        }

        if type == .group {
            guard defaultValue == nil, let children, !children.isEmpty, children.count <= 128,
                  minimum == nil, maximum == nil, step == nil, unit == nil, animatable == nil,
                  interpolation == nil, options == nil, curveInterpolation == nil, lutFile == nil else {
                throw EffectPackageError.invalidPackage("A group must contain 1 to 128 child parameter definitions and no shader value.")
            }
            for child in children {
                try child.validate(depth: depth + 1, seenKeys: &seenKeys)
            }
            return
        }

        guard children == nil, let defaultValue else {
            throw EffectPackageError.invalidPackage("Non-group parameters cannot contain children and require a typed default.")
        }
        if let minimum, let maximum {
            guard minimum.isFinite, maximum.isFinite, minimum < maximum,
                  let step, step.isFinite, step > 0 else {
                throw EffectPackageError.invalidPackage("Parameter numeric bounds are invalid.")
            }
        } else if minimum != nil || maximum != nil || step != nil {
            throw EffectPackageError.invalidPackage("Parameter numeric bounds must be declared together.")
        }

        if let minimum, let maximum {
            guard [.float, .integer, .angle, .point, .point3D, .color].contains(type) else { throw invalidValue() }
            let values: [Double]?
            switch type {
            case .float, .angle, .point, .point3D, .color:
                values = defaultValue.components
            case .integer:
                values = defaultValue.integer.map { [Double($0)] }
            default:
                values = nil
            }
            if let values {
                guard !values.isEmpty,
                      values.allSatisfy({ $0.isFinite && $0 >= minimum && $0 <= maximum }) else {
                    throw invalidValue()
                }
            }
        }

        switch type {
        case .float:
            guard defaultValue.validated(for: .float) else { throw invalidValue() }
        case .integer:
            guard defaultValue.validated(for: .integer) else { throw invalidValue() }
        case .boolean:
            guard defaultValue.validated(for: .boolean) else { throw invalidValue() }
        case .angle:
            guard defaultValue.validated(for: .angle) else { throw invalidValue() }
        case .color:
            guard defaultValue.validated(for: .color) else { throw invalidValue() }
        case .point:
            guard defaultValue.validated(for: .point) else { throw invalidValue() }
        case .point3D:
            guard defaultValue.validated(for: .point3D) else { throw invalidValue() }
        case .enumeration:
            let declaredOptions = options ?? []
            guard defaultValue.validated(for: .enumeration), !declaredOptions.isEmpty,
                  declaredOptions.count <= 128,
                  Set(declaredOptions.map(\.id)).count == declaredOptions.count,
                  declaredOptions.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 64 && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 80 }),
                  declaredOptions.contains(where: { $0.id == defaultValue.string }) else { throw invalidValue() }
        case .path:
            guard defaultValue.validated(for: .path) else { throw invalidValue() }
        case .layer:
            guard defaultValue.validated(for: .layer) else { throw invalidValue() }
        case .gradientCurve:
            guard defaultValue.validated(for: .gradientCurve), curveInterpolation != nil else { throw invalidValue() }
        case .lut:
            guard let lutFile, Self.isSafeRelativeResourcePath(lutFile),
                  lutFile.lowercased().hasSuffix(".cube"),
                  defaultValue.validated(for: .lut), defaultValue.string == lutFile else { throw invalidValue() }
        case .qualifier:
            guard defaultValue.validated(for: .qualifier) else { throw invalidValue() }
        case .channelSelector:
            guard defaultValue.validated(for: .channelSelector) else { throw invalidValue() }
        case .group, .button:
            throw invalidValue()
        }
    }

    private func invalidValue() -> EffectPackageError {
        .invalidPackage("Parameter \(key) has a value that does not match its declared type.")
    }

    private static func isSafeRelativeResourcePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") &&
        !path.split(separator: "/").contains("..") &&
        path.utf8.count <= 240
    }
}

struct FlowEffectLayerInput: Codable, Equatable, Identifiable {
    let key: String
    let title: String
    let required: Bool
    var id: String { key }
}

struct FlowEffectPackageManifest: Codable, Equatable {
    static let schemaVersion = 1
    static let shaderContractVersion = 1
    static let maximumPasses = 16

    let schemaVersion: Int
    let shaderContractVersion: Int
    let packageKind: FlowEffectPackageKind
    let id: String
    let name: String
    let category: String
    let version: String
    let description: String
    let shaderFile: String?
    let previewFile: String?
    let passes: [FlowEffectRenderPass]
    let temporal: FlowEffectTemporalContract?
    let parameters: [FlowEffectParameterDefinition]
    let lookTools: [FlowEffectLookTool]?
    let inputPadding: Int?
    let outputExpansion: Int?
    let requiresFullFrame: Bool?
    let layerInputs: [FlowEffectLayerInput]?

    init(
        schemaVersion: Int,
        shaderContractVersion: Int,
        packageKind: FlowEffectPackageKind,
        id: String,
        name: String,
        category: String,
        version: String,
        description: String,
        shaderFile: String?,
        previewFile: String?,
        passes: [FlowEffectRenderPass],
        temporal: FlowEffectTemporalContract?,
        parameters: [FlowEffectParameterDefinition],
        lookTools: [FlowEffectLookTool]?,
        inputPadding: Int? = nil,
        outputExpansion: Int? = nil,
        requiresFullFrame: Bool? = nil,
        layerInputs: [FlowEffectLayerInput]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.shaderContractVersion = shaderContractVersion
        self.packageKind = packageKind
        self.id = id
        self.name = name
        self.category = category
        self.version = version
        self.description = description
        self.shaderFile = shaderFile
        self.previewFile = previewFile
        self.passes = passes
        self.temporal = temporal
        self.parameters = parameters
        self.lookTools = lookTools
        self.inputPadding = inputPadding
        self.outputExpansion = outputExpansion
        self.requiresFullFrame = requiresFullFrame
        self.layerInputs = layerInputs
    }

    func validate() throws {
        guard schemaVersion == Self.schemaVersion else {
            throw EffectPackageError.unsupportedSchema(schemaVersion)
        }
        guard shaderContractVersion == Self.shaderContractVersion else {
            throw EffectPackageError.unsupportedShaderContract(shaderContractVersion)
        }
        guard id.range(of: "^[a-z0-9]+(?:[.-][a-z0-9]+)*$", options: .regularExpression) != nil,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 80,
              !category.isEmpty, category.count <= 48,
              !version.isEmpty, version.count <= 32, description.count <= 500 else {
            throw EffectPackageError.invalidPackage("Package identity or resource metadata is invalid.")
        }
        guard (inputPadding ?? 0) >= 0, (inputPadding ?? 0) <= 4096,
              (outputExpansion ?? 0) >= 0, (outputExpansion ?? 0) <= 4096,
              (layerInputs ?? []).count <= 8,
              Set((layerInputs ?? []).map(\.key)).count == (layerInputs ?? []).count,
              (layerInputs ?? []).allSatisfy({
                  $0.key.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil &&
                  !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 80
              }) else {
            throw EffectPackageError.invalidPackage("Render bounds or layer input declarations are invalid.")
        }
        try temporal?.validate()
        let flattenedParameters = Self.flatten(parameters)
        let declaredKeys = Set(flattenedParameters.map(\.key))
        guard flattenedParameters.filter({ $0.type == .lut }).count <= FlowEffectLUTBinding.maximumResources,
              flattenedParameters.allSatisfy({ parameter in
                  parameter.visibleWhen.map { declaredKeys.contains($0.parameter) } ?? true
              }) else {
            throw EffectPackageError.invalidPackage("LUT resource count or parameter visibility references are invalid.")
        }
        let declaredLayerKeys = Set((layerInputs ?? []).map(\.key))
        let parameterLayerKeys = Set(Self.flatten(parameters).filter { $0.type == .layer }.map(\.key))
        guard declaredLayerKeys == parameterLayerKeys else {
            throw EffectPackageError.invalidPackage("Every layer parameter must have exactly one matching layer input declaration.")
        }
        switch packageKind {
        case .effect:
            guard shaderFile == "shader.metal", !passes.isEmpty, passes.count <= Self.maximumPasses,
                  lookTools == nil || lookTools?.isEmpty == true else {
                throw EffectPackageError.invalidPackage("Effect packages require shader.metal, 1 to 16 render passes, and no Look tool chain.")
            }
            guard Set(passes.map(\.id)).count == passes.count,
                  passes.allSatisfy({
                      $0.id.range(of: "^[a-z][a-z0-9-]{0,31}$", options: .regularExpression) != nil &&
                      $0.entryPoint.range(of: "^[A-Za-z_][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil &&
                      $0.scale.isFinite && (0.0625...1).contains($0.scale)
                  }) else {
                throw EffectPackageError.invalidPackage("Render passes must be unique, ordered, named kernels with scales from 1/16 to 1.")
            }
            var intermediateTargets = Set<String>()
            for (index, pass) in passes.enumerated() {
                if index == passes.count - 1 {
                    guard pass.target == nil else {
                        throw EffectPackageError.invalidPackage("The final render pass must write directly to the requested output.")
                    }
                } else {
                    guard let target = pass.target,
                          target.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil,
                          intermediateTargets.insert(target).inserted else {
                        throw EffectPackageError.invalidPackage("Every non-final render pass must declare a unique intermediate target.")
                    }
                }
            }
        case .look:
            guard shaderFile == nil, passes.isEmpty,
                  let lookTools, !lookTools.isEmpty, lookTools.count <= 64,
                  Set(lookTools.map(\.id)).count == lookTools.count,
                  lookTools.allSatisfy({
                      $0.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil &&
                      $0.packageID.range(of: "^[a-z0-9]+(?:[.-][a-z0-9]+)*$", options: .regularExpression) != nil &&
                      $0.parameters.count <= 128 &&
                      $0.parameters.keys.allSatisfy({ $0.range(of: "^[A-Za-z][A-Za-z0-9_]{0,63}$", options: .regularExpression) != nil })
                  }) else {
                throw EffectPackageError.invalidPackage("Look packages require an ordered chain of 1 to 64 valid effect tool instances and no shader.")
            }
        }
        var keys = Set<String>()
        for parameter in parameters {
            try parameter.validate(seenKeys: &keys)
        }
    }

    private static func flatten(_ definitions: [FlowEffectParameterDefinition]) -> [FlowEffectParameterDefinition] {
        definitions.flatMap { $0.type == .group ? flatten($0.children ?? []) : [$0] }
    }
}
