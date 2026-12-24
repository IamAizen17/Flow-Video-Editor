import Foundation

enum TimelineGraphEngine {
    struct BezierSegment {
        let start: (time: Double, value: Double)
        let control1: (time: Double, value: Double)
        let control2: (time: Double, value: Double)
        let end: (time: Double, value: Double)
    }

    final class Evaluator {
        private let points: [TimelineKeyframe]
        private let fallback: [Double]
        private let lock = NSLock()
        private var segmentIndex = 0

        fileprivate init(points: [TimelineKeyframe], fallback: [Double]) {
            self.points = points
            self.fallback = fallback
        }

        var isEmpty: Bool { points.isEmpty }

        func value(at frame: Double) -> [Double] {
            lock.lock()
            defer { lock.unlock() }
            guard frame.isFinite, let first = points.first else { return fallback }
            if frame <= Double(first.frame) { return first.values }
            guard let last = points.last else { return fallback }
            if frame >= Double(last.frame) { return last.values }
            guard points.count > 1 else { return first.values }
            var index = min(max(segmentIndex, 0), points.count - 2)
            while index > 0 && frame < Double(points[index].frame) { index -= 1 }
            while index < points.count - 2 && frame > Double(points[index + 1].frame) { index += 1 }
            segmentIndex = index
            let start = points[index]
            let end = points[index + 1]
            if start.isHold || start.interpolation == .hold { return start.values }
            if TimelineGraphEngine.usesSpatialPath(from: start, to: end) {
                return TimelineGraphEngine.spatialValue(from: start, to: end, at: frame)
            }
            let localTime = frame - Double(start.frame)
            let span = Double(max(end.frame - start.frame, 1))
            let count = min(start.values.count, end.values.count)
            guard count > 0 else { return fallback }
            if let preset = start.easingPreset, preset != .custom {
                let progress = TimelineGraphEngine.easingValue(preset, progress: min(max(localTime / span, 0), 1))
                return (0..<count).map { start.values[$0] + (end.values[$0] - start.values[$0]) * progress }
            }
            return (0..<count).map { component in
                let segment = TimelineGraphEngine.bezierSegment(from: start, to: end, dimension: component)
                let parameter = TimelineGraphEngine.solveBezierTime(frame, segment: segment)
                return TimelineGraphEngine.cubic(segment.start.value, segment.control1.value, segment.control2.value, segment.end.value, parameter)
            }
        }
    }

    struct GraphSample {
        let frame: Double
        let value: Double
    }

    /// Samples the same compiled value evaluator used by preview and export.
    /// The requested range is clipped to the animated interval before sampling.
    static func valueGraphSamples(
        keyframes: [TimelineKeyframe],
        property: String,
        dimension: Int,
        frameRange: ClosedRange<Double>,
        sampleCount: Int = 320
    ) -> [GraphSample] {
        let points = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        guard let fallback = points.first?.values else { return [] }
        let evaluator = Evaluator(points: points, fallback: fallback)
        return sampledGraphPoints(points: points, frameRange: frameRange, sampleCount: sampleCount) { frame in
            let values = evaluator.value(at: frame)
            return values.indices.contains(dimension) ? values[dimension] : 0
        }
    }

    /// Samples signed scalar velocity or spatial path-speed magnitude in value-units/second.
    static func speedGraphSamples(
        keyframes: [TimelineKeyframe],
        property: String,
        dimension: Int,
        frameRange: ClosedRange<Double>,
        frameRate: Int,
        sampleCount: Int = 320
    ) -> [GraphSample] {
        let points = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        let framesPerSecond = Double(min(max(frameRate, 1), 240))
        return sampledGraphPoints(points: points, frameRange: frameRange, sampleCount: sampleCount) { frame in
            let perFrame = isSpatialProperty(property)
                ? spatialSpeedMagnitude(points: points, at: frame)
                : velocity(points: points, at: frame, dimension: dimension)
            return perFrame * framesPerSecond
        }
    }

    private static func sampledGraphPoints(
        points: [TimelineKeyframe],
        frameRange: ClosedRange<Double>,
        sampleCount: Int,
        valueAt: (Double) -> Double
    ) -> [GraphSample] {
        guard let first = points.first, let last = points.last,
              frameRange.lowerBound.isFinite, frameRange.upperBound.isFinite,
              frameRange.lowerBound <= frameRange.upperBound else { return [] }
        let lower = max(frameRange.lowerBound, Double(first.frame))
        let upper = min(frameRange.upperBound, Double(last.frame))
        guard lower <= upper else { return [] }
        guard upper > lower else {
            return [GraphSample(frame: lower, value: valueAt(lower))]
        }
        let count = min(max(sampleCount, 1), 4_096)
        return (0...count).map { index in
            let progress = Double(index) / Double(count)
            let frame = lower + (upper - lower) * progress
            let value = valueAt(frame)
            return GraphSample(frame: frame, value: value.isFinite ? value : 0)
        }
    }

    private struct CompiledEvaluatorKey: Hashable {
        let compositionID: UUID
        let compositionRevision: Int
        let layerID: UUID
        let property: String
        let fallback: [Double]
        let forceHold: Bool
    }

    private static let compiledEvaluatorLock = NSLock()
    private static var compiledEvaluators: [CompiledEvaluatorKey: Evaluator] = [:]
    private static var compiledEvaluatorOrder: [CompiledEvaluatorKey] = []
    private static let maximumCompiledEvaluatorCount = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024 ? 1_024 : 4_096

