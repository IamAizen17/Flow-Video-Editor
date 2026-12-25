import Foundation

enum TimelineKeyframeAnimationState: String, Equatable {
    case keyed
    case interpolated
    case staticValue

    var title: String {
        switch self {
        case .keyed: return "KEYED"
        case .interpolated: return "INTERPOLATED"
        case .staticValue: return "STATIC"
        }
    }

    static func resolve(keyframes: [TimelineKeyframe], property: String, frame: Int) -> TimelineKeyframeAnimationState {
        let track = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        if track.contains(where: { $0.frame == frame }) { return .keyed }
        return track.isEmpty ? .staticValue : .interpolated
    }
}

enum TimelineKeyframeLaneLayout {
    private static let preferredPropertyOrder = ["position", "anchor", "scale", "rotation", "skew", "opacity"]

    static func orderedProperties(in keyframes: [TimelineKeyframe]) -> [String] {
        let available = Set(keyframes.map(\.property))
        return preferredPropertyOrder.filter(available.contains)
            + available.subtracting(preferredPropertyOrder).sorted()
    }
}

enum TimelineKeyframeEditing {
    struct PasteResult: Equatable {
        let keyframes: [TimelineKeyframe]
        let pastedKeyframes: [TimelineKeyframe]

        var pastedIDs: Set<UUID> { Set(pastedKeyframes.map(\.id)) }
    }

    static func copying(_ keyframes: [TimelineKeyframe], ids: Set<UUID>) -> [TimelineKeyframe] {
        keyframes.filter { ids.contains($0.id) }
    }

    static func deleting(_ keyframes: [TimelineKeyframe], ids: Set<UUID>) -> [TimelineKeyframe] {
        keyframes.filter { !ids.contains($0.id) }
    }

    static func pasting(
        _ copied: [TimelineKeyframe],
        into existing: [TimelineKeyframe],
        at localFrame: Int
    ) -> PasteResult {
        guard !copied.isEmpty else {
            return PasteResult(keyframes: canonicalized(existing), pastedKeyframes: [])
        }
        let origin = copied.map(\.frame).min() ?? 0
        let pasteFrame = max(localFrame, 0)
        let pasted = copied.map { source -> TimelineKeyframe in
            var copy = source
            copy.id = UUID()
            copy.frame = TimelineEngine.destinationFrame(startFrame: pasteFrame, offset: source.frame - origin)
            return copy
        }
        let pastedIDs = Set(pasted.map(\.id))
        let pastedAddresses = Set(pasted.map { "\($0.property)|\($0.frame)" })
        let retained = existing.filter { !pastedAddresses.contains("\($0.property)|\($0.frame)") }
        return PasteResult(
            keyframes: canonicalized(retained + pasted, preferring: pastedIDs),
            pastedKeyframes: pasted
        )
    }

    static func applyingEasingCurve(
        from sourceStart: TimelineKeyframe,
        to sourceEnd: TimelineKeyframe,
        in keyframes: [TimelineKeyframe],
        targetStartID: UUID,
        targetEndID: UUID
    ) -> [TimelineKeyframe] {
        guard let startIndex = keyframes.firstIndex(where: { $0.id == targetStartID }),
              let endIndex = keyframes.firstIndex(where: { $0.id == targetEndID }),
              startIndex != endIndex else { return keyframes }

        var result = keyframes
        result[startIndex].easingPreset = sourceStart.easingPreset
        result[startIndex].easeOutSpeed = sourceStart.easeOutSpeed
        result[startIndex].easeOutInfluence = sourceStart.easeOutInfluence
        result[startIndex].spatialEaseOutSpeed = sourceStart.spatialEaseOutSpeed
        result[startIndex].spatialEaseOutInfluence = sourceStart.spatialEaseOutInfluence
        result[startIndex].isHold = sourceStart.isHold
        result[startIndex].legacyInterpolation = sourceStart.legacyInterpolation
        result[startIndex].temporalBezierMode = .independent

        result[endIndex].easeInSpeed = sourceEnd.easeInSpeed
        result[endIndex].easeInInfluence = sourceEnd.easeInInfluence
        result[endIndex].spatialEaseInSpeed = sourceEnd.spatialEaseInSpeed
        result[endIndex].spatialEaseInInfluence = sourceEnd.spatialEaseInInfluence
        result[endIndex].temporalBezierMode = .independent
        return result
    }

    static func compositionFrame(localFrame: Int, layerStartFrame: Int) -> Int {
        let (sum, overflow) = localFrame.addingReportingOverflow(layerStartFrame)
        if !overflow { return sum }
        return localFrame >= 0 && layerStartFrame >= 0 ? Int.max : Int.min
    }

