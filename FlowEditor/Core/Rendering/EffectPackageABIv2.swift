import CoreGraphics
import Foundation
import simd

enum EffectPackageParameterType: String, Codable, CaseIterable {
    case float, integer, boolean, angle, color, point, point3D, enumeration, path, layer, group, button
    var isShaderValue: Bool { self != .group && self != .button }
}
struct EffectPackageOption: Codable, Equatable, Identifiable { let id: String; let title: String }
struct EffectParameterValue: Codable, Equatable {
    let type: EffectPackageParameterType
    var components: [Double]?
    var integer: Int?
    var boolean: Bool?
    var string: String?
    var points: [[Double]]?
    static func float(_ v: Double) -> Self { .init(type: .float, components: [v]) }
    static func angle(_ v: Double) -> Self { .init(type: .angle, components: [v]) }
    static func integer(_ v: Int) -> Self { .init(type: .integer, integer: v) }
    static func boolean(_ v: Bool) -> Self { .init(type: .boolean, boolean: v) }
    static func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Self { .init(type: .color, components: [r,g,b,a]) }
    static func point(_ x: Double, _ y: Double) -> Self { .init(type: .point, components: [x,y]) }
    static func point3D(_ x: Double, _ y: Double, _ z: Double) -> Self { .init(type: .point3D, components: [x,y,z]) }
    static func enumeration(_ id: String) -> Self { .init(type: .enumeration, string: id) }
    static func path(_ points: [[Double]]) -> Self { .init(type: .path, points: points) }
    static func layer(_ id: String?) -> Self { .init(type: .layer, string: id) }
    func validated(for expected: EffectPackageParameterType) -> Bool {
        guard type == expected else { return false }
        switch type {
        case .float, .angle: return components?.count == 1 && components!.allSatisfy(\.isFinite)
        case .integer: return integer != nil
        case .boolean: return boolean != nil
        case .color: return components?.count == 4 && components!.allSatisfy(\.isFinite)
        case .point: return components?.count == 2 && components!.allSatisfy(\.isFinite)
        case .point3D: return components?.count == 3 && components!.allSatisfy(\.isFinite)
        case .enumeration: return string?.isEmpty == false
        case .path:
            guard let points, points.count <= 256,
                  points.allSatisfy({
                      $0.count == 2
                          && $0.allSatisfy(\.isFinite)
                          && (0.0...1.0).contains($0[0])
                          && (0.0...1.0).contains($0[1])
                  }) else { return false }
            return zip(points, points.dropFirst()).allSatisfy { pair in
                pair.0[0] < pair.1[0]
            }
        case .layer: return true
        case .group, .button: return false
        }
    }
}
struct EffectPackageParameterVisibilityCondition: Codable, Equatable {
    let parameter: String
    let equals: String?
    let isEnabled: Bool?
}

struct EffectPackageTypedParameter: Codable, Equatable, Identifiable {
    let key: String
    let title: String
    let type: EffectPackageParameterType
    let defaultValue: EffectParameterValue?
    let minimum: Double?
    let maximum: Double?
    let step: Double?
    let unit: String?
    let animatable: Bool?
    let interpolation: TimelineInterpolation?
    let group: String?
    let options: [EffectPackageOption]?
    let visibleWhen: EffectPackageParameterVisibilityCondition?

    var id: String { key }
    var supportsAnimation: Bool { animatable ?? true }

