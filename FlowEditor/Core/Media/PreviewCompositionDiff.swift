import Foundation

struct PreviewCompositionRevisionChange: Sendable {
    let compositionID: UUID
    let fromRevision: Int
    let toRevision: Int
    let dirtyRanges: [Range<Int>]
}

@MainActor
enum PreviewCompositionDiff {
    static func revisionChanges(
        from previous: [UUID: TimelineComposition],
        to current: [UUID: TimelineComposition]
    ) -> [PreviewCompositionRevisionChange] {
        let changedIDs = Set(current.compactMap { id, composition -> UUID? in
            guard let old = previous[id] else { return nil }
            return old.revision != composition.revision || old.layers != composition.layers ||
                old.width != composition.width || old.height != composition.height ||
                old.frameRate != composition.frameRate || old.durationFrames != composition.durationFrames
                ? id
                : nil
        })

        return current.values.compactMap { composition in
            guard let old = previous[composition.id],
                  changedIDs.contains(composition.id) else { return nil }
            let dirtyIndex = PreviewDirtyRangeIndex()
            if old.width != composition.width ||
                old.height != composition.height ||
                old.frameRate != composition.frameRate ||
                old.durationFrames != composition.durationFrames {
                dirtyIndex.markDirty(
                    compositionID: composition.id,
                    frames: 0..<max(composition.durationFrames, old.durationFrames)
                )
            } else {
                let oldLayers = Dictionary(uniqueKeysWithValues: old.layers.map { ($0.id, $0) })
                let newLayers = Dictionary(uniqueKeysWithValues: composition.layers.map { ($0.id, $0) })
                let layerIDs = Set(oldLayers.keys).union(newLayers.keys)
                for layerID in layerIDs where oldLayers[layerID] != newLayers[layerID] {
                    let oldLayer = oldLayers[layerID]
                    let newLayer = newLayers[layerID]
                    let lower = min(oldLayer?.startFrame ?? newLayer?.startFrame ?? 0,
                                    newLayer?.startFrame ?? oldLayer?.startFrame ?? 0)
                    let upper = max(oldLayer?.endFrame ?? lower + 1,
                                    newLayer?.endFrame ?? lower + 1)
                    dirtyIndex.markDirty(
                        compositionID: composition.id,
                        frames: max(lower, 0)..<max(upper, max(lower, 0) + 1),
                        affectedLayerIDs: [layerID]
                    )
                }
                if dirtyIndex.ranges(for: composition.id).isEmpty {
                    for layer in composition.layers where layer.precompositionID.map(changedIDs.contains) == true {
                        dirtyIndex.markDirty(
                            compositionID: composition.id,
                            frames: max(layer.startFrame, 0)..<max(layer.endFrame, max(layer.startFrame, 0) + 1),
                            affectedLayerIDs: [layer.id]
                        )
                    }
                }
                if dirtyIndex.ranges(for: composition.id).isEmpty {
                    dirtyIndex.markDirty(
                        compositionID: composition.id,
                        frames: 0..<max(composition.durationFrames, 1)
                    )
                }
            }
            return PreviewCompositionRevisionChange(
                compositionID: composition.id,
                fromRevision: old.revision,
                toRevision: composition.revision,
                dirtyRanges: dirtyIndex.consume(for: composition.id).map(\.frames)
            )
        }
    }
}