    static func compiledEvaluator(
        compositionID: UUID,
        compositionRevision: Int,
        layerID: UUID,
        property: String,
        keyframes: [TimelineKeyframe],
        fallback: [Double],
        forceHold: Bool = false
    ) -> Evaluator {
        let key = CompiledEvaluatorKey(
            compositionID: compositionID,
            compositionRevision: compositionRevision,
            layerID: layerID,
            property: property,
            fallback: fallback,
            forceHold: forceHold
        )
        compiledEvaluatorLock.lock()
        if let cached = compiledEvaluators[key] {
            compiledEvaluatorLock.unlock()
            return cached
        }

        // A new composition revision retires only obsolete revision entries.
        // Layer/property/fallback variants remain reusable within the current revision.
        let staleKeys = compiledEvaluators.keys.filter {
            $0.compositionID == compositionID &&
            $0.compositionRevision != compositionRevision
        }
        for staleKey in staleKeys {
            compiledEvaluators.removeValue(forKey: staleKey)
        }
        compiledEvaluatorOrder.removeAll { staleKeys.contains($0) }

        let propertyKeyframes = keyframes.filter { $0.property == property }
        let compiledKeyframes = forceHold
            ? propertyKeyframes.map {
                TimelineKeyframe(frame: $0.frame, property: $0.property, values: $0.values, interpolation: .hold)
            }
            : propertyKeyframes
        let evaluator = Evaluator(
            points: TimelineKeyframeEditing.canonicalized(compiledKeyframes),
            fallback: fallback
        )
        compiledEvaluators[key] = evaluator
        compiledEvaluatorOrder.append(key)
        while compiledEvaluatorOrder.count > maximumCompiledEvaluatorCount {
            let evicted = compiledEvaluatorOrder.removeFirst()
            compiledEvaluators.removeValue(forKey: evicted)
        }
        compiledEvaluatorLock.unlock()
        return evaluator
    }

    static func invalidateCompiledEvaluators(compositionID: UUID, layerID: UUID? = nil) {
        compiledEvaluatorLock.lock()
        let staleKeys = compiledEvaluators.keys.filter {
            $0.compositionID == compositionID && (layerID == nil || $0.layerID == layerID)
        }
        for key in staleKeys {
            compiledEvaluators.removeValue(forKey: key)
        }
        compiledEvaluatorOrder.removeAll { staleKeys.contains($0) }
        compiledEvaluatorLock.unlock()
    }

