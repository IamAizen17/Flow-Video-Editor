import Foundation

struct TimelineSourceFrameSample: Equatable {
    let lowerFrame: Int
    let upperFrame: Int
    let blendFraction: Double
}

enum TimelineFrameScheduler {
    static func nestedCompositionFrame(parentLocalFrame: Int, parentFrameRate: Int, nestedFrameRate: Int, nestedDurationFrames: Int) -> Int {
        let parentTime = TimelineTimebase.seconds(for: max(parentLocalFrame, 0), frameRate: parentFrameRate)
        let nestedFrame = TimelineTimebase.frame(for: parentTime, frameRate: nestedFrameRate)
        return min(nestedFrame, max(nestedDurationFrames - 1, 0))
    }

    static func parentCompositionFrame(nestedFrame: Int, parentFrameRate: Int, nestedFrameRate: Int) -> Int {
        let nestedTime = TimelineTimebase.seconds(for: max(nestedFrame, 0), frameRate: nestedFrameRate)
        return TimelineTimebase.frame(for: nestedTime, frameRate: parentFrameRate)
    }

    static func descendantLayerIDs(in composition: TimelineComposition, of rootIDs: Set<UUID>) -> Set<UUID> {
        var included = rootIDs
        var frontier = rootIDs
        while !frontier.isEmpty {
            let children = composition.layers
                .filter { layer in
                    guard let parentID = layer.parentLayerID else { return false }
                    return frontier.contains(parentID) && !included.contains(layer.id)
                }
                .map(\.id)
            included.formUnion(children)
            frontier = Set(children)
        }
        return included
    }

    static func soloIncludedLayerIDs(
        in composition: TimelineComposition,
        soloLayerID: UUID?,
        includeAdjustmentDependencies: Bool = true
    ) -> Set<UUID>? {
        var roots = Set(composition.layers.filter { $0.isSolo == true }.map(\.id))
        if let soloLayerID {
            guard composition.layers.contains(where: { $0.id == soloLayerID }) else { return [] }
            roots.insert(soloLayerID)
        }
        guard !roots.isEmpty else { return nil }
        var included = descendantLayerIDs(in: composition, of: roots)
        if includeAdjustmentDependencies {
            let adjustmentTrackIndices = composition.layers
                .filter { included.contains($0.id) && $0.source == .adjustment }
                .map(\.trackIndex)
            for layer in composition.layers where adjustmentTrackIndices.contains(where: { layer.trackIndex < $0 }) {
                included.insert(layer.id)
            }
        }
        return included
    }

    static func lockedLayerIDs(in composition: TimelineComposition) -> Set<UUID> {
        let lockedRoots = Set(composition.layers.filter(\.isLocked).map(\.id))
        return descendantLayerIDs(in: composition, of: lockedRoots)
    }

    static func canEditLayer(_ id: UUID, in composition: TimelineComposition) -> Bool {
        composition.layers.contains(where: { $0.id == id }) && !lockedLayerIDs(in: composition).contains(id)
    }

    static func canEditLayers(_ ids: Set<UUID>, in composition: TimelineComposition) -> Bool {
        !ids.isEmpty && ids.allSatisfy { canEditLayer($0, in: composition) }
    }

    static func hierarchyIsValid(in composition: TimelineComposition) -> Bool {
        guard Set(composition.layers.map(\.id)).count == composition.layers.count else { return false }
        let byID = Dictionary(uniqueKeysWithValues: composition.layers.map { ($0.id, $0) })
        for layer in composition.layers {
            if let parentID = layer.parentLayerID {
                guard parentID != layer.id, let parent = byID[parentID],
                      parent.source == .group || parent.source == .null else { return false }
            }
            if let matteID = layer.matteSourceLayerID {
                guard matteID != layer.id, byID[matteID] != nil else { return false }
            }
            var visited: Set<UUID> = [layer.id]
            var next = layer.parentLayerID
            while let id = next {
                guard visited.insert(id).inserted, let parent = byID[id] else { return false }
                next = parent.parentLayerID
            }
        }
        return true
    }