    init(
        key: String,
        title: String,
        type: EffectPackageParameterType,
        defaultValue: EffectParameterValue?,
        minimum: Double?,
        maximum: Double?,
        step: Double?,
        unit: String?,
        animatable: Bool?,
        interpolation: TimelineInterpolation?,
        group: String?,
        options: [EffectPackageOption]?,
        visibleWhen: EffectPackageParameterVisibilityCondition? = nil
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
        self.group = group
        self.options = options
        self.visibleWhen = visibleWhen
    }
}
struct EffectPackageLayerInput: Codable, Equatable, Identifiable {
    let key: String
    let title: String
    let required: Bool
    var id: String { key }
}
struct EffectPackageRenderContract: Codable, Equatable {
    let inputPadding: Int
    let outputExpansion: Int
    let temporalFrameOffsets: [Int]
    let layerInputs: [EffectPackageLayerInput]
    let requiresFullFrame: Bool?
    init(
        inputPadding: Int = 0,
        outputExpansion: Int = 0,
        temporalFrameOffsets: [Int] = [],
        layerInputs: [EffectPackageLayerInput] = [],
        requiresFullFrame: Bool = false
    ) {
        self.inputPadding = inputPadding
        self.outputExpansion = outputExpansion
        self.temporalFrameOffsets = temporalFrameOffsets
        self.layerInputs = layerInputs
        self.requiresFullFrame = requiresFullFrame
    }
}
struct EffectParameterBufferHeaderV2 {
    var magic: UInt32 = 0x41455448
    var version: UInt32 = 2
    var recordCount: UInt32
    var pathPointCount: UInt32
}
struct EffectParameterRecordV2 {
    var keyHash: UInt32
    var typeTag: UInt32
    var flags: UInt32
    var payloadOffset: UInt32
    var value: SIMD4<Float>
}
struct EffectParameterBufferPayloadV2 { let records: Data; let pathPoints: Data }

enum EffectPackageExecutionContextV2 {
    static let temporalOffsetCapacity = 36

    static func pack(_ plan: EffectPackageRenderPlan, layerInputCount: Int) throws -> Data {
        func vector(_ rect: CGRect) throws -> SIMD4<Int32> {
            let values = [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
            guard values.allSatisfy({
                $0.isFinite && $0 >= Double(Int32.min) && $0 <= Double(Int32.max)
            }) else {
                throw EffectPackageError.invalidPackage("Render bounds exceed the ABI v2 coordinate range.")
            }
            return SIMD4<Int32>(
                Int32(values[0].rounded(.towardZero)),
                Int32(values[1].rounded(.towardZero)),
                Int32(values[2].rounded(.towardZero)),
                Int32(values[3].rounded(.towardZero))
            )
        }

        guard layerInputCount >= 0, layerInputCount <= EffectShaderABIV2.maximumLayerInputs,
              plan.temporalFrames.count <= temporalOffsetCapacity else {
            throw EffectPackageError.invalidPackage("Render dependencies exceed ABI v2 execution-context limits.")
        }

        var data = Data()
        var inputRegion = try vector(plan.inputRegion)
        var outputRegion = try vector(plan.outputBounds)
        var sourceExtent = try vector(plan.sourceExtent)
        var counts = SIMD4<UInt32>(
            UInt32(plan.temporalFrames.count),
            UInt32(layerInputCount),
            0,
            0
        )
        withUnsafeBytes(of: &inputRegion) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &outputRegion) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &sourceExtent) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &counts) { data.append(contentsOf: $0) }

        let offsets = plan.temporalFrames.map { Int32($0.offset) }
        for chunkStart in stride(from: 0, to: temporalOffsetCapacity, by: 4) {
            let chunk = (0..<4).map { index -> Int32 in
                let offsetIndex = chunkStart + index
                return offsetIndex < offsets.count ? offsets[offsetIndex] : 0
            }
            var vector = SIMD4<Int32>(chunk[0], chunk[1], chunk[2], chunk[3])
            withUnsafeBytes(of: &vector) { data.append(contentsOf: $0) }
        }
        return data
    }
}

