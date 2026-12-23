import Foundation

/// Computes deterministic visual/audio track order and parent-child presentation state.
enum TimelineLayerHierarchy {
    static func orderedMedia(
        media: [MediaAsset],
        clips: [TimelineClip],
        parentIDs: [UUID: UUID],
        collapsedLayerIDs: Set<UUID>
    ) -> [MediaAsset] {
        let trackByMediaID = Dictionary(grouping: clips, by: \.mediaID).mapValues { group in
            group.map(\.trackIndex).max() ?? Int.min
        }
        let storedOrder = Dictionary(uniqueKeysWithValues: media.enumerated().map { ($0.element.id, $0.offset) })
        let sortByTrack: (MediaAsset, MediaAsset) -> Bool = { leftAsset, rightAsset in
            let left = trackByMediaID[leftAsset.id] ?? Int.min
            let right = trackByMediaID[rightAsset.id] ?? Int.min
            if left != right { return left > right }
            return (storedOrder[leftAsset.id] ?? 0) < (storedOrder[rightAsset.id] ?? 0)
        }
        let orderedVisual = media.filter { $0.kind != .audio }.sorted(by: sortByTrack)
        let orderedAudio = media.filter { $0.kind == .audio }.sorted(by: sortByTrack)
        let allLayers = orderedVisual + orderedAudio
        let layersByID = Dictionary(uniqueKeysWithValues: allLayers.map { ($0.id, $0) })
        var childrenByParent: [UUID: [MediaAsset]] = [:]
        for child in allLayers {
            guard let parentID = parentIDs[child.id],
                  let parent = layersByID[parentID],
                  (child.kind == .audio) == (parent.kind == .audio) else { continue }
            childrenByParent[parentID, default: []].append(child)
        }

        var ordered: [MediaAsset] = []
        var visited = Set<UUID>()
        func append(_ asset: MediaAsset) {
            guard visited.insert(asset.id).inserted else { return }
            ordered.append(asset)
            guard !collapsedLayerIDs.contains(asset.id) else { return }
            for child in (childrenByParent[asset.id] ?? []).sorted(by: sortByTrack) {
                append(child)
            }
        }

        func isHiddenByCollapsedAncestor(_ layerID: UUID) -> Bool {
            var ancestorID = parentIDs[layerID]
            var visitedAncestors: Set<UUID> = [layerID]
            while let currentID = ancestorID, visitedAncestors.insert(currentID).inserted {
                if collapsedLayerIDs.contains(currentID) {
                    return true
                }
                ancestorID = parentIDs[currentID]
            }
            return false
        }

        for asset in allLayers where parentIDs[asset.id] == nil {
            append(asset)
        }
        // Preserve deterministic recovery for orphaned/cyclic hierarchies without
        // reintroducing descendants hidden by a collapsed ancestor.
        for asset in allLayers where !visited.contains(asset.id) && !isHiddenByCollapsedAncestor(asset.id) {
            append(asset)
        }
        return ordered
    }

    static func depth(of layerID: UUID, parentIDs: [UUID: UUID]) -> Int {
        var depth = 0
        var parentID = parentIDs[layerID]
        var visited: Set<UUID> = [layerID]
        while let currentID = parentID, visited.insert(currentID).inserted {
            depth += 1
            parentID = parentIDs[currentID]
        }
        return depth
    }

    static func hasChildren(_ layerID: UUID, parentIDs: [UUID: UUID]) -> Bool {
        parentIDs.values.contains(layerID)
    }
}