    static func localFrame(compositionFrame: Int, layerStartFrame: Int) -> Int {
        let (difference, overflow) = compositionFrame.subtractingReportingOverflow(layerStartFrame)
        if overflow { return compositionFrame >= 0 && layerStartFrame < 0 ? Int.max : 0 }
        return max(difference, 0)
    }

    static func canonicalized(
        _ keyframes: [TimelineKeyframe],
        preferring preferredIDs: Set<UUID> = []
    ) -> [TimelineKeyframe] {
        let groups = Dictionary(grouping: keyframes, by: { "\($0.property)|\($0.frame)" })
        return groups.values.compactMap { group in
            group.sorted { lhs, rhs in
                let lhsPreferred = preferredIDs.contains(lhs.id)
                let rhsPreferred = preferredIDs.contains(rhs.id)
                if lhsPreferred != rhsPreferred { return lhsPreferred }
                return lhs.id.uuidString < rhs.id.uuidString
            }.first
        }.sorted {
            if $0.frame != $1.frame { return $0.frame < $1.frame }
            if $0.property != $1.property { return $0.property < $1.property }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    static func addingKeyframe(
        _ keyframes: [TimelineKeyframe],
        property: String,
        frame: Int,
        values: [Double],
        baselineValues: [Double],
        interpolation: TimelineInterpolation = .easeInOut
    ) -> [TimelineKeyframe] {
        let targetFrame = max(frame, 0)
        var result = canonicalized(keyframes)
        if targetFrame > 0, !result.contains(where: { $0.property == property }) {
            result = TimelineGraphEngine.addKeyframe(
                result,
                property: property,
                frame: 0,
                values: baselineValues,
                interpolation: interpolation
            )
        }
        return TimelineGraphEngine.addKeyframe(
            result,
            property: property,
            frame: targetFrame,
            values: values,
            interpolation: interpolation
        )
    }

    static func resolvedFrameDelta(
        _ keyframes: [TimelineKeyframe],
        ids: Set<UUID>,
        requestedDelta: Int
    ) -> Int {
        let moving = keyframes.filter { ids.contains($0.id) }
        guard !moving.isEmpty, requestedDelta != 0 else { return 0 }

        let minimumFrame = moving.map(\.frame).min() ?? 0
        let maximumFrame = max(moving.map(\.frame).max() ?? 0, 0)
        let lowerBound = -Int64(max(minimumFrame, 0))
        let upperBound = Int64(Int.max) - Int64(maximumFrame)
        let requested = min(max(Int64(requestedDelta), lowerBound), upperBound)
        let movingIDs = Set(moving.map(\.id))
        let occupiedByProperty = Dictionary(
            grouping: keyframes.filter { !movingIDs.contains($0.id) },
            by: \.property
        ).mapValues { Set($0.map(\.frame)) }

        var blockedDeltas = Set<Int64>()
        for keyframe in moving {
            for occupiedFrame in occupiedByProperty[keyframe.property] ?? [] {
                blockedDeltas.insert(Int64(occupiedFrame) - Int64(keyframe.frame))
            }
        }
        guard blockedDeltas.contains(requested) else { return Int(requested) }

        let direction: Int64 = requested >= 0 ? 1 : -1
        let searchLimit = Int64(blockedDeltas.count) + 1
        var distance: Int64 = 1
        while distance <= searchLimit {
            let (forward, forwardOverflow) = requested.addingReportingOverflow(direction * distance)
            if !forwardOverflow, forward >= lowerBound, forward <= upperBound,
               !blockedDeltas.contains(forward) {
                return Int(forward)
            }
            let (backward, backwardOverflow) = requested.subtractingReportingOverflow(direction * distance)
            if !backwardOverflow, backward >= lowerBound, backward <= upperBound,
               !blockedDeltas.contains(backward) {
                return Int(backward)
            }
            distance += 1
        }
        return Int(requested)
    }

    static func moving(
        _ keyframes: [TimelineKeyframe],
        ids: Set<UUID>,
        by requestedDelta: Int
    ) -> [TimelineKeyframe] {
        let movingIDs = Set(keyframes.filter { ids.contains($0.id) }.map(\.id))
        let resolvedDelta = resolvedFrameDelta(keyframes, ids: movingIDs, requestedDelta: requestedDelta)
        guard !movingIDs.isEmpty, resolvedDelta != 0 else {
            return canonicalized(keyframes, preferring: movingIDs)
        }

        var updated = TimelineGraphEngine.offsetKeyframes(
            keyframes,
            ids: movingIDs,
            frameDelta: resolvedDelta,
            valueDelta: 0,
            dimension: 0
        )

        let affectedProperties = Set(keyframes.filter { movingIDs.contains($0.id) }.map(\.property))
        for property in affectedProperties.sorted() {
            updated = TimelineGraphEngine.reflowRovingKeyframes(updated, property: property)
        }
        return canonicalized(updated, preferring: movingIDs)
    }
}
