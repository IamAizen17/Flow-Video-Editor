import Foundation

struct PreviewLayerSnapshot: Equatable, Sendable {
    let id: UUID
    let fingerprint: Int
    let startFrame: Int
    let endFrame: Int
    let precompositionID: UUID?
}

struct PreviewCompositionSnapshot: Sendable {
    let id: UUID
    let revision: Int
    let width: Int
    let height: Int
    let frameRate: Int
    let durationFrames: Int
    let layers: [PreviewLayerSnapshot]

    init(_ composition: TimelineComposition) {
        id = composition.id
        revision = composition.revision
        width = composition.width
        height = composition.height
        frameRate = composition.frameRate
        durationFrames = composition.durationFrames
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        layers = composition.layers.map { layer in
            let fingerprint = (try? encoder.encode(layer))?.hashValue ?? 0
            return PreviewLayerSnapshot(
                id: layer.id,
                fingerprint: fingerprint,
                startFrame: layer.startFrame,
                endFrame: layer.endFrame,
                precompositionID: layer.precompositionID
            )
        }
    }
}

struct PreviewCompositionRevisionChange: Sendable {
    let compositionID: UUID
    let fromRevision: Int
    let toRevision: Int
    let dirtyRanges: [Range<Int>]
}

@MainActor
enum PreviewCompositionDiff {
    static func revisionChanges(
        from previous: [UUID: PreviewCompositionSnapshot],
        to current: [UUID: PreviewCompositionSnapshot]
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
                for layer in composition.layers where layer.precompositionID.map(changedIDs.contains) == true {
                    dirtyIndex.markDirty(
                        compositionID: composition.id,
                        frames: max(layer.startFrame, 0)..<max(layer.endFrame, max(layer.startFrame, 0) + 1),
                        affectedLayerIDs: [layer.id]
                    )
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
