import Foundation

enum TimelineTrimEdge: Equatable {
    case leading
    case trailing
}

/// Applies project mutations for timeline edit commands without depending on SwiftUI state.
enum TimelineWorkspaceCommandService {
    @discardableResult
    static func trimClip(
        project: inout EditorProject,
        compositionID: UUID,
        id: UUID,
        edge: TimelineTrimEdge,
        to frame: Int
    ) -> Bool {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                  $0.id == id || $0.sourceMediaID == id || $0.clips.contains(where: { $0.id == id })
              }) else { return false }
        let composition = project.compositions[compositionIndex]
        let originalLayer = composition.layers[layerIndex]
        guard TimelineFrameScheduler.canEditLayer(originalLayer.id, in: composition) else { return false }

        var layer = originalLayer
        let originalStartFrame = layer.startFrame
        if (layer.id == id || layer.sourceMediaID == id), layer.clips.isEmpty {
            let originalEnd = layer.endFrame
            switch edge {
            case .leading:
                let newStartFrame = min(max(frame, 0), max(originalEnd - 1, 0))
                layer.rebaseKeyframes(from: originalStartFrame, to: newStartFrame)
                layer.startFrame = newStartFrame
                layer.durationFrames = max(originalEnd - layer.startFrame, 1)
            case .trailing:
                layer.durationFrames = max(frame - layer.startFrame, 1)
            }
            if layer.precompositionID != nil {
                layer.followsPrecompositionDuration = false
            }
        } else if let clipIndex = layer.clips.firstIndex(where: { $0.id == id }) {
            let layerClips = layer.clips
            let clip = layerClips[clipIndex]
            let trimmed: TimelineClip?
            switch edge {
            case .leading:
                trimmed = TimelineEngine.trimStart(clip, to: frame, adjacentClips: layerClips)
            case .trailing:
                trimmed = TimelineEngine.trimEnd(clip, to: frame, adjacentClips: layerClips)
            }
            guard let trimmed else { return false }
            layer.clips[clipIndex] = trimmed
            if compositionID == project.rootCompositionID,
               let projectClipIndex = project.clips.firstIndex(where: { $0.id == id }) {
                project.clips[projectClipIndex] = trimmed
            }
            let first = layer.clips.map(\.startFrame).min() ?? 0
            let last = layer.clips.map(\.endFrame).max() ?? first + 1
            layer.rebaseKeyframes(from: originalStartFrame, to: first)
            layer.startFrame = first
            layer.durationFrames = max(last - first, 1)
        } else {
            return false
        }

        project.compositions[compositionIndex].layers[layerIndex] = layer
        return true
    }

    @discardableResult
    static func moveClip(
        project: inout EditorProject,
        compositionID: UUID,
        id: UUID,
        to startFrame: Int
    ) -> Bool {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                  $0.id == id || $0.sourceMediaID == id || $0.clips.contains(where: { $0.id == id })
              }) else { return false }
        let composition = project.compositions[compositionIndex]
        let originalLayer = composition.layers[layerIndex]
        guard TimelineFrameScheduler.canEditLayer(originalLayer.id, in: composition) else { return false }

        let isLayerTarget = originalLayer.id == id || originalLayer.sourceMediaID == id
        if isLayerTarget {
            if project.compositions[compositionIndex].layers[layerIndex].clips.isEmpty {
                project.compositions[compositionIndex].layers[layerIndex].startFrame = max(startFrame, 0)
            } else {
                let currentStart = project.compositions[compositionIndex].layers[layerIndex].clips.map(\.startFrame).min() ?? 0
                let delta = max(startFrame, 0) - currentStart
                project.compositions[compositionIndex].layers[layerIndex].clips = project.compositions[compositionIndex].layers[layerIndex].clips.map {
                    TimelineEngine.move($0, by: delta)
                }
                if compositionID == project.rootCompositionID {
                    let updatedByID = Dictionary(uniqueKeysWithValues: project.compositions[compositionIndex].layers[layerIndex].clips.map { ($0.id, $0) })
                    project.clips = project.clips.map { updatedByID[$0.id] ?? $0 }
                }
            }
        } else if let clipIndex = project.compositions[compositionIndex].layers[layerIndex].clips.firstIndex(where: { $0.id == id }) {
            let layerClips = project.compositions[compositionIndex].layers[layerIndex].clips
            let clip = layerClips[clipIndex]
            guard let moved = TimelineEngine.move(clip, to: startFrame, adjacentClips: layerClips) else { return false }
            project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex] = moved
            if compositionID == project.rootCompositionID,
               let projectClipIndex = project.clips.firstIndex(where: { $0.id == id }) {
                project.clips[projectClipIndex] = moved
            }
        } else {
            return false
        }

        let layerClips = project.compositions[compositionIndex].layers[layerIndex].clips
        if !layerClips.isEmpty {
            let first = layerClips.map(\.startFrame).min() ?? 0
            let last = layerClips.map(\.endFrame).max() ?? first + 1
            project.compositions[compositionIndex].layers[layerIndex].startFrame = first
            project.compositions[compositionIndex].layers[layerIndex].durationFrames = max(last - first, 1)
        }
        return true
    }

    @discardableResult
    static func reorderLayer(
        project: inout EditorProject,
        compositionID: UUID,
        sourceID: UUID,
        before targetID: UUID
    ) -> Bool {
        guard sourceID != targetID,
              let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }) else { return false }
        let composition = project.compositions[compositionIndex]
        func isAudioLayer(_ layer: TimelineLayer) -> Bool {
            guard let mediaID = layer.sourceMediaID,
                  let asset = project.media.first(where: { $0.id == mediaID }) else { return false }
            return asset.kind == .audio
        }
        guard let sourceLayer = composition.layers.first(where: { $0.id == sourceID || $0.sourceMediaID == sourceID }),
              let targetLayer = composition.layers.first(where: { $0.id == targetID || $0.sourceMediaID == targetID }),
              TimelineFrameScheduler.canEditLayer(sourceLayer.id, in: composition),
              TimelineFrameScheduler.canEditLayer(targetLayer.id, in: composition),
              sourceLayer.parentLayerID == targetLayer.parentLayerID,
              isAudioLayer(sourceLayer) == isAudioLayer(targetLayer) else { return false }
        let displaySortedLayers = composition.layers.enumerated().sorted {
            if $0.element.trackIndex != $1.element.trackIndex {
                return $0.element.trackIndex > $1.element.trackIndex
            }
            return $0.offset < $1.offset
        }.map(\.element)
        let displayOrder = displaySortedLayers.map(\.id)
        guard let destinationIndex = TimelineEngine.insertionIndex(
            before: targetLayer.id,
            movingLayerID: sourceLayer.id,
            in: displayOrder
        ) else { return false }
        let reordered = TimelineEngine.reorderLayers(
            composition.layers,
            displayOrder: displayOrder,
            movingLayerID: sourceLayer.id,
            toIndex: destinationIndex
        )
        guard reordered != composition.layers else { return false }
        project.compositions[compositionIndex].layers = reordered
        return true
    }
    @discardableResult
    static func addElement(
        project: inout EditorProject,
        source: TimelineLayerSource,
        name: String,
        compositionID: UUID?,
        atFrame: Int
    ) -> UUID? {
        TimelineGraphEngine.addElement(
            to: &project,
            source: source,
            name: name,
            compositionID: compositionID,
            atFrame: atFrame
        )
    }

    @discardableResult
    static func parentLayers(
        project: inout EditorProject,
        childLayerIDs: Set<UUID>,
        parentLayerID: UUID,
        compositionID: UUID?
    ) -> Bool {
        TimelineGraphEngine.parentLayers(
            in: &project,
            childLayerIDs: childLayerIDs,
            to: parentLayerID,
            compositionID: compositionID
        )
    }

    static func unparentLayers(
        project: inout EditorProject,
        layerIDs: Set<UUID>,
        compositionID: UUID?
    ) {
        TimelineGraphEngine.unparentLayers(
            in: &project,
            layerIDs: layerIDs,
            compositionID: compositionID
        )
    }

    @discardableResult
    static func groupLayers(
        project: inout EditorProject,
        layerIDs: Set<UUID>,
        compositionID: UUID?
    ) -> UUID? {
        TimelineGraphEngine.groupLayers(
            in: &project,
            selectedLayerIDs: layerIDs,
            compositionID: compositionID
        )
    }

    @discardableResult
    static func ungroupLayer(
        project: inout EditorProject,
        layerID: UUID,
        compositionID: UUID?
    ) -> Bool {
        TimelineGraphEngine.ungroupLayers(
            in: &project,
            groupLayerID: layerID,
            compositionID: compositionID
        )
    }

    @discardableResult
    static func precomposeLayers(
        project: inout EditorProject,
        layerIDs: Set<UUID>,
        name: String,
        compositionID: UUID?,
        matteMode: TimelineMatteMode? = nil,
        excludeTopLayer: Bool = false
    ) -> UUID? {
        TimelineGraphEngine.precomposeProject(
            &project,
            selectedLayerIDs: layerIDs,
            name: name,
            compositionID: compositionID,
            matteMode: matteMode,
            excludeTopLayer: excludeTopLayer
        )
    }

    static func duplicateLayers(
        project: inout EditorProject,
        assets: [MediaAsset],
        compositionID: UUID
    ) -> [UUID] {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }) else {
            return []
        }
        let compositionSnapshot = project.compositions[compositionIndex]
        var duplicatedIDs: [UUID] = []

        for asset in assets {
            guard let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                $0.id == asset.id || $0.sourceMediaID == asset.id
            }),
            TimelineFrameScheduler.canEditLayer(
                project.compositions[compositionIndex].layers[layerIndex].id,
                in: compositionSnapshot
            ) else { continue }

            var copy = project.compositions[compositionIndex].layers[layerIndex]
            copy.id = UUID()
            copy.regenerateKeyframeIDs()
            copy.name += " Copy"
            let occupiedTracks = Set(project.compositions[compositionIndex].layers.map(\.trackIndex))
            let duplicatesAudio = copy.sourceMediaID.flatMap { mediaID in
                project.media.first(where: { $0.id == mediaID })?.kind == .audio ? mediaID : nil
            } != nil
            copy.trackIndex = duplicatesAudio
                ? TimelineEngine.nextAvailableAudioTrackIndex(occupied: occupiedTracks)
                : TimelineEngine.nextAvailableTrackIndex(occupied: occupiedTracks)
            let frameOffset = max(project.frameRate, 1)
            copy.startFrame = TimelineEngine.destinationFrame(startFrame: copy.startFrame, offset: frameOffset)

            if copy.source == .media, let sourceID = copy.sourceMediaID,
               let source = project.media.first(where: { $0.id == sourceID }) {
                var duplicate = source
                duplicate.id = UUID()
                duplicate.originalName += " Copy"
                project.media.append(duplicate)
                copy.id = duplicate.id
                copy.sourceMediaID = duplicate.id
                copy.clips = copy.clips.map { clip in
                    var segment = clip
                    segment.id = UUID()
                    segment.mediaID = duplicate.id
                    segment.trackIndex = copy.trackIndex
                    return TimelineEngine.move(segment, by: frameOffset)
                }
                if compositionID == project.rootCompositionID {
                    project.clips.append(contentsOf: copy.clips)
                }
            } else {
                copy.clips = copy.clips.map { clip in
                    var segment = clip
                    segment.id = UUID()
                    segment.trackIndex = copy.trackIndex
                    return TimelineEngine.move(segment, by: frameOffset)
                }
            }

            project.compositions[compositionIndex].layers.append(copy)
            duplicatedIDs.append(copy.sourceMediaID ?? copy.id)
        }

        project.compositions[compositionIndex].layers = TimelineComposition.stableTrackOrder(
            project.compositions[compositionIndex].layers
        )
        return duplicatedIDs
    }

    @discardableResult
    static func updateLayer(
        project: inout EditorProject,
        compositionID: UUID,
        layerID: UUID,
        mutation: (inout TimelineLayer) -> Void
    ) -> Bool {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                  $0.id == layerID || $0.sourceMediaID == layerID
              }) else { return false }
        mutation(&project.compositions[compositionIndex].layers[layerIndex])
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        return true
    }

    @discardableResult
    static func applyClipOperation(
        project: inout EditorProject,
        assetIDs: Set<UUID>,
        compositionID: UUID,
        operation: ([TimelineClip]) -> [TimelineClip]
    ) -> Bool {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }) else {
            return false
        }
        let composition = project.compositions[compositionIndex]
        let selectedLayers = composition.layers.filter {
            (assetIDs.contains($0.id) || $0.sourceMediaID.map(assetIDs.contains) == true) &&
            TimelineFrameScheduler.canEditLayer($0.id, in: composition)
        }
        guard !selectedLayers.isEmpty else { return false }
        let editableLayerIDs = Set(selectedLayers.map(\.id))

        let clips = selectedLayers.flatMap { layer -> [TimelineClip] in
            if layer.clips.isEmpty {
                return [TimelineClip(
                    id: layer.id,
                    mediaID: layer.id,
                    trackIndex: layer.trackIndex,
                    startFrame: layer.startFrame,
                    durationFrames: layer.durationFrames
                )]
            }
            return layer.clips
        }
        let updatedByID = Dictionary(uniqueKeysWithValues: operation(clips).map { ($0.id, $0) })

        for layerIndex in project.compositions[compositionIndex].layers.indices
        where editableLayerIDs.contains(project.compositions[compositionIndex].layers[layerIndex].id) {
            let layerID = project.compositions[compositionIndex].layers[layerIndex].id
            if project.compositions[compositionIndex].layers[layerIndex].clips.isEmpty {
                if let synthetic = updatedByID[layerID] {
                    project.compositions[compositionIndex].layers[layerIndex].startFrame = synthetic.startFrame
                }
            } else {
                project.compositions[compositionIndex].layers[layerIndex].clips = project.compositions[compositionIndex].layers[layerIndex].clips.map {
                    updatedByID[$0.id] ?? $0
                }
            }
            let layerClips = project.compositions[compositionIndex].layers[layerIndex].clips
            if !layerClips.isEmpty {
                let first = layerClips.map(\.startFrame).min() ?? 0
                let last = layerClips.map(\.endFrame).max() ?? first + 1
                project.compositions[compositionIndex].layers[layerIndex].startFrame = first
                project.compositions[compositionIndex].layers[layerIndex].durationFrames = max(last - first, 1)
            }
        }

        if compositionID == project.rootCompositionID {
            project.clips = project.clips.map { updatedByID[$0.id] ?? $0 }
        }
        return true
    }

}
