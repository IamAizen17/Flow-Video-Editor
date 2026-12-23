import AVFoundation
import Foundation

enum TimelineAudioEffectGraph {
    /// Connects one audio-bearing layer's source node through its ordered effect packages.
    /// The caller owns and attaches the source node before invoking this method.
    @discardableResult
    static func connectLayer(
        source: AVAudioNode,
        effects: [AudioEffectPackage],
        engine: AVAudioEngine,
        format: AVAudioFormat? = nil
    ) -> [AVAudioNode] {
        var previous: AVAudioNode = source
        var attached: [AVAudioNode] = []
        let sampleRate = format?.sampleRate ?? engine.mainMixerNode.outputFormat(forBus: 0).sampleRate

        for package in effects where package.isEnabled {
            guard let unit = makeUnit(for: package, sampleRate: sampleRate) else { continue }
            engine.attach(unit)
            engine.connect(previous, to: unit, format: format)
            previous = unit
            attached.append(unit)
        }

        engine.connect(previous, to: engine.mainMixerNode, format: format)
        return attached
    }

    static func makeUnit(for package: AudioEffectPackage, sampleRate: Double) -> AVAudioUnit? {
        switch package.kind {
        case .parametricEQ:
            let equalizer = AVAudioUnitEQ(numberOfBands: 3)
            let nyquist = Float(max(sampleRate / 2, 20))
            for index in 0..<3 {
                let band = equalizer.bands[index]
                let prefix = "band\(index + 1)"
                let enabled = package.parameters["\(prefix)Enabled"] ?? 1
                band.bypass = enabled < 0.5
                band.filterType = .parametric
                band.frequency = clampedFloat(
                    package.parameters["\(prefix)Frequency"] ?? [120, 1_000, 8_000][index],
                    lower: 20,
                    upper: nyquist
                )
                band.bandwidth = clampedFloat(
                    package.parameters["\(prefix)Bandwidth"] ?? 1,
                    lower: 0.05,
                    upper: 5
                )
                band.gain = clampedFloat(
                    package.parameters["\(prefix)BoostCut"] ?? 0,
                    lower: -96,
                    upper: 24
                )
            }
            return equalizer

        case .reverb:
            #if targetEnvironment(simulator)
            // The iOS Simulator does not consistently provide Apple's Reverb AU factory.
            // Leave the layer connected dry rather than failing offline preview/export.
            return nil
            #else
            let reverb = AVAudioUnitReverb()
            let rawPreset = package.parameters["preset"] ?? 1
            let boundedPreset = min(max(rawPreset.isFinite ? rawPreset : 1, 0), 6)
            let presetIndex = Int(boundedPreset.rounded())
            switch presetIndex {
            case 0: reverb.loadFactoryPreset(.smallRoom)
            case 1: reverb.loadFactoryPreset(.mediumRoom)
            case 2: reverb.loadFactoryPreset(.largeRoom)
            case 3: reverb.loadFactoryPreset(.mediumHall)
            case 4: reverb.loadFactoryPreset(.largeHall)
            case 5: reverb.loadFactoryPreset(.plate)
            default: reverb.loadFactoryPreset(.cathedral)
            }
            reverb.wetDryMix = clampedFloat(package.parameters["wetDryMix"] ?? 25, lower: 0, upper: 100)
            return reverb
            #endif

        case .delay:
            #if targetEnvironment(simulator)
            // Delay's Audio Unit factory is unavailable in some simulator runtimes as well.
            return nil
            #else
            let delay = AVAudioUnitDelay()
            delay.delayTime = Double(clampedFloat(package.parameters["delayTime"] ?? 0.35, lower: 0, upper: 2))
            delay.wetDryMix = clampedFloat(package.parameters["wetDryMix"] ?? 25, lower: 0, upper: 100)
            delay.lowPassCutoff = clampedFloat(
                package.parameters["lowPassCutoff"] ?? 15_000,
                lower: 10,
                upper: Float(max(sampleRate / 2, 10))
            )
            if let feedback = package.parameters["feedback"] {
                let parameter = delay.auAudioUnit.parameterTree?.allParameters.first {
                    $0.identifier.localizedCaseInsensitiveContains("feedback")
                }
                if let parameter {
                    delay.feedback = clampedFloat(
                        feedback,
                        lower: parameter.minValue,
                        upper: parameter.maxValue
                    )
                } else {
                    delay.feedback = Float(feedback.isFinite ? min(max(feedback, 0), 100) : 0)
                }
            }
            return delay
            #endif
        }
    }

    private static func clampedFloat(_ value: Double, lower: Float, upper: Float) -> Float {
        let finite = value.isFinite ? Float(value) : lower
        return min(max(finite, lower), upper)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