    static func makeEvaluator(keyframes: [TimelineKeyframe], property: String, fallback: [Double]) -> Evaluator {
        Evaluator(points: TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property }), fallback: fallback)
    }

    static func evaluate(keyframes: [TimelineKeyframe], property: String, at frame: Int, fallback: [Double]) -> [Double] {
        makeEvaluator(keyframes: keyframes, property: property, fallback: fallback).value(at: Double(frame))
    }

    static func evaluate(keyframes: [TimelineKeyframe], property: String, at frame: Double, fallback: [Double]) -> [Double] {
        makeEvaluator(keyframes: keyframes, property: property, fallback: fallback).value(at: frame)
    }

    /// Returns the signed property velocity in value-units per frame.
    /// Custom Bezier tracks use the exact dy/dx derivative of the evaluated cubic segment.
    static func velocity(keyframes: [TimelineKeyframe], property: String, at frame: Double, dimension: Int) -> Double {
        let points = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        return velocity(points: points, at: frame, dimension: dimension)
    }

    private static func velocity(points: [TimelineKeyframe], at frame: Double, dimension: Int) -> Double {
        guard frame.isFinite, dimension >= 0, points.count > 1,
              let first = points.first, let last = points.last,
              frame >= Double(first.frame), frame <= Double(last.frame) else { return 0 }

        var segmentIndex = points.count - 2
        for index in 0..<(points.count - 1) where frame <= Double(points[index + 1].frame) {
            segmentIndex = index
            break
        }
        let start = points[segmentIndex]
        let end = points[segmentIndex + 1]
        guard !start.isHold, start.interpolation != .hold else { return 0 }
        guard start.values.indices.contains(dimension), end.values.indices.contains(dimension) else { return 0 }
        if usesSpatialPath(from: start, to: end) {
            let components = spatialVelocityVector(from: start, to: end, at: frame)
            return components.indices.contains(dimension) ? components[dimension] : 0
        }

        if let preset = start.easingPreset, preset != .custom {
            let span = Double(max(end.frame - start.frame, 1))
            let progress = min(max((frame - Double(start.frame)) / span, 0), 1)
            let derivative = easingDerivative(preset, progress: progress)
            return (end.values[dimension] - start.values[dimension]) * derivative / span
        }

        let segment = bezierSegment(from: start, to: end, dimension: dimension)
        let parameter = solveBezierTime(frame, segment: segment)
        let dx = cubicDerivative(segment.start.time, segment.control1.time, segment.control2.time, segment.end.time, parameter)
        let dy = cubicDerivative(segment.start.value, segment.control1.value, segment.control2.value, segment.end.value, parameter)
        guard dx.isFinite, dy.isFinite, abs(dx) > 0.000000001 else { return 0 }
        let result = dy / dx
        return result.isFinite ? result : 0
    }

    private static func cubicDerivative(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, _ t: Double) -> Double {
        let inverse = 1 - t
        return 3 * inverse * inverse * (p1 - p0)
            + 6 * inverse * t * (p2 - p1)
            + 3 * t * t * (p3 - p2)
    }

    static func applySpatialBezierMode(
        _ mode: TimelineSpatialBezierMode,
        to keyframes: [TimelineKeyframe],
        property: String = "position",
        keyframeIDs: Set<UUID>? = nil
    ) -> [TimelineKeyframe] {
        var result = keyframes
        let indices = result.indices.filter { result[$0].property == property }.sorted {
            result[$0].frame < result[$1].frame
        }
        guard indices.count > 1 else { return result }

        for position in indices.indices {
            let index = indices[position]
            guard keyframeIDs == nil || keyframeIDs?.contains(result[index].id) == true else { continue }
            let previous = position > 0 ? result[indices[position - 1]] : nil
            let next = position + 1 < indices.count ? result[indices[position + 1]] : nil
            result[index].spatialBezierMode = mode
            if mode == .linear {
                result[index].spatialInTangent = nil
                result[index].spatialOutTangent = nil
                continue
            }
            if mode == .independent { continue }

            let dimensions = result[index].values.count
            let current = result[index].values
            let previousValues = (0..<dimensions).map { dimension in
                previous?.values.indices.contains(dimension) == true
                    ? previous?.values[dimension] ?? current[dimension]
                    : current[dimension]
            }
            let nextValues = (0..<dimensions).map { dimension in
                next?.values.indices.contains(dimension) == true
                    ? next?.values[dimension] ?? current[dimension]
                    : current[dimension]
            }
            let direction = (0..<dimensions).map { nextValues[$0] - previousValues[$0] }
            let directionLength = sqrt(direction.reduce(0) { $0 + $1 * $1 })
            let previousDistance = sqrt((0..<dimensions).reduce(0.0) { total, dimension in
                let delta = current[dimension] - previousValues[dimension]
                return total + delta * delta
            })
            let nextDistance = sqrt((0..<dimensions).reduce(0.0) { total, dimension in
                let delta = nextValues[dimension] - current[dimension]
                return total + delta * delta
            })
            let existingIncomingLength = sqrt((result[index].spatialInTangent ?? []).reduce(0) { $0 + $1 * $1 })
            let existingOutgoingLength = sqrt((result[index].spatialOutTangent ?? []).reduce(0) { $0 + $1 * $1 })
            let incomingLength = mode == .continuous && existingIncomingLength > 0
                ? existingIncomingLength
                : previousDistance / 3
            let outgoingLength = mode == .continuous && existingOutgoingLength > 0
                ? existingOutgoingLength
                : nextDistance / 3
            let incoming = direction.map { directionLength > 0 ? -$0 / directionLength * incomingLength : 0 }
            let outgoing = direction.map { directionLength > 0 ? $0 / directionLength * outgoingLength : 0 }
            result[index].spatialInTangent = previous == nil ? nil : incoming
            result[index].spatialOutTangent = next == nil ? nil : outgoing
        }
        return result
    }

    static func applyTemporalBezierMode(
        _ mode: TimelineTemporalBezierMode,
        to keyframes: [TimelineKeyframe],
        property: String,
        keyframeIDs: Set<UUID>? = nil
    ) -> [TimelineKeyframe] {
        var result = keyframes
        let indices = result.indices.filter { result[$0].property == property }.sorted {
            result[$0].frame < result[$1].frame
        }
        guard !indices.isEmpty else { return result }

        for position in indices.indices {
            let index = indices[position]
            guard keyframeIDs == nil || keyframeIDs?.contains(result[index].id) == true else { continue }
            var keyframe = result[index]
            keyframe.temporalBezierMode = mode
            guard mode != .independent else {
                result[index] = keyframe
                continue
            }

            let previous = position > 0 ? result[indices[position - 1]] : nil
            let next = position + 1 < indices.count ? result[indices[position + 1]] : nil
            guard previous != nil || next != nil else {
                result[index] = keyframe
                continue
            }
            for dimension in keyframe.values.indices {
                let current = keyframe.values[dimension]
                let previousValue = previous?.values.indices.contains(dimension) == true
                    ? previous?.values[dimension] ?? current : current
                let nextValue = next?.values.indices.contains(dimension) == true
                    ? next?.values[dimension] ?? current : current
                let previousSpan = Double(max(keyframe.frame - (previous?.frame ?? keyframe.frame), 1))
                let nextSpan = Double(max((next?.frame ?? keyframe.frame) - keyframe.frame, 1))
                let previousSlope = previous.map { _ in (current - previousValue) / previousSpan }
                let nextSlope = next.map { _ in (nextValue - current) / nextSpan }

                let tangent: Double
                switch (previousSlope, nextSlope) {
                case let (left?, right?):
                    if mode == .auto {
                        if left == 0 || right == 0 || left.sign != right.sign {
                            tangent = 0
                        } else {
                            let w1 = 2 * nextSpan + previousSpan
                            let w2 = nextSpan + 2 * previousSpan
                            let denominator = w1 / left + w2 / right
                            tangent = denominator.isFinite && abs(denominator) > 0.000000001
                                ? (w1 + w2) / denominator : 0
                        }
                    } else {
                        tangent = (left * nextSpan + right * previousSpan) / (previousSpan + nextSpan)
                    }
                case let (left?, nil): tangent = left
                case let (nil, right?): tangent = right
                case (nil, nil): tangent = 0
                }

                let incomingInfluence = keyframe.easeInInfluence.indices.contains(dimension)
                    ? keyframe.easeInInfluence[dimension] : 1.0 / 3.0
                let outgoingInfluence = keyframe.easeOutInfluence.indices.contains(dimension)
                    ? keyframe.easeOutInfluence[dimension] : 1.0 / 3.0
                keyframe.setEase(
                    dimension: dimension,
                    incomingSpeed: tangent,
                    incomingInfluence: incomingInfluence,
                    outgoingSpeed: tangent,
                    outgoingInfluence: outgoingInfluence
                )
                keyframe.temporalBezierMode = mode
            }
            if keyframe.spatialBezierMode != nil || keyframe.spatialInTangent != nil || keyframe.spatialOutTangent != nil {
                keyframe.spatialEaseInSpeed = nil
                keyframe.spatialEaseInInfluence = nil
                keyframe.spatialEaseOutSpeed = nil
                keyframe.spatialEaseOutInfluence = nil
            }
            result[index] = keyframe
        }
        return result
    }

    private static func spatialArcLength(from start: TimelineKeyframe, to end: TimelineKeyframe) -> Double {
        let controls = spatialPathControls(from: start, to: end)
        let dimensions = min(start.values.count, end.values.count)
        guard dimensions > 0 else { return 0 }
        var previous = start.values
        var length = 0.0
        for sample in 1...64 {
            let progress = Double(sample) / 64
            let current = (0..<dimensions).map { dimension in
                let from = start.values[dimension]
                let to = end.values[dimension]
                return cubic(
                    from,
                    from + controls.outgoing[dimension],
                    to + controls.incoming[dimension],
                    to,
                    progress
                )
            }
            length += vectorMagnitude(zip(previous, current).map { $1 - $0 })
            previous = current
        }
        return length.isFinite ? length : 0
    }

    static func reflowRovingKeyframes(_ keyframes: [TimelineKeyframe], property: String) -> [TimelineKeyframe] {
        var result = keyframes
        let indices = result.indices.filter { result[$0].property == property }.sorted {
            result[$0].frame < result[$1].frame
        }
        guard indices.count > 2 else { return result }
        result[indices[0]].isRoving = nil
        result[indices[indices.count - 1]].isRoving = nil
        let anchors = indices.filter { result[$0].isRoving != true }
        guard anchors.count > 1 else { return result }

        for pair in zip(anchors, anchors.dropFirst()) {
            let startIndex = pair.0
            let endIndex = pair.1
            let movingIndices = indices.filter {
                $0 > startIndex && $0 < endIndex && result[$0].isRoving == true
            }
            guard !movingIndices.isEmpty else { continue }
            let segmentIndices = [startIndex] + movingIndices + [endIndex]
            var distances: [Double] = []
            for segment in zip(segmentIndices, segmentIndices.dropFirst()) {
                let first = result[segment.0]
                let second = result[segment.1]
                let distance = usesSpatialPath(from: first, to: second)
                    ? spatialArcLength(from: first, to: second)
                    : vectorMagnitude(zip(first.values, second.values).map { $1 - $0 })
                distances.append(distance.isFinite ? distance : 0)
            }
            let totalDistance = distances.reduce(0, +)
            let frameSpan = max(result[endIndex].frame - result[startIndex].frame, movingIndices.count + 1)
            var cumulative = 0.0
            for position in movingIndices.indices {
                cumulative += distances[position]
                let fraction = totalDistance > 0
                    ? cumulative / totalDistance
                    : Double(position + 1) / Double(movingIndices.count + 1)
                let minimumFrame = result[segmentIndices[position]].frame + 1
                let remaining = movingIndices.count - position
                let maximumFrame = result[endIndex].frame - remaining
                let proposed = result[startIndex].frame + Int((Double(frameSpan) * fraction).rounded())
                result[movingIndices[position]].frame = min(max(proposed, minimumFrame), maximumFrame)
            }
        }

        return result.sorted {
            $0.frame == $1.frame ? $0.property < $1.property : $0.frame < $1.frame
        }
    }

    static func adaptiveSampleFrames(
        between boundaries: [Int],
        maximumInterval: Int = 6,
        tolerance: Double = 0.001,
        valueAt: (Int) -> Double
    ) -> [Int] {
        let ordered = Array(Set(boundaries.map { max($0, 0) })).sorted()
        guard ordered.count > 1 else { return ordered }
        let maximumStep = max(maximumInterval, 1)
        let allowedError = max(tolerance.isFinite ? tolerance : 0.001, 0)
        var samples = Set(ordered)
        var valueCache: [Int: Double] = [:]
        func sample(_ frame: Int) -> Double {
            if let cached = valueCache[frame] { return cached }
            let value = valueAt(frame)
            valueCache[frame] = value
            return value
        }
        func refine(_ lower: Int, _ upper: Int, depth: Int) {
            let span = upper - lower
            guard span > 1, depth < 63 else { return }
            let midpoint = lower + span / 2
            let probes: [Int]
            if span <= maximumStep {
                probes = Array((lower + 1)..<upper)
            } else {
                probes = Array(Set([lower + span / 4, midpoint, upper - span / 4]))
                    .filter { $0 > lower && $0 < upper }.sorted()
            }
            let startValue = sample(lower)
            let endValue = sample(upper)
            func linearValue(_ frame: Int) -> Double {
                let progress = Double(frame - lower) / Double(span)
                return startValue + (endValue - startValue) * progress
            }
            let deviations = probes.map { abs(sample($0) - linearValue($0)) }
            let maximumDeviation = deviations.contains(where: { !$0.isFinite }) ? Double.infinity : (deviations.max() ?? 0)
            guard span > maximumStep || maximumDeviation > allowedError else { return }
            samples.insert(midpoint)
            refine(lower, midpoint, depth: depth + 1)
            refine(midpoint, upper, depth: depth + 1)
        }
        for pair in zip(ordered, ordered.dropFirst()) { refine(pair.0, pair.1, depth: 0) }
        return samples.sorted()
    }

    static func curveProgress(_ progress: Double, allowsOvershoot: Bool) -> Double {
        guard progress.isFinite else { return 0 }
        return allowsOvershoot ? progress : min(max(progress, 0), 1)
    }

    static func easingValue(_ preset: TimelineEasingPreset, progress: Double) -> Double {
        let t = min(max(progress.isFinite ? progress : 0, 0), 1)
        guard t > 0, t < 1 else { return t }
        switch preset {
        case .custom, .linear:
            return t
        case .hold:
            return t >= 1 ? 1 : 0
        case .easeIn:
            return t * t * t
        case .easeOut:
            return 1 - pow(1 - t, 3)
        case .easeInOut:
            return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .bounce:
            let n1 = 7.5625
            let d1 = 2.75
            if t < 1 / d1 { return n1 * t * t }
            if t < 2 / d1 {
                let shifted = t - 1.5 / d1
                return n1 * shifted * shifted + 0.75
            }
            if t < 2.5 / d1 {
                let shifted = t - 2.25 / d1
                return n1 * shifted * shifted + 0.9375
            }
            let shifted = t - 2.625 / d1
            return n1 * shifted * shifted + 0.984375
        case .elastic:
            if t == 0 || t == 1 { return t }
            return 1 + pow(2, -10 * t) * sin((t * 10 - 0.75) * (2 * .pi / 3))
        case .back:
            let c1 = 1.70158
            let c3 = c1 + 1
            return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
        case .steps:
            return t >= 1 ? 1 : floor(t * 6) / 6
        case .cyclic:
            return 0.5 - 0.5 * cos(2 * .pi * t)
        case .random:
            return t + sin(t * 31.4159265359) * sin(t * 7.13) * 0.04
        case .spring:
            return 1 - exp(-7 * t) * cos(12 * t)
        }
    }

    static func isSpatialProperty(_ property: String) -> Bool {
        let normalized = property.lowercased()
        return normalized.contains("position")
            || normalized.contains("anchor")
            || normalized.contains("point")
    }

    static func usesSpatialPath(from start: TimelineKeyframe, to end: TimelineKeyframe) -> Bool {
        start.spatialBezierMode != nil || end.spatialBezierMode != nil
            || start.spatialOutTangent != nil || end.spatialInTangent != nil
    }

    private static func spatialPathControls(
        from start: TimelineKeyframe,
        to end: TimelineKeyframe
    ) -> (outgoing: [Double], incoming: [Double]) {
        let dimensions = min(start.values.count, end.values.count)
        var outgoing: [Double] = []
        var incoming: [Double] = []
        for dimension in 0..<dimensions {
            let delta = end.values[dimension] - start.values[dimension]
            let linearHandle = delta / 3
            let outgoingHandle = start.spatialBezierMode == .linear
                ? linearHandle
                : (start.spatialOutTangent?.indices.contains(dimension) == true
                    ? start.spatialOutTangent?[dimension] ?? linearHandle
                    : linearHandle)
            // Incoming spatial tangents point from the control handle toward the keyframe.
            // Convert that direction into the control-point offset used by the cubic curve.
            let incomingHandle = end.spatialBezierMode == .linear
                ? -linearHandle
                : (end.spatialInTangent?.indices.contains(dimension) == true
                    ? -(end.spatialInTangent?[dimension] ?? linearHandle)
                    : -linearHandle)
            outgoing.append(outgoingHandle)
            incoming.append(incomingHandle)
        }
        return (outgoing, incoming)
    }

    private static func vectorMagnitude(_ values: [Double]) -> Double {
        sqrt(values.reduce(0) { $0 + $1 * $1 })
    }

    private static func optionalVectorMagnitude(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let magnitude = vectorMagnitude(values)
        return magnitude.isFinite ? magnitude : nil
    }

    private static func averageInfluence(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return nil }
        return finite.reduce(0, +) / Double(finite.count)
    }

    static func spatialPathEndpointDerivativeMagnitude(
        from start: TimelineKeyframe,
        to end: TimelineKeyframe,
        outgoing: Bool
    ) -> Double {
        let controls = spatialPathControls(from: start, to: end)
        let tangent = outgoing ? controls.outgoing : controls.incoming
        let magnitude = vectorMagnitude(tangent) * 3
        return magnitude.isFinite ? magnitude : 0
    }

    static func spatialProgressSegment(from start: TimelineKeyframe, to end: TimelineKeyframe) -> BezierSegment {
        let span = Double(max(end.frame - start.frame, 1))
        let pathDistance = vectorMagnitude(zip(start.values, end.values).map { $1 - $0 })
        let outgoingPathDerivative = spatialPathEndpointDerivativeMagnitude(from: start, to: end, outgoing: true)
        let incomingPathDerivative = spatialPathEndpointDerivativeMagnitude(from: start, to: end, outgoing: false)
        let defaultOutgoingSpeed = outgoingPathDerivative > 0.000000001 ? pathDistance / span : 0
        let defaultIncomingSpeed = incomingPathDerivative > 0.000000001 ? pathDistance / span : 0
        let outgoingSpeed = start.spatialEaseOutSpeed
            ?? optionalVectorMagnitude(start.easeOutSpeed)
            ?? defaultOutgoingSpeed
        let incomingSpeed = end.spatialEaseInSpeed
            ?? optionalVectorMagnitude(end.easeInSpeed)
            ?? defaultIncomingSpeed
        let outgoingInfluence = min(max(
            start.spatialEaseOutInfluence ?? averageInfluence(start.easeOutInfluence) ?? 1.0 / 3.0,
            0
        ), 1)
        let incomingInfluence = min(max(
            end.spatialEaseInInfluence ?? averageInfluence(end.easeInInfluence) ?? 1.0 / 3.0,
            0
        ), 1)
        let totalInfluence = outgoingInfluence + incomingInfluence
        let scale = totalInfluence > 1 ? 1 / totalInfluence : 1
        let outgoingTime = span * outgoingInfluence * scale
        let incomingTime = span * incomingInfluence * scale
        // Temporal progress must not depend on the spatial curve's tangent magnitude.
        // Normalize endpoint speed by the segment's value distance, not its cubic derivative.
        let outgoingProgress = min(max(outgoingSpeed * outgoingTime / max(pathDistance, 0.000000001), -8), 8)
        let incomingProgress = min(max(incomingSpeed * incomingTime / max(pathDistance, 0.000000001), -8), 8)
        return BezierSegment(
            start: (Double(start.frame), 0),
            control1: (Double(start.frame) + outgoingTime, outgoingProgress),
            control2: (Double(end.frame) - incomingTime, 1 - incomingProgress),
            end: (Double(end.frame), 1)
        )
    }

    private static func legacyEasingValue(_ interpolation: TimelineInterpolation, progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        switch interpolation {
        case .linear: return t
        case .easeIn: return t * t
        case .easeOut: return 1 - (1 - t) * (1 - t)
        case .easeInOut: return 3 * t * t - 2 * t * t * t
        case .hold: return t >= 1 ? 1 : 0
        }
    }

    private static func legacyEasingDerivative(_ interpolation: TimelineInterpolation, progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        switch interpolation {
        case .linear: return 1
        case .easeIn: return 2 * t
        case .easeOut: return 2 * (1 - t)
        case .easeInOut: return 6 * t * (1 - t)
        case .hold: return 0
        }
    }

    static func spatialProgress(from start: TimelineKeyframe, to end: TimelineKeyframe, at frame: Double) -> Double {
        let span = Double(max(end.frame - start.frame, 1))
        let linearProgress = min(max((frame - Double(start.frame)) / span, 0), 1)
        if let preset = start.easingPreset, preset != .custom {
            return easingValue(preset, progress: linearProgress)
        }
        if let legacy = start.legacyInterpolation {
            return legacyEasingValue(legacy, progress: linearProgress)
        }
        let segment = spatialProgressSegment(from: start, to: end)
        let parameter = solveBezierTime(frame, segment: segment)
        return cubic(segment.start.value, segment.control1.value, segment.control2.value, segment.end.value, parameter)
    }

    private static func spatialProgressRate(from start: TimelineKeyframe, to end: TimelineKeyframe, at frame: Double) -> Double {
        let span = Double(max(end.frame - start.frame, 1))
        let linearProgress = min(max((frame - Double(start.frame)) / span, 0), 1)
        if let preset = start.easingPreset, preset != .custom {
            return easingDerivative(preset, progress: linearProgress) / span
        }
        if let legacy = start.legacyInterpolation {
            return legacyEasingDerivative(legacy, progress: linearProgress) / span
        }
        let segment = spatialProgressSegment(from: start, to: end)
        let parameter = solveBezierTime(frame, segment: segment)
        let dx = cubicDerivative(segment.start.time, segment.control1.time, segment.control2.time, segment.end.time, parameter)
        let dy = cubicDerivative(segment.start.value, segment.control1.value, segment.control2.value, segment.end.value, parameter)
        guard dx.isFinite, dy.isFinite, abs(dx) > 0.000000001 else { return 0 }
        let rate = dy / dx
        return rate.isFinite ? rate : 0
    }

    static func spatialValue(from start: TimelineKeyframe, to end: TimelineKeyframe, at frame: Double) -> [Double] {
        let controls = spatialPathControls(from: start, to: end)
        let progress = spatialProgress(from: start, to: end, at: frame)
        let dimensions = min(start.values.count, end.values.count)
        return (0..<dimensions).map { dimension in
            let from = start.values[dimension]
            let to = end.values[dimension]
            return cubic(
                from,
                from + controls.outgoing[dimension],
                to + controls.incoming[dimension],
                to,
                progress
            )
        }
    }

    private static func spatialVelocityVector(from start: TimelineKeyframe, to end: TimelineKeyframe, at frame: Double) -> [Double] {
        let controls = spatialPathControls(from: start, to: end)
        let progress = spatialProgress(from: start, to: end, at: frame)
        let progressRate = spatialProgressRate(from: start, to: end, at: frame)
        let dimensions = min(start.values.count, end.values.count)
        return (0..<dimensions).map { dimension in
            let from = start.values[dimension]
            let to = end.values[dimension]
            let pathDerivative = cubicDerivative(
                from,
                from + controls.outgoing[dimension],
                to + controls.incoming[dimension],
                to,
                progress
            )
            let velocity = pathDerivative * progressRate
            return velocity.isFinite ? velocity : 0
        }
    }

    static func spatialSpeedMagnitude(keyframes: [TimelineKeyframe], property: String = "position", at frame: Double) -> Double {
        let points = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        return spatialSpeedMagnitude(points: points, at: frame)
    }

    private static func spatialSpeedMagnitude(points: [TimelineKeyframe], at frame: Double) -> Double {
        guard frame.isFinite, points.count > 1,
              let first = points.first, let last = points.last,
              frame >= Double(first.frame), frame <= Double(last.frame) else { return 0 }
        var segmentIndex = points.count - 2
        for index in 0..<(points.count - 1) where frame <= Double(points[index + 1].frame) {
            segmentIndex = index
            break
        }
        let start = points[segmentIndex]
        let end = points[segmentIndex + 1]
        if usesSpatialPath(from: start, to: end) {
            return vectorMagnitude(spatialVelocityVector(from: start, to: end, at: frame))
        }
        let dimensions = max(points.map { $0.values.count }.max() ?? 1, 1)
        let components = (0..<dimensions).map {
            velocity(points: points, at: frame, dimension: $0)
        }
        return vectorMagnitude(components)
    }

    /// Analytic derivative of normalized easing progress with respect to normalized time.
    /// Hold and Steps report zero between their discontinuities.
    static func easingDerivative(_ preset: TimelineEasingPreset, progress: Double) -> Double {
        guard progress.isFinite else { return 0 }
        let t = min(max(progress, 0), 1)
        switch preset {
        case .custom, .linear:
            return 1
        case .hold, .steps:
            return 0
        case .easeIn:
            return 3 * t * t
        case .easeOut:
            return 3 * (1 - t) * (1 - t)
        case .easeInOut:
            return t < 0.5 ? 12 * t * t : 12 * (1 - t) * (1 - t)
        case .bounce:
            let n1 = 7.5625
            let d1 = 2.75
            if t < 1 / d1 { return 2 * n1 * t }
            if t < 2 / d1 { return 2 * n1 * (t - 1.5 / d1) }
            if t < 2.5 / d1 { return 2 * n1 * (t - 2.25 / d1) }
            return 2 * n1 * (t - 2.625 / d1)
        case .elastic:
            let decayRate = 10.0 * Foundation.log(2.0)
            let angularRate = 20.0 * Double.pi / 3.0
            let phase = (t * 10.0 - 0.75) * (2.0 * Double.pi / 3.0)
            let decay = Foundation.exp(-decayRate * t)
            let oscillation = angularRate * Foundation.cos(phase) - decayRate * Foundation.sin(phase)
            return decay * oscillation
        case .back:
            let c1 = 1.70158
            let c3 = c1 + 1
            return 3 * c3 * (t - 1) * (t - 1) + 2 * c1 * (t - 1)
        case .cyclic:
            return Double.pi * sin(2 * Double.pi * t)
        case .random:
            let a = 31.4159265359
            let b = 7.13
            return 1 + 0.04 * (a * cos(a * t) * sin(b * t) + b * sin(a * t) * cos(b * t))
        case .spring:
            return exp(-7 * t) * (7 * cos(12 * t) + 12 * sin(12 * t))
        }
    }

    static func bezierSegment(
        from start: TimelineKeyframe,
        to end: TimelineKeyframe,
        dimension: Int,
        includeSpatialTangents: Bool = true
    ) -> BezierSegment {
        let span = Double(max(end.frame - start.frame, 1))
        let from = start.values.indices.contains(dimension) ? start.values[dimension] : 0
        let to = end.values.indices.contains(dimension) ? end.values[dimension] : from
        let slope = (to - from) / span
        let legacy = start.legacyInterpolation
        let outgoingSpeed = value(start.easeOutSpeed, dimension) ?? legacyOutgoingSpeed(legacy, slope: slope)
        let incomingSpeed = value(end.easeInSpeed, dimension) ?? legacyIncomingSpeed(legacy, slope: slope)
        let outgoingInfluence = min(max(value(start.easeOutInfluence, dimension) ?? (1.0 / 3.0), 0), 1)
        let incomingInfluence = min(max(value(end.easeInInfluence, dimension) ?? (1.0 / 3.0), 0), 1)
        let totalInfluence = outgoingInfluence + incomingInfluence
        let scale = totalInfluence > 1 ? 1 / totalInfluence : 1
        let outDT = span * outgoingInfluence * scale
        let inDT = span * incomingInfluence * scale
        let spatialOutgoing = includeSpatialTangents && start.property == "position"
            ? value(start.spatialOutTangent ?? [], dimension)
            : nil
        let spatialIncoming = includeSpatialTangents && start.property == "position"
            ? value(end.spatialInTangent ?? [], dimension)
            : nil
        return BezierSegment(
            start: (Double(start.frame), from),
            control1: (Double(start.frame) + outDT, from + (spatialOutgoing ?? outgoingSpeed * outDT)),
            control2: (Double(end.frame) - inDT, to + (spatialIncoming ?? -incomingSpeed * inDT)),
            end: (Double(end.frame), to)
        )
    }

    /// Moves a property track's local time origin forward while preserving the value at the new origin.
    static func rebasedKeyframes(_ keyframes: [TimelineKeyframe], after frame: Int) -> [TimelineKeyframe] {
        let offset = max(frame, 0)
        guard offset > 0, !keyframes.isEmpty else { return keyframes }
        var result: [TimelineKeyframe] = []

        func interpolate(
            _ first: (time: Double, value: Double),
            _ second: (time: Double, value: Double),
            _ progress: Double
        ) -> (time: Double, value: Double) {
            (
                time: first.time + (second.time - first.time) * progress,
                value: first.value + (second.value - first.value) * progress
            )
        }

        func assign(_ value: Double, dimension: Int, to values: inout [Double]) {
            guard value.isFinite, dimension >= 0 else { return }
            if values.count <= dimension {
                values.append(contentsOf: repeatElement(0, count: dimension + 1 - values.count))
            }
            values[dimension] = value
        }

        for (property, points) in Dictionary(grouping: keyframes, by: \.property) {
            let ordered = TimelineKeyframeEditing.canonicalized(points)
            var future = ordered.filter { $0.frame > offset }.map { point -> TimelineKeyframe in
                var shifted = point
                shifted.frame -= offset
                return shifted
            }

            if let exact = ordered.first(where: { $0.frame == offset }) {
                var boundary = exact
                boundary.frame = 0
                result.append(boundary)
            } else {
                let previous = ordered.last(where: { $0.frame < offset })
                let next = ordered.first(where: { $0.frame > offset })
                let fallback = previous?.values ?? ordered.first?.values ?? []
                let valueAtOrigin = evaluate(
                    keyframes: ordered,
                    property: property,
                    at: offset,
                    fallback: fallback
                )
                let isHold = previous?.isHold == true || previous?.interpolation == .hold
                var boundary = TimelineKeyframe(
                    frame: 0,
                    property: property,
                    values: valueAtOrigin,
                    isHold: isHold
                )

                if let previous, let next, !isHold,
                   previous.easingPreset == nil || previous.easingPreset == .custom,
                   let futureIndex = future.firstIndex(where: { $0.id == next.id }) {
                    var shiftedNext = future[futureIndex]
                    var boundarySpatialOut = boundary.spatialOutTangent ?? []
                    var nextSpatialIn = shiftedNext.spatialInTangent ?? []
                    let dimensions = min(previous.values.count, next.values.count)
                    for dimension in 0..<dimensions {
                        let segment = bezierSegment(from: previous, to: next, dimension: dimension)
                        let parameter = solveBezierTime(Double(offset - previous.frame), segment: segment)
                        let first = interpolate(segment.start, segment.control1, parameter)
                        let second = interpolate(segment.control1, segment.control2, parameter)
                        let third = interpolate(segment.control2, segment.end, parameter)
                        let fourth = interpolate(first, second, parameter)
                        let fifth = interpolate(second, third, parameter)
                        let split = interpolate(fourth, fifth, parameter)

                        boundary.values[dimension] = split.value
                        let remainingTime = max(segment.end.time - split.time, 0.000001)
                        let outgoingTime = max(fifth.time - split.time, 0.000001)
                        let incomingTime = max(segment.end.time - third.time, 0.000001)
                        let outgoingInfluence = min(max(outgoingTime / remainingTime, 0), 1)
                        let incomingInfluence = min(max(incomingTime / remainingTime, 0), 1)
                        boundary.setEase(
                            dimension: dimension,
                            outgoingSpeed: (fifth.value - split.value) / outgoingTime,
                            outgoingInfluence: outgoingInfluence
                        )
                        assign(
                            (segment.end.value - third.value) / incomingTime,
                            dimension: dimension,
                            to: &shiftedNext.easeInSpeed
                        )
                        assign(
                            incomingInfluence,
                            dimension: dimension,
                            to: &shiftedNext.easeInInfluence
                        )

                        if property == "position" {
                            assign(
                                fifth.value - split.value,
                                dimension: dimension,
                                to: &boundarySpatialOut
                            )
                            assign(
                                third.value - segment.end.value,
                                dimension: dimension,
                                to: &nextSpatialIn
                            )
                        }
                    }
                    if property == "position" {
                        boundary.spatialOutTangent = boundarySpatialOut
                        shiftedNext.spatialInTangent = nextSpatialIn
                    }
                    boundary.spatialBezierMode = previous.spatialBezierMode
                    future[futureIndex] = shiftedNext
                } else if !isHold {
                    let nextFrame = offset < Int.max ? offset + 1 : offset
                    let valueAfterOrigin = evaluate(
                        keyframes: ordered,
                        property: property,
                        at: nextFrame,
                        fallback: valueAtOrigin
                    )
                    for dimension in valueAtOrigin.indices {
                        let nextValue = valueAfterOrigin.indices.contains(dimension)
                            ? valueAfterOrigin[dimension]
                            : valueAtOrigin[dimension]
                        boundary.setEase(
                            dimension: dimension,
                            outgoingSpeed: nextValue - valueAtOrigin[dimension],
                            outgoingInfluence: 1.0 / 3.0
                        )
                    }
                }
                result.append(boundary)
            }
            result.append(contentsOf: future)
        }

        return result.sorted {
            $0.frame == $1.frame ? $0.property < $1.property : $0.frame < $1.frame
        }
    }

    static func offsetKeyframes(
        _ keyframes: [TimelineKeyframe],
        ids: Set<UUID>,
        frameDelta: Int,
        valueDelta: Double,
        dimension: Int
    ) -> [TimelineKeyframe] {
        guard !ids.isEmpty else { return keyframes }
        var result = keyframes
        for index in result.indices where ids.contains(result[index].id) {
            result[index].frame = TimelineEngine.destinationFrame(startFrame: result[index].frame, offset: frameDelta)
            if valueDelta.isFinite, valueDelta != 0, dimension >= 0 {
                if result[index].values.count <= dimension {
                    result[index].values.append(contentsOf: repeatElement(0, count: dimension + 1 - result[index].values.count))
                }
                result[index].values[dimension] += valueDelta
            }
        }
        return TimelineKeyframeEditing.canonicalized(result, preferring: ids)
    }

    static func addKeyframe(
        _ keyframes: [TimelineKeyframe],
        property: String,
        frame: Int,
        values: [Double],
        interpolation: TimelineInterpolation = .linear
    ) -> [TimelineKeyframe] {
        var result = TimelineKeyframeEditing.canonicalized(keyframes)
        let spatialTrack = isSpatialProperty(property)
        let inheritedSpatialMode = result
            .filter { $0.property == property && $0.spatialBezierMode != nil }
            .min { abs($0.frame - frame) < abs($1.frame - frame) }?
            .spatialBezierMode
        let defaultSpatialMode = spatialTrack ? (inheritedSpatialMode ?? .auto) : nil
        let initializeSpatialTrack = spatialTrack && inheritedSpatialMode == nil
        if let existingIndex = result.firstIndex(where: { $0.property == property && $0.frame == frame }) {
            result[existingIndex].values = values
            if result[existingIndex].spatialBezierMode == nil {
                result[existingIndex].spatialBezierMode = defaultSpatialMode
            }
        } else {
            result.append(TimelineKeyframe(
                frame: frame,
                property: property,
                values: values,
                interpolation: interpolation,
                spatialBezierMode: defaultSpatialMode
            ))
        }
        if initializeSpatialTrack {
            for index in result.indices where result[index].property == property {
                result[index].spatialBezierMode = .auto
            }
        }
        // Recompute spatial handles before roving so time is distributed along the actual path.
        for mode in [TimelineSpatialBezierMode.continuous, .auto] {
            let affectedIDs = Set(result.filter {
                $0.property == property && $0.spatialBezierMode == mode
            }.map(\.id))
            if !affectedIDs.isEmpty {
                result = applySpatialBezierMode(mode, to: result, property: property, keyframeIDs: affectedIDs)
            }
        }
        result = reflowRovingKeyframes(result, property: property)
        for mode in [TimelineTemporalBezierMode.continuous, .auto] {
            let affectedIDs = Set(result.filter {
                $0.property == property && $0.temporalBezierMode == mode
            }.map(\.id))
            if !affectedIDs.isEmpty {
                result = applyTemporalBezierMode(mode, to: result, property: property, keyframeIDs: affectedIDs)
            }
        }
        return TimelineKeyframeEditing.canonicalized(result)
    }

    static func addKeyframe(
        _ keyframes: [TimelineKeyframe],
        property: String,
        frame: Int,
        value: TimelineKeyframeValue,
        interpolation: TimelineInterpolation = .linear
    ) -> [TimelineKeyframe] {
        addKeyframe(
            keyframes,
            property: property,
            frame: frame,
            values: value.components,
            interpolation: interpolation
        )
    }

    private static func value(_ values: [Double], _ dimension: Int) -> Double? {
        values.indices.contains(dimension) ? values[dimension] : nil
    }

    private static func legacyOutgoingSpeed(_ mode: TimelineInterpolation?, slope: Double) -> Double {
        switch mode {
        case .some(.easeIn), .some(.hold): return 0
        case .some(.easeOut): return 2 * slope
        case .some(.easeInOut): return 0
        case .some(.linear), .none: return slope
        }
    }

    private static func legacyIncomingSpeed(_ mode: TimelineInterpolation?, slope: Double) -> Double {
        switch mode {
        case .some(.easeIn): return 2 * slope
        case .some(.easeOut), .some(.easeInOut), .some(.hold): return 0
        case .some(.linear), .none: return slope
        }
    }

    static func solveBezierTime(_ time: Double, segment: BezierSegment) -> Double {
        let target = min(max(time, segment.start.time), segment.end.time)
        let duration = segment.end.time - segment.start.time
        guard duration > 0 else { return 0 }
        let tolerance = max(duration * 0.000_000_1, 0.000_000_01)
        var lower = 0.0
        var upper = 1.0
        var parameter = min(max((target - segment.start.time) / duration, 0), 1)
        for _ in 0..<8 {
            let candidate = cubic(segment.start.time, segment.control1.time, segment.control2.time, segment.end.time, parameter)
            let error = candidate - target
            if abs(error) <= tolerance { return parameter }
            if error < 0 { lower = parameter } else { upper = parameter }
            let inverse = 1 - parameter
            let derivative = 3 * inverse * inverse * (segment.control1.time - segment.start.time)
                + 6 * inverse * parameter * (segment.control2.time - segment.control1.time)
                + 3 * parameter * parameter * (segment.end.time - segment.control2.time)
            let next = abs(derivative) > 0.000_000_001 ? parameter - error / derivative : .nan
            parameter = next.isFinite && next > lower && next < upper ? next : (lower + upper) * 0.5
        }
        for _ in 0..<20 {
            parameter = (lower + upper) * 0.5
            let candidate = cubic(segment.start.time, segment.control1.time, segment.control2.time, segment.end.time, parameter)
            let error = candidate - target
            if abs(error) <= tolerance { break }
            if error < 0 { lower = parameter } else { upper = parameter }
        }
        return parameter
    }

    static func cubic(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, _ t: Double) -> Double {
        let inverse = 1 - t
        return inverse * inverse * inverse * p0
            + 3 * inverse * inverse * t * p1
            + 3 * inverse * t * t * p2
            + t * t * t * p3
    }
}