enum EffectShaderABIV2 {
    static let parameterCapacity = 64
    static let maximumPathPoints = 256
    static let maximumLayerInputs = 8
    static let maximumTemporalOffset = 16
    static func pack(
        definitions: [EffectPackageTypedParameter],
        overrides: [String: EffectParameterValue],
        layerInputIndices: [String: Int] = [:]
    ) throws -> EffectParameterBufferPayloadV2 {
        let shaderDefinitions = definitions.filter { $0.type.isShaderValue }
        guard shaderDefinitions.count <= parameterCapacity, Set(definitions.map(\.key)).count == definitions.count,
              Set(overrides.keys).isSubset(of: Set(definitions.map(\.key))) else {
            throw EffectPackageError.invalidPackage("ABI v2 contains too many, duplicate or undeclared typed parameters.")
        }
        var records = [EffectParameterRecordV2](), points = [SIMD2<Float>](), hashes = Set<UInt32>()
        for definition in shaderDefinitions {
            guard let value = overrides[definition.key] ?? definition.defaultValue, value.validated(for: definition.type) else {
                throw EffectPackageError.invalidPackage("Typed parameter \(definition.key) has a missing or mismatched value.")
            }
            if let minimum = definition.minimum, let maximum = definition.maximum {
                let scalar: Double?
                switch definition.type {
                case .float, .angle: scalar = value.components?.first
                case .integer: scalar = value.integer.map(Double.init)
                default: scalar = nil
                }
                if let scalar {
                    guard scalar.isFinite, scalar >= minimum, scalar <= maximum else {
                        throw EffectPackageError.invalidPackage("Typed parameter \(definition.key) is outside its declared range.")
                    }
                }
            }
            let hash = stableHash(definition.key)
            guard hashes.insert(hash).inserted else { throw EffectPackageError.invalidPackage("ABI v2 parameter keys collide after hashing.") }
            var payload = SIMD4<Float>(repeating: 0), offset: UInt32 = 0, tag: UInt32
            switch definition.type {
            case .float, .angle, .color, .point, .point3D:
                for (i, component) in (value.components ?? []).enumerated() {
                    let number = Float(component)
                    guard number.isFinite else { throw EffectPackageError.invalidPackage("Typed parameter exceeds float32 range.") }
                    payload[i] = number
                }
                tag = definition.type == .float ? 1 : definition.type == .angle ? 4 : definition.type == .color ? 5 : definition.type == .point ? 6 : 7
            case .integer:
                payload.x = Float(value.integer ?? 0)
                guard payload.x.isFinite else { throw EffectPackageError.invalidPackage("Integer parameter exceeds float32 range.") }
                tag = 2
            case .boolean: payload.x = value.boolean == true ? 1 : 0; tag = 3
            case .enumeration:
                guard let i = definition.options?.firstIndex(where: { $0.id == value.string }) else { throw EffectPackageError.invalidPackage("Enumeration parameter has an unknown option.") }
                payload.x = Float(i); tag = 8
            case .path:
                let path = value.points ?? []
                guard points.count + path.count <= maximumPathPoints else { throw EffectPackageError.invalidPackage("An effect instance may contain at most 256 path points.") }
                offset = UInt32(points.count)
                for point in path {
                    let x = Float(point[0]), y = Float(point[1])
                    guard x.isFinite, y.isFinite else { throw EffectPackageError.invalidPackage("Path point exceeds float32 range.") }
                    points.append(SIMD2<Float>(x,y))
                }
                payload.x = Float(path.count); tag = 9
            case .layer:
                let reference = value.string ?? ""
                if reference.isEmpty {
                    payload.x = -1
                } else {
                    guard let index = layerInputIndices[definition.key],
                          index >= 0, index < maximumLayerInputs else {
                        throw EffectPackageError.invalidPackage("Layer parameter \(definition.key) has no resolved ABI v2 texture binding.")
                    }
                    payload.x = Float(index)
                }
                tag = 10
            case .group, .button: continue
            }
            records.append(.init(keyHash: hash, typeTag: tag, flags: definition.supportsAnimation ? 1 : 0, payloadOffset: offset, value: payload))
        }
        var header = EffectParameterBufferHeaderV2(recordCount: UInt32(records.count), pathPointCount: UInt32(points.count))
        var recordData = Data()
        withUnsafeBytes(of: &header) { recordData.append(contentsOf: $0) }
        for record in records { var v = record; withUnsafeBytes(of: &v) { recordData.append(contentsOf: $0) } }
        var pathData = Data()
        for point in points { var v = point; withUnsafeBytes(of: &v) { pathData.append(contentsOf: $0) } }
        if pathData.isEmpty { var zero = SIMD2<Float>(repeating: 0); withUnsafeBytes(of: &zero) { pathData.append(contentsOf: $0) } }
        return .init(records: recordData, pathPoints: pathData)
    }
    static func evaluatedValues(
        definitions: [EffectPackageTypedParameter],
        baseValues: [String: EffectParameterValue],
        keyframes: [TimelineKeyframe],
        atFrame frame: Int,
        compiledEvaluatorProvider: ((String, [Double], Bool) -> TimelineGraphEngine.Evaluator)? = nil
    ) -> [String: EffectParameterValue] {
        guard !keyframes.isEmpty else { return baseValues }
        var result = baseValues
        for definition in definitions where definition.supportsAnimation && definition.type.isShaderValue {
            guard let base = baseValues[definition.key] ?? definition.defaultValue else { continue }
            let fallback: [Double]
            switch definition.type {
            case .float, .angle, .color, .point, .point3D:
                fallback = base.components ?? []
            case .integer:
                fallback = [Double(base.integer ?? 0)]
            case .boolean:
                fallback = [base.boolean == true ? 1 : 0]
            case .enumeration:
                guard let index = definition.options?.firstIndex(where: { $0.id == base.string }) else { continue }
                fallback = [Double(index)]
            case .path:
                fallback = (base.points ?? []).flatMap { $0 }
            case .layer, .group, .button:
                continue
            }
            guard !fallback.isEmpty else { continue }
            let discrete = definition.type == .boolean || definition.type == .enumeration
            let evaluator = compiledEvaluatorProvider?(
                definition.key,
                fallback,
                discrete
            ) ?? TimelineGraphEngine.makeEvaluator(
                keyframes: discrete
                    ? keyframes.map {
                        $0.property == definition.key
                            ? TimelineKeyframe(frame: $0.frame, property: $0.property, values: $0.values, interpolation: .hold)
                            : $0
                    }
                    : keyframes,
                property: definition.key,
                fallback: fallback
            )
            guard !evaluator.isEmpty else { continue }
            var values = evaluator.value(at: Double(max(frame, 0)))
            guard values.count == fallback.count, values.allSatisfy(\.isFinite) else { continue }
            if let minimum = definition.minimum, let maximum = definition.maximum,
               definition.type == .float || definition.type == .angle || definition.type == .integer {
                values[0] = min(max(values[0], minimum), maximum)
            }
            switch definition.type {
            case .float: result[definition.key] = .float(values[0])
            case .angle: result[definition.key] = .angle(values[0])
            case .integer:
                let bounded = min(max(values[0].rounded(), -2_147_483_648), 2_147_483_647)
                result[definition.key] = .integer(Int(bounded))
            case .boolean: result[definition.key] = .boolean(values[0] >= 0.5)
            case .enumeration:
                let options = definition.options ?? []
                guard !options.isEmpty else { continue }
                let index = min(max(Int(values[0].rounded()), 0), options.count - 1)
                result[definition.key] = .enumeration(options[index].id)
            case .color: result[definition.key] = .init(type: .color, components: values)
            case .point: result[definition.key] = .init(type: .point, components: values)
            case .point3D: result[definition.key] = .init(type: .point3D, components: values)
            case .path:
                guard values.count.isMultiple(of: 2) else { continue }
                let points = stride(from: 0, to: values.count, by: 2).map { [values[$0], values[$0 + 1]] }
                result[definition.key] = .path(points)
            case .layer, .group, .button: break
            }
        }
        return result
    }

    static func stableHash(_ value: String) -> UInt32 {
        value.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
    }
}