    static func visibleLayerIDs(in composition: TimelineComposition) -> Set<UUID> {
        let layersByID = Dictionary(uniqueKeysWithValues: composition.layers.map { ($0.id, $0) })
        return Set(composition.layers.compactMap { layer -> UUID? in
            var current: TimelineLayer? = layer
            var visited = Set<UUID>()
            while let item = current {
                guard visited.insert(item.id).inserted, item.isVisible else { return nil }
                guard let parentID = item.parentLayerID else { return layer.id }
                current = layersByID[parentID]
                if current == nil { return nil }
            }
            return nil
        })
    }

    static func activeLayers(
        in composition: TimelineComposition,
        at frame: Int,
        excluding excludedLayerIDs: Set<UUID> = [],
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> [TimelineLayer] {
        let soloIncludedIDs = soloIncludedLayerIDs(in: composition, soloLayerID: soloLayerID)
        let hiddenIDs = hiddenLayerID.map { descendantLayerIDs(in: composition, of: [$0]) } ?? []
        let visibleIDs = visibleLayerIDs(in: composition)
        return composition.layers.enumerated()
            .filter {
                let layer = $0.element
                return visibleIDs.contains(layer.id) &&
                    !excludedLayerIDs.contains(layer.id) &&
                    (soloIncludedIDs == nil || soloIncludedIDs!.contains(layer.id)) &&
                    !hiddenIDs.contains(layer.id) &&
                    frame >= layer.startFrame &&
                    frame < layer.endFrame &&
                    (layer.clips.isEmpty || layer.clips.contains { frame >= $0.startFrame && frame < $0.endFrame })
            }
            .sorted {
                if $0.element.trackIndex != $1.element.trackIndex {
                    return $0.element.trackIndex < $1.element.trackIndex
                }
                return $0.offset < $1.offset
            }
            .map(\.element)
    }

    static func sourceFrame(for layer: TimelineLayer, at compositionFrame: Int) -> Int? {
        sourceFrameSample(for: layer, at: compositionFrame)?.lowerFrame
    }

    static func sourceFrameSample(
        for layer: TimelineLayer,
        at compositionFrame: Int,
        compiledTimeRemapEvaluator: TimelineGraphEngine.Evaluator? = nil
    ) -> TimelineSourceFrameSample? {
        let localFrame = compositionFrame - layer.startFrame
        guard localFrame >= 0 else { return nil }

        let clip = layer.clips.first(where: {
            compositionFrame >= $0.startFrame && compositionFrame < $0.endFrame
        })
        if !layer.clips.isEmpty && clip == nil { return nil }

        let baseFrame: Int?
        if let clip {
            baseFrame = clip.sourceFrame(atDestinationOffset: compositionFrame - clip.startFrame)
        } else {
            baseFrame = localFrame
        }
        guard let baseFrame else { return nil }

        guard let remap = layer.timeRemapKeyframes, !remap.isEmpty else {
            return TimelineSourceFrameSample(lowerFrame: baseFrame, upperFrame: baseFrame, blendFraction: 0)
        }

        let evaluated = (compiledTimeRemapEvaluator ?? TimelineGraphEngine.makeEvaluator(
            keyframes: remap,
            property: "timeRemap",
            fallback: [Double(baseFrame)]
        )).value(at: Double(localFrame))
        guard let sourceValue = evaluated.first, sourceValue.isFinite, sourceValue > -Double(Int.max - 1), sourceValue < Double(Int.max - 1) else {
            return nil
        }
        let maximumSourceFrame: Int
        if let sourceDurationFrames = clip?.sourceDurationFrames {
            maximumSourceFrame = max(sourceDurationFrames - 1, 0)
        } else {
            maximumSourceFrame = Int.max - 2
        }
        let boundedSourceFrame = min(max(sourceValue, 0), Double(maximumSourceFrame))
        if layer.timeRemapInterpolation == .frameBlend {
            let lower = min(max(Int(floor(boundedSourceFrame)), 0), maximumSourceFrame)
            let upper = min(lower + 1, maximumSourceFrame)
            return TimelineSourceFrameSample(
                lowerFrame: lower,
                upperFrame: upper,
                blendFraction: upper == lower ? 0 : boundedSourceFrame - Double(lower)
            )
        }
        let nearest = min(max(Int((boundedSourceFrame + 1e-7).rounded()), 0), maximumSourceFrame)
        return TimelineSourceFrameSample(lowerFrame: nearest, upperFrame: nearest, blendFraction: 0)
    }
}
