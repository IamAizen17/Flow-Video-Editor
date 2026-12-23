import Foundation

enum FlowEffectParameterValueBridge {
    static func evaluatedValues(
        for reference: TimelinePackageEffect,
        manifest: FlowEffectPackageManifest,
        atFrame frame: Int,
        compiledEvaluatorProvider: ((String, [Double], Bool) -> TimelineGraphEngine.Evaluator)? = nil
    ) -> [String: FlowEffectParameterValue] {
        let definitions = FlowEffectParameterPacker.flatten(manifest.parameters)
        let legacyDefinitions = definitions.compactMap { definition -> EffectPackageTypedParameter? in
            guard definition.type != .group,
                  definition.type != .button,
                  let type = FlowEffectParameterPacker.legacyType(definition.type),
                  let defaultValue = definition.defaultValue,
                  let legacyDefault = FlowEffectParameterPacker.legacyValue(defaultValue, as: type) else {
                return nil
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
                group: definition.group,
                options: options.isEmpty ? nil : options
            )
        }

        var baseValues = reference.typedParameters ?? [:]
        for definition in definitions where baseValues[definition.key] == nil {
            guard let scalar = reference.parameters[definition.key] else { continue }
            switch definition.type {
            case .float: baseValues[definition.key] = .float(scalar)
            case .angle: baseValues[definition.key] = .angle(scalar)
            case .integer: baseValues[definition.key] = .integer(Int(scalar.rounded()))
            case .boolean: baseValues[definition.key] = .boolean(scalar >= 0.5)
            default: break
            }
        }

        let evaluated = EffectShaderABIV2.evaluatedValues(
            definitions: legacyDefinitions,
            baseValues: baseValues,
            keyframes: reference.keyframes ?? [],
            atFrame: frame,
            compiledEvaluatorProvider: compiledEvaluatorProvider
        )
        var result: [String: FlowEffectParameterValue] = [:]
        for definition in definitions {
            if let value = evaluated[definition.key],
               let converted = FlowEffectLegacyMigrator.convert(value, to: definition.type) {
                result[definition.key] = converted
            } else if let defaultValue = definition.defaultValue {
                result[definition.key] = defaultValue
            }
        }
        return result
    }

    static func normalizedPackageID(_ packageID: String) -> String {
        packageID.replacingOccurrences(of: "com.flow.", with: "com.flow.")
    }
}
