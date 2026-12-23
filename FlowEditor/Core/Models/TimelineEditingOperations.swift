import Foundation

enum TimelineEngine {
    static func nextAvailableTrackIndex(occupied: Set<Int>) -> Int {
        if let maximum = occupied.max(), maximum < Int.max {
            return max(maximum + 1, 0)
        }
        var candidate = 0
        while occupied.contains(candidate), candidate < Int.max {
            candidate += 1
        }
        return candidate
    }

    static func nextAvailableAudioTrackIndex(occupied: Set<Int>) -> Int {
        guard let minimum = occupied.min() else { return 0 }
        if minimum > Int.min { return minimum - 1 }
        var candidate = -1
        while occupied.contains(candidate), candidate > Int.min {
            candidate -= 1
        }
        return candidate
    }

    static func ensureClips(
        media: [MediaAsset],
        existing: [TimelineClip],
        frameRate: Int,
        defaultDurationFrames: Int,
        startFrame: Int = 0,
        reservedTrackIndices: Set<Int> = []
    ) -> [TimelineClip] {
        let fps = TimelineTimebase.normalizedFrameRate(frameRate)
        let duration = max(defaultDurationFrames, fps)
        let validMediaIDs = Set(media.map(\.id))
        let retained = existing.filter { validMediaIDs.contains($0.mediaID) }
        let grouped = Dictionary(grouping: retained, by: \.mediaID)
        var occupied = reservedTrackIndices.union(retained.map(\.trackIndex))

        return media.flatMap { asset -> [TimelineClip] in
            guard let existingClips = grouped[asset.id], !existingClips.isEmpty else {
                let trackIndex = nextAvailableTrackIndex(occupied: occupied)
                occupied.insert(trackIndex)
                return [TimelineClip(
                    mediaID: asset.id,
                    trackIndex: trackIndex,
                    startFrame: max(startFrame, 0),
                    durationFrames: duration
                )]
            }
            return existingClips.map { clip in
                var normalized = clip
                normalized.durationFrames = max(normalized.durationFrames, 1)
                normalized.playbackRate = normalized.playbackRate.isFinite
                    ? min(max(normalized.playbackRate, 0.05), 16)
                    : 1
                return normalized
            }
        }
    }

    static func toggleMarker(_ markers: [TimelineMarker], at frame: Int) -> [TimelineMarker] {
        let target = max(frame, 0)
        if markers.contains(where: { $0.frame == target }) {
            return markers.filter { $0.frame != target }.sorted { $0.frame < $1.frame }
        }
        return (markers + [TimelineMarker(frame: target)]).sorted { $0.frame < $1.frame }
    }

    static func isPreviewFrameFresh(renderedFrame: Int, playheadFrame: Int, frameRate: Int) -> Bool {
        guard renderedFrame >= 0, renderedFrame <= playheadFrame else { return false }
        return playheadFrame - renderedFrame <= max(frameRate / 15, 1)
    }

    static func timelineDurationFrames(for composition: TimelineComposition, minimumFrames: Int = 0) -> Int {
        let layerEnd = composition.layers.map(\.endFrame).max() ?? 0
        let clipEnd = composition.layers.flatMap(\.clips).map(\.endFrame).max() ?? 0
        return max(max(composition.durationFrames, layerEnd), max(clipEnd, max(minimumFrames, 1)))
    }

    static func insertionIndex(before targetID: UUID, movingLayerID: UUID, in displayOrder: [UUID]) -> Int? {
        guard let sourceIndex = displayOrder.firstIndex(of: movingLayerID),
              let targetIndex = displayOrder.firstIndex(of: targetID) else { return nil }
        return targetIndex - (sourceIndex < targetIndex ? 1 : 0)
    }

    static func reorderLayers(
        _ layers: [TimelineLayer],
        displayOrder: [UUID],
        movingLayerID: UUID,
        toIndex destinationIndex: Int
    ) -> [TimelineLayer] {
        let layerIDs = Set(layers.map(\.id))
        var order = displayOrder.filter { layerIDs.contains($0) }
        guard order.count == layers.count,
              let sourceIndex = order.firstIndex(of: movingLayerID) else { return layers }
        let movedID = order.remove(at: sourceIndex)
        order.insert(movedID, at: min(max(destinationIndex, 0), order.count))
        let trackIndices = Dictionary(uniqueKeysWithValues: order.enumerated().map {
            ($0.element, order.count - $0.offset - 1)
        })
        return layers.map { layer in
            var updated = layer
            guard let trackIndex = trackIndices[layer.id] else { return updated }
            updated.trackIndex = trackIndex
            updated.clips = layer.clips.map { clip in
                var updatedClip = clip
                updatedClip.trackIndex = trackIndex
                return updatedClip
            }
            return updated
        }.sorted { $0.trackIndex < $1.trackIndex }
    }

    static func destinationFrame(startFrame: Int, offset: Int) -> Int {
        let (result, overflow) = max(startFrame, 0).addingReportingOverflow(offset)
        if overflow { return offset >= 0 ? Int.max : 0 }
        return max(result, 0)
    }

    static func move(_ clip: TimelineClip, to startFrame: Int) -> TimelineClip {
        var moved = clip
        moved.startFrame = max(startFrame, 0)
        return moved
    }

    static func move(_ clip: TimelineClip, by offset: Int) -> TimelineClip {
        move(clip, to: destinationFrame(startFrame: clip.startFrame, offset: offset))
    }

    static func move(
        _ clip: TimelineClip,
        to startFrame: Int,
        adjacentClips: [TimelineClip],
        allowsOverlap: Bool = false
    ) -> TimelineClip? {
        guard !allowsOverlap else { return move(clip, to: startFrame) }
        let siblings = adjacentClips.filter { $0.id != clip.id }
        guard !siblings.contains(where: {
            $0.startFrame < clip.endFrame && $0.endFrame > clip.startFrame
        }) else { return nil }

        let previousEnd = siblings
            .filter { $0.endFrame <= clip.startFrame }
            .map(\.endFrame)
            .max() ?? 0
        let nextStart = siblings
            .filter { $0.startFrame >= clip.endFrame }
            .map(\.startFrame)
            .min() ?? Int.max
        let minimumStart = max(previousEnd, 0)
        let (maximumStart, overflow) = nextStart.subtractingReportingOverflow(max(clip.durationFrames, 1))
        guard !overflow else { return nil }
        let upperBound = max(maximumStart, 0)
        guard upperBound >= minimumStart else { return nil }
        return move(clip, to: min(max(startFrame, minimumStart), upperBound))
    }

    static func trimStart(
        _ clip: TimelineClip,
        to frame: Int,
        adjacentClips: [TimelineClip] = [],
        allowsOverlap: Bool = false
    ) -> TimelineClip? {
        let previousBoundary = allowsOverlap ? 0 : (adjacentClips
            .filter { $0.id != clip.id && $0.startFrame < clip.startFrame }
            .map(\.endFrame)
            .max() ?? 0)
        let newStartFrame = max(max(frame, 0), previousBoundary)
        guard newStartFrame >= clip.minimumStartFrame,
              newStartFrame < clip.endFrame else { return nil }
        let destinationDelta = newStartFrame - clip.startFrame
        if destinationDelta < 0, clip.reversesPlayback, clip.sourceDurationFrames == nil {
            return nil
        }
        guard let sourcePosition = clip.sourcePosition(atSignedDestinationOffset: destinationDelta) else {
            return nil
        }

        var trimmed = clip
        trimmed.startFrame = newStartFrame
        trimmed.sourceStartFrame = sourcePosition.frame
        trimmed.sourceFramePhase = sourcePosition.phase
        let requestedDuration = clip.endFrame - newStartFrame
        trimmed.durationFrames = requestedDuration
        if trimmed.sourceDurationFrames != nil {
            trimmed.durationFrames = min(requestedDuration, trimmed.maximumSourceBoundedDurationFrames)
        } else if destinationDelta >= 0 {
            trimmed.durationFrames = min(requestedDuration, max(clip.durationFrames - destinationDelta, 0))
        }
        guard trimmed.durationFrames > 0 else { return nil }
        return trimmed
    }

    static func trimEnd(
        _ clip: TimelineClip,
        to frame: Int,
        adjacentClips: [TimelineClip] = [],
        allowsOverlap: Bool = false
    ) -> TimelineClip? {
        let nextBoundary = allowsOverlap ? Int.max : (adjacentClips
            .filter { $0.id != clip.id && $0.startFrame > clip.startFrame }
            .map(\.startFrame)
            .min() ?? Int.max)
        let boundedFrame = min(frame, nextBoundary)
        let (newDuration, overflow) = boundedFrame.subtractingReportingOverflow(max(clip.startFrame, 0))
        guard !overflow, newDuration > 0 else { return nil }
        if newDuration > clip.durationFrames,
           clip.sourceDurationFrames == nil,
           !clip.reversesPlayback,
           !clip.holdsSourceFrame {
            return nil
        }

        let boundedDuration = min(newDuration, clip.maximumSourceBoundedDurationFrames)
        guard boundedDuration > 0 else { return nil }
        var trimmed = clip
        trimmed.durationFrames = boundedDuration
        return trimmed
    }

    static func split(_ clip: TimelineClip, at frame: Int) -> (TimelineClip, TimelineClip)? {
        guard frame > clip.startFrame, frame < clip.endFrame else { return nil }
        let (leftDuration, overflow) = frame.subtractingReportingOverflow(max(clip.startFrame, 0))
        guard !overflow, leftDuration > 0,
              leftDuration <= clip.maximumPlayableDurationFrames,
              let rightSourcePosition = clip.sourcePosition(atSignedDestinationOffset: leftDuration) else { return nil }

        var left = clip
        left.durationFrames = leftDuration
        var right = clip
        right.id = UUID()
        right.startFrame = frame
        right.sourceStartFrame = rightSourcePosition.frame
        right.sourceFramePhase = rightSourcePosition.phase
        let remainingDuration = max(clip.durationFrames - leftDuration, 0)
        right.durationFrames = min(remainingDuration, right.maximumPlayableDurationFrames)
        guard right.durationFrames > 0 else { return nil }
        return (left, right)
    }

    static func splitClipIntoNewLayer(_ clipID: UUID, at frame: Int, in composition: inout TimelineComposition) -> UUID? {
        guard let sourceIndex = composition.layers.firstIndex(where: { $0.clips.contains(where: { $0.id == clipID }) }),
              let clipIndex = composition.layers[sourceIndex].clips.firstIndex(where: { $0.id == clipID }) else {
            return nil
        }

        let sourceLayer = composition.layers[sourceIndex]
        guard TimelineFrameScheduler.canEditLayer(sourceLayer.id, in: composition) else { return nil }
        let originalClip = sourceLayer.clips[clipIndex]
        let carriesLayerFadeOut = originalClip.endFrame >= (sourceLayer.clips.map(\.endFrame).max() ?? originalClip.endFrame)
        guard let (leftClip, rightClip) = split(originalClip, at: frame) else { return nil }
        let splitLocalFrame = TimelineKeyframeEditing.localFrame(
            compositionFrame: frame,
            layerStartFrame: sourceLayer.startFrame
        )

        var updatedSource = sourceLayer
        updatedSource.clips[clipIndex] = leftClip
        if carriesLayerFadeOut, var audioSettings = updatedSource.audioSettings {
            audioSettings.fadeOutFrames = 0
            updatedSource.audioSettings = audioSettings
        }
        let sourceStart = updatedSource.clips.map(\.startFrame).min() ?? leftClip.startFrame
        let sourceEnd = updatedSource.clips.map(\.endFrame).max() ?? leftClip.endFrame
        updatedSource.startFrame = sourceStart
        updatedSource.durationFrames = max(sourceEnd - sourceStart, 1)

        let newTrackIndex = sourceLayer.trackIndex < Int.max
            ? sourceLayer.trackIndex + 1
            : nextAvailableTrackIndex(occupied: Set(composition.layers.map(\.trackIndex)))
        for index in composition.layers.indices where index != sourceIndex && composition.layers[index].trackIndex >= newTrackIndex {
            let shiftedTrackIndex = composition.layers[index].trackIndex + 1
            composition.layers[index].trackIndex = shiftedTrackIndex
            composition.layers[index].clips = composition.layers[index].clips.map { clip in
                var updated = clip
                updated.trackIndex = shiftedTrackIndex
                return updated
            }
        }

        let newLayerID = UUID()
        var right = rightClip
        right.mediaID = newLayerID
        right.trackIndex = newTrackIndex
        var splitLayer = TimelineLayer(
            id: newLayerID,
            name: "\(sourceLayer.name) Split",
            trackIndex: newTrackIndex,
            source: sourceLayer.source,
            sourceMediaID: newLayerID,
            precompositionID: sourceLayer.precompositionID,
            shape: sourceLayer.shape.map { shape in
                var updatedShape = shape
                updatedShape.operators = shape.operators?.map { operation in
                    var updatedOperation = operation
                    updatedOperation.keyframes = operation.keyframes.map {
                        TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
                    }
                    return updatedOperation
                }
                return updatedShape
            },
            text: sourceLayer.text,
            clips: [right],
            transform: sourceLayer.transform,
            keyframes: TimelineGraphEngine.rebasedKeyframes(
                sourceLayer.keyframes,
                after: splitLocalFrame
            ),
            timeRemapKeyframes: sourceLayer.timeRemapKeyframes.map {
                TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
            },
            timeRemapInterpolation: sourceLayer.timeRemapInterpolation,
            textAnimators: sourceLayer.textAnimators?.map { animator in
                var updated = animator
                updated.keyframes = animator.keyframes.map {
                    TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
                }
                return updated
            },
            startFrame: right.startFrame,
            durationFrames: right.durationFrames,
            isVisible: sourceLayer.isVisible,
            isLocked: sourceLayer.isLocked,
            parentLayerID: sourceLayer.parentLayerID,
            matteSourceLayerID: sourceLayer.matteSourceLayerID,
            matteMode: sourceLayer.matteMode,
            effects: sourceLayer.effects?.map { effect in
                var updated = effect
                updated.keyframes = effect.keyframes.map {
                    TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
                }
                return updated
            },
            packageEffects: sourceLayer.packageEffects?.map { effect in
                var updated = effect
                updated.keyframes = effect.keyframes.map {
                    TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
                }
                return updated
            },
            audioSettings: sourceLayer.audioSettings.map { settings in
                var updated = settings
                updated.fadeInFrames = 0
                if !carriesLayerFadeOut {
                    updated.fadeOutFrames = 0
                }
                updated.volumeKeyframes = settings.volumeKeyframes.map {
                    TimelineGraphEngine.rebasedKeyframes($0, after: splitLocalFrame)
                }
                return updated
            },
            textStyle: sourceLayer.textStyle,
            blendMode: sourceLayer.blendMode,
            border: sourceLayer.border,
            shadow: sourceLayer.shadow
        )
        splitLayer.regenerateKeyframeIDs()

        updatedSource.clips = updatedSource.clips.map { clip in
            var updated = clip
            updated.trackIndex = sourceLayer.trackIndex
            return updated
        }
        composition.layers[sourceIndex] = updatedSource
        composition.layers.append(splitLayer)
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
        return newLayerID
    }

    static func pullToPlayhead(_ clips: [TimelineClip], frame: Int, preserveSpacing: Bool) -> [TimelineClip] {
        guard let earliest = clips.map(\.startFrame).min() else { return clips }
        let delta = max(frame, 0) - earliest
        return clips.map { clip in
            move(clip, to: preserveSpacing ? clip.startFrame + delta : frame)
        }
    }

    static func align(_ clips: [TimelineClip], edge: String) -> [TimelineClip] {
        guard !clips.isEmpty else { return clips }
        let overallLeft = clips.map(\.startFrame).min() ?? 0
        let overallRight = clips.map(\.endFrame).max() ?? overallLeft
        let overallCenter = (overallLeft + overallRight) / 2
        let groups = Dictionary(grouping: clips, by: \.mediaID)
        var result: [TimelineClip] = []

        for layerClips in groups.values {
            let left = layerClips.map(\.startFrame).min() ?? 0
            let right = layerClips.map(\.endFrame).max() ?? left
            let center = (left + right) / 2
            var offset = 0
            if edge == "left" { offset = overallLeft - left }
            if edge == "center" { offset = overallCenter - center }
            if edge == "right" { offset = overallRight - right }
            offset = max(offset, -left)

            for clip in layerClips {
                result.append(move(clip, to: clip.startFrame + offset))
            }
        }

        result.sort { first, second in
            if first.trackIndex != second.trackIndex { return first.trackIndex < second.trackIndex }
            return first.startFrame < second.startFrame
        }
        return result
    }

    static func nearestSnapCandidateFrame(_ frame: Int, candidates: [Int], tolerance: Int) -> Int? {
        let threshold = max(tolerance, 0)
        let nearest = candidates
            .filter { $0 >= 0 }
            .min { left, right in
                let leftDistance = abs(left - frame)
                let rightDistance = abs(right - frame)
                return leftDistance == rightDistance ? left < right : leftDistance < rightDistance
            }
        guard let nearest, abs(nearest - frame) <= threshold else { return nil }
        return nearest
    }

    static func snappedFrame(_ frame: Int, candidates: [Int], tolerance: Int) -> Int {
        nearestSnapCandidateFrame(frame, candidates: candidates, tolerance: tolerance) ?? max(frame, 0)
    }
    static func hasEmptyGaps(in clips: [TimelineClip]) -> Bool {
        let ordered = clips.sorted {
            if $0.startFrame == $1.startFrame { return $0.id.uuidString < $1.id.uuidString }
            return $0.startFrame < $1.startFrame
        }
        guard ordered.count > 1 else { return false }
        return zip(ordered, ordered.dropFirst()).contains { pair in
            pair.1.startFrame > pair.0.endFrame
        }
    }

    static func removeEmptyGaps(from clips: [TimelineClip]) -> [TimelineClip] {
        var ordered = clips.sorted {
            if $0.startFrame == $1.startFrame { return $0.id.uuidString < $1.id.uuidString }
            return $0.startFrame < $1.startFrame
        }
        guard ordered.count > 1 else { return ordered }

        var cursor = ordered[0].endFrame
        for index in 1..<ordered.count {
            if ordered[index].startFrame > cursor {
                ordered[index].startFrame = cursor
            }
            cursor = max(cursor, ordered[index].endFrame)
        }
        return ordered
    }

    static func addTransformKeyframes(
        to layer: TimelineLayer,
        at frame: Int,
        interpolation: TimelineInterpolation = .easeInOut
    ) -> TimelineLayer {
        var updated = layer
        let transform = layer.transform
        updated.keyframes = TimelineGraphEngine.addKeyframe(
            updated.keyframes,
            property: "anchor",
            frame: frame,
            values: [transform.anchorX, transform.anchorY],
            interpolation: interpolation
        )
        updated.keyframes = TimelineGraphEngine.addKeyframe(
            updated.keyframes,
            property: "position",
            frame: frame,
            values: [transform.positionX, transform.positionY],
            interpolation: interpolation
        )
        updated.keyframes = TimelineGraphEngine.addKeyframe(
            updated.keyframes,
            property: "scale",
            frame: frame,
            values: [transform.scaleX, transform.scaleY],
            interpolation: interpolation
        )
        updated.keyframes = TimelineGraphEngine.addKeyframe(
            updated.keyframes,
            property: "rotation",
            frame: frame,
            values: [transform.rotation],
            interpolation: interpolation
        )
        updated.keyframes = TimelineGraphEngine.addKeyframe(
            updated.keyframes,
            property: "opacity",
            frame: frame,
            values: [transform.opacity],
            interpolation: interpolation
        )
        return updated
    }

}

extension TimelineGraphEngine {
    static func makeShapeLayer(
        name: String,
        kind: TimelineShapeKind,
        trackIndex: Int,
        durationFrames: Int,
        width: Double,
        height: Double,
        startFrame: Int = 0
    ) -> TimelineLayer {
        let shape = TimelineShape(kind: kind, width: width, height: height)
        return TimelineLayer(name: name, trackIndex: trackIndex, source: .shape, shape: shape, startFrame: max(startFrame, 0), durationFrames: durationFrames)
    }

    static func precompose(
        parent: inout TimelineComposition,
        selectedLayerIDs: Set<UUID>,
        name: String,
        matteMode: TimelineMatteMode? = nil,
        excludeTopLayer: Bool = false
    ) -> TimelineComposition? {
        let selected = parent.layers.enumerated()
            .filter { selectedLayerIDs.contains($0.element.id) }
            .sorted {
                if $0.element.trackIndex != $1.element.trackIndex {
                    return $0.element.trackIndex > $1.element.trackIndex
                }
                return $0.offset < $1.offset
            }
            .map(\.element)
        guard selected.count >= 2 else { return nil }

        let nestedLayers: [TimelineLayer]
        if excludeTopLayer {
            nestedLayers = Array(selected.dropFirst())
        } else if matteMode != nil {
            nestedLayers = Array(selected.dropLast())
        } else {
            nestedLayers = selected
        }
        guard !nestedLayers.isEmpty else { return nil }

        let start = nestedLayers.map(\.startFrame).min() ?? 0
        let end = nestedLayers.map(\.endFrame).max() ?? start + 1
        let nestedLayerIDs = Set(nestedLayers.map(\.id))
        let rebasedLayers = nestedLayers.map { source -> TimelineLayer in
            var layer = source
            layer.startFrame = max(layer.startFrame - start, 0)
            // Property keyframes are layer-local. Only layer and clip placement are rebased
            // into the new composition's coordinate space.
            layer.clips = layer.clips.map { clip in
                var adjusted = clip
                adjusted.startFrame = max(clip.startFrame - start, 0)
                return adjusted
            }
            if let parentID = layer.parentLayerID, !nestedLayerIDs.contains(parentID) {
                layer.parentLayerID = nil
            }
            if let matteID = layer.matteSourceLayerID, !nestedLayerIDs.contains(matteID) {
                layer.matteSourceLayerID = nil
                layer.matteMode = nil
            }
            return layer
        }
        let externalParentIDs = Set(nestedLayers.compactMap(\.parentLayerID).filter { !nestedLayerIDs.contains($0) })
        let inheritedParentID = externalParentIDs.count == 1 ? externalParentIDs.first : nil
        let nested = TimelineComposition(
            name: name,
            width: parent.width,
            height: parent.height,
            frameRate: parent.frameRate,
            durationFrames: max(end - start, 1),
            layers: rebasedLayers
        )

        let replacementTrack = nestedLayers.map(\.trackIndex).min() ?? selected.map(\.trackIndex).min() ?? 0
        var replacement = TimelineLayer(
            name: name,
            trackIndex: replacementTrack,
            source: .precomposition,
            precompositionID: nested.id,
            followsPrecompositionDuration: true,
            startFrame: start,
            durationFrames: max(end - start, 1),
            parentLayerID: inheritedParentID,
            matteSourceLayerID: matteMode == nil ? nil : (excludeTopLayer ? selected.first?.id : selected.last?.id),
            matteMode: matteMode
        )

        let removedIDs = Set(nestedLayers.map(\.id))
        parent.layers.removeAll { removedIDs.contains($0.id) }
        if matteMode == nil && !excludeTopLayer, let first = selected.first {
            replacement.trackIndex = first.trackIndex
        }
        parent.layers.append(replacement)
        parent.layers = TimelineComposition.stableTrackOrder(parent.layers)
        return nested
    }

    private static func normalizeAudioTrackOrder(
        in composition: inout TimelineComposition,
        audioMediaIDs: Set<UUID>
    ) {
        let visualMinimum = composition.layers
            .filter { layer in
                guard let mediaID = layer.sourceMediaID else { return true }
                return !audioMediaIDs.contains(mediaID)
            }
            .map(\.trackIndex)
            .min()
        guard let visualMinimum else { return }

        let audioLayers = composition.layers.enumerated()
            .filter { $0.element.sourceMediaID.map(audioMediaIDs.contains) ?? false }
            .sorted {
                if $0.element.trackIndex != $1.element.trackIndex {
                    return $0.element.trackIndex < $1.element.trackIndex
                }
                return $0.offset < $1.offset
            }
        guard !audioLayers.isEmpty,
              let highestAudioTrack = audioLayers.last?.element.trackIndex,
              highestAudioTrack >= visualMinimum,
              visualMinimum > Int.min + audioLayers.count else { return }

        let firstAudioTrack = visualMinimum - audioLayers.count
        for (offset, entry) in audioLayers.enumerated() {
            guard let index = composition.layers.firstIndex(where: { $0.id == entry.element.id }) else { continue }
            let trackIndex = firstAudioTrack + offset
            composition.layers[index].trackIndex = trackIndex
            composition.layers[index].clips = composition.layers[index].clips.map { clip in
                var updated = clip
                updated.trackIndex = trackIndex
                return updated
            }
        }
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
    }

    static func insertMediaClip(
        _ sourceClip: TimelineClip,
        for asset: MediaAsset,
        into project: inout EditorProject,
        compositionID: UUID
    ) -> Bool {
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }) else {
            return false
        }
        let existingLayerIndex = project.compositions[compositionIndex].layers.firstIndex {
            $0.source == .media && $0.sourceMediaID == asset.id
        }
        let occupiedTracks = Set(project.compositions[compositionIndex].layers.map(\.trackIndex))
        let trackIndex: Int
        if let existingLayerIndex {
            trackIndex = project.compositions[compositionIndex].layers[existingLayerIndex].trackIndex
        } else if asset.kind == .audio {
            trackIndex = TimelineEngine.nextAvailableAudioTrackIndex(occupied: occupiedTracks)
        } else {
            trackIndex = TimelineEngine.nextAvailableTrackIndex(occupied: occupiedTracks)
        }
        var clip = sourceClip
        clip.trackIndex = trackIndex

        if let existingLayerIndex {
            var layer = project.compositions[compositionIndex].layers[existingLayerIndex]
            layer.clips.append(clip)
            let first = layer.clips.map(\.startFrame).min() ?? clip.startFrame
            let last = layer.clips.map(\.endFrame).max() ?? clip.endFrame
            layer.startFrame = first
            layer.durationFrames = max(last - first, 1)
            project.compositions[compositionIndex].layers[existingLayerIndex] = layer
        } else {
            let layer = TimelineLayer(
                id: asset.id,
                name: asset.originalName,
                trackIndex: trackIndex,
                source: .media,
                sourceMediaID: asset.id,
                clips: [clip],
                startFrame: clip.startFrame,
                durationFrames: clip.durationFrames
            )
            project.compositions[compositionIndex].layers.append(layer)
        }
        project.compositions[compositionIndex].layers = TimelineComposition.stableTrackOrder(
            project.compositions[compositionIndex].layers
        )

        if compositionID == project.rootCompositionID {
            project.clips.append(clip)
        }
        return true
    }

    /// Reconciles the legacy root clip list with root media layers in one deterministic operation.
    /// Root media-layer placement is authoritative once a layer exists; clip arrays are mirrored
    /// into that layer and normalized to its track index before the project snapshot is persisted.
    static func synchronizeRoot(project: inout EditorProject, incrementRevision: Bool = true) {
        guard let rootIndex = project.compositions.firstIndex(where: { $0.id == project.rootCompositionID }) else { return }
        var root = project.compositions[rootIndex]
        let originalRoot = root

        let nestedMediaIDs = Set(project.compositions
            .filter { $0.id != project.rootCompositionID }
            .flatMap { $0.layers.compactMap(\.sourceMediaID) })
        let groupedClips = Dictionary(grouping: project.clips, by: \.mediaID)
        let existingMediaLayers = root.layers.filter { $0.source == .media }
        let existingLayerTracks = Set(root.layers.map(\.trackIndex))
        var occupiedTracks = existingLayerTracks.union(project.clips.map(\.trackIndex))
        var usedMediaTracks = Set<Int>()
        var mediaLayers: [TimelineLayer] = []
        var synchronizedClips: [TimelineClip] = []

        for asset in project.media where project.timelineSchemaVersion >= 1 || !nestedMediaIDs.contains(asset.id) {
            let existingLayer = existingMediaLayers.first(where: { $0.sourceMediaID == asset.id })
            guard let projectClips = groupedClips[asset.id], !projectClips.isEmpty || existingLayer != nil else {
                continue
            }
            let sourceClips: [TimelineClip]
            if let existingLayer, !existingLayer.clips.isEmpty {
                sourceClips = existingLayer.clips
            } else {
                sourceClips = groupedClips[asset.id] ?? existingLayer?.clips ?? []
            }

            let trackIndex: Int
            if let existingLayer {
                trackIndex = existingLayer.trackIndex
            } else {
                trackIndex = TimelineEngine.nextAvailableTrackIndex(occupied: occupiedTracks.union(usedMediaTracks))
            }
            usedMediaTracks.insert(trackIndex)
            occupiedTracks.insert(trackIndex)

            let normalizedClips = sourceClips.map { clip -> TimelineClip in
                var normalized = clip
                normalized.trackIndex = trackIndex
                normalized.durationFrames = max(normalized.durationFrames, 1)
                normalized.playbackRate = normalized.playbackRate.isFinite
                    ? min(max(normalized.playbackRate, 0.05), 16)
                    : 1
                return normalized
            }
            synchronizedClips.append(contentsOf: normalizedClips)

            let first = normalizedClips.map(\.startFrame).min() ?? 0
            let last = normalizedClips.map(\.endFrame).max() ?? max(root.durationFrames, 1)
            var layer = existingLayer ?? TimelineLayer(
                id: asset.id,
                name: asset.originalName,
                trackIndex: trackIndex,
                source: .media,
                sourceMediaID: asset.id,
                clips: normalizedClips,
                startFrame: first,
                durationFrames: max(last - first, 1)
            )
            layer.name = asset.originalName
            layer.trackIndex = trackIndex
            layer.clips = normalizedClips
            layer.startFrame = first
            layer.durationFrames = max(last - first, 1)
            mediaLayers.append(layer)
        }

        var unplacedMediaLayers = mediaLayers
        let retainedOrder = root.layers.compactMap { original -> TimelineLayer? in
            guard original.source == .media else { return original }
            guard let mediaID = original.sourceMediaID,
                  let index = unplacedMediaLayers.firstIndex(where: { $0.sourceMediaID == mediaID }) else {
                return nil
            }
            return unplacedMediaLayers.remove(at: index)
        }
        root.layers = TimelineComposition.stableTrackOrder(retainedOrder + unplacedMediaLayers)
        let audioMediaIDs = Set(project.media.filter { $0.kind == .audio }.map(\.id))
        normalizeAudioTrackOrder(in: &root, audioMediaIDs: audioMediaIDs)
        let synchronizedTrackIndices = Dictionary(
            root.layers.compactMap { layer -> (UUID, Int)? in
                guard let mediaID = layer.sourceMediaID else { return nil }
                return (mediaID, layer.trackIndex)
            },
            uniquingKeysWith: { first, _ in first }
        )
        synchronizedClips = synchronizedClips.map { clip in
            guard let trackIndex = synchronizedTrackIndices[clip.mediaID] else { return clip }
            var updated = clip
            updated.trackIndex = trackIndex
            return updated
        }
        project.clips = synchronizedClips
        root.width = project.width
        root.height = project.height
        root.frameRate = TimelineTimebase.normalizedFrameRate(project.frameRate)
        if root.userDurationFrames == nil {
            root.userDurationFrames = TimelineTimebase.frame(for: project.duration, frameRate: project.frameRate)
        }
        root.recalculateDuration()

        if incrementRevision, root != originalRoot {
            root.revision = originalRoot.revision + 1
        }
        project.compositions[rootIndex] = root
    }

    static func precomposeProject(
        _ project: inout EditorProject,
        selectedLayerIDs: Set<UUID>,
        name: String,
        compositionID: UUID? = nil,
        matteMode: TimelineMatteMode? = nil,
        excludeTopLayer: Bool = false
    ) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard let rootIndex = project.compositions.firstIndex(where: { $0.id == targetID }) else { return nil }
        var parent = project.compositions[rootIndex]
        guard let nested = precompose(
            parent: &parent,
            selectedLayerIDs: selectedLayerIDs,
            name: name,
            matteMode: matteMode,
            excludeTopLayer: excludeTopLayer
        ) else { return nil }
        project.compositions[rootIndex] = parent
        project.compositions.append(nested)
        let nestedMediaIDs = Set(nested.layers.compactMap(\.sourceMediaID))
        project.clips.removeAll { nestedMediaIDs.contains($0.mediaID) }
        synchronizeRoot(project: &project, incrementRevision: false)
        invalidateCompositionAndAncestors(project: &project, compositionID: nested.id)
        return nested.id
    }

    static func addShape(
        to project: inout EditorProject,
        kind: TimelineShapeKind,
        name: String,
        compositionID: UUID? = nil,
        atFrame: Int = 0
    ) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard let rootIndex = project.compositions.firstIndex(where: { $0.id == targetID }) else { return nil }
        var root = project.compositions[rootIndex]
        let nextTrack = TimelineEngine.nextAvailableTrackIndex(occupied: Set(root.layers.map(\.trackIndex)))
        let layer = makeShapeLayer(
            name: name,
            kind: kind,
            trackIndex: nextTrack,
            durationFrames: max(root.durationFrames - max(atFrame, 0), 1),
            width: Double(root.width) * 0.35,
            height: Double(root.height) * 0.35,
            startFrame: atFrame
        )
        root.layers.append(layer)
        root.layers = TimelineComposition.stableTrackOrder(root.layers)
        project.compositions[rootIndex] = root
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return layer.id
    }




    static func addElement(
        to project: inout EditorProject,
        source: TimelineLayerSource,
        name: String,
        compositionID: UUID? = nil,
        atFrame: Int = 0
    ) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == targetID }) else { return nil }
        var composition = project.compositions[index]
        let layer = TimelineLayer(
            name: name,
            trackIndex: TimelineEngine.nextAvailableTrackIndex(occupied: Set(composition.layers.map(\.trackIndex))),
            source: source,
            startFrame: max(atFrame, 0),
            durationFrames: max(composition.durationFrames - max(atFrame, 0), 1)
        )
        composition.layers.append(layer)
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
        project.compositions[index] = composition
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return layer.id
    }


    static func groupLayers(
        in project: inout EditorProject,
        selectedLayerIDs: Set<UUID>,
        name: String = "Group",
        compositionID: UUID? = nil
    ) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard selectedLayerIDs.count >= 2,
              let index = project.compositions.firstIndex(where: { $0.id == targetID }) else { return nil }
        var composition = project.compositions[index]
        let selected = composition.layers.filter { selectedLayerIDs.contains($0.id) }
        guard selected.count >= 2, Set(selected.map(\.id)) == selectedLayerIDs,
              TimelineFrameScheduler.canEditLayers(selectedLayerIDs, in: composition),
              TimelineFrameScheduler.hierarchyIsValid(in: composition) else { return nil }
        let parentIDs = Set(selected.map(\.parentLayerID))
        guard parentIDs.count == 1 else { return nil }
        let commonParentID = selected.first?.parentLayerID
        let start = selected.map(\.startFrame).min() ?? 0
        let end = selected.map(\.endFrame).max() ?? start + 1
        let groupTrackIndex = TimelineEngine.nextAvailableTrackIndex(occupied: Set(composition.layers.map(\.trackIndex)))
        let group = TimelineLayer(
            name: name,
            trackIndex: groupTrackIndex,
            source: .group,
            startFrame: start,
            durationFrames: max(end - start, 1),
            parentLayerID: commonParentID
        )
        for layerIndex in composition.layers.indices where selectedLayerIDs.contains(composition.layers[layerIndex].id) {
            composition.layers[layerIndex].parentLayerID = group.id
        }
        composition.layers.append(group)
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
        project.compositions[index] = composition
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return group.id
    }

    static func parentLayers(
        in project: inout EditorProject,
        childLayerIDs: Set<UUID>,
        to parentLayerID: UUID,
        compositionID: UUID? = nil
    ) -> Bool {
        let targetID = compositionID ?? project.rootCompositionID
        guard !childLayerIDs.isEmpty,
              !childLayerIDs.contains(parentLayerID),
              let index = project.compositions.firstIndex(where: { $0.id == targetID }) else { return false }
        var composition = project.compositions[index]
        guard TimelineFrameScheduler.hierarchyIsValid(in: composition),
              TimelineFrameScheduler.canEditLayer(parentLayerID, in: composition),
              TimelineFrameScheduler.canEditLayers(childLayerIDs, in: composition),
              let parent = composition.layers.first(where: { $0.id == parentLayerID }),
              parent.source == .group || parent.source == .null,
              childLayerIDs.allSatisfy({ id in composition.layers.contains(where: { $0.id == id }) }) else { return false }

        for childID in childLayerIDs {
            var ancestorID: UUID? = parentLayerID
            var visited = Set<UUID>()
            while let current = ancestorID {
                if current == childID { return false }
                guard visited.insert(current).inserted else { return false }
                ancestorID = composition.layers.first(where: { $0.id == current })?.parentLayerID
            }
        }

        let changesParent = composition.layers.contains {
            childLayerIDs.contains($0.id) && $0.parentLayerID != parentLayerID
        }
        guard changesParent else { return true }
        for layerIndex in composition.layers.indices where childLayerIDs.contains(composition.layers[layerIndex].id) {
            composition.layers[layerIndex].parentLayerID = parentLayerID
        }
        project.compositions[index] = composition
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return true
    }

    static func ungroupLayers(in project: inout EditorProject, groupLayerID: UUID, compositionID: UUID? = nil) -> Bool {
        let targetID = compositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == targetID }) else { return false }
        var composition = project.compositions[index]
        guard TimelineFrameScheduler.hierarchyIsValid(in: composition),
              let group = composition.layers.first(where: { $0.id == groupLayerID }),
              group.source == .group,
              TimelineFrameScheduler.canEditLayer(groupLayerID, in: composition),
              group.transform == .identity,
              group.keyframes.isEmpty,
              group.effects?.isEmpty != false,
              group.packageEffects?.isEmpty != false,
              group.border == nil,
              group.shadow == nil,
              group.blendMode == nil,
              group.audioSettings == nil,
              group.timeRemapKeyframes?.isEmpty != false,
              group.textAnimators?.isEmpty != false,
              group.matteSourceLayerID == nil,
              group.matteMode == nil,
              group.shape == nil,
              group.text == nil,
              group.sourceMediaID == nil,
              group.precompositionID == nil,
              group.clips.isEmpty,
              group.timeRemapInterpolation == nil,
              group.textStyle == nil else { return false }
        let children = composition.layers.filter { $0.parentLayerID == groupLayerID }
        guard children.allSatisfy({ TimelineFrameScheduler.canEditLayer($0.id, in: composition) }) else { return false }
        composition.layers.removeAll { $0.id == groupLayerID }
        for i in composition.layers.indices where composition.layers[i].parentLayerID == groupLayerID {
            composition.layers[i].parentLayerID = group.parentLayerID
            if !group.isVisible { composition.layers[i].isVisible = false }
            if group.isSolo == true { composition.layers[i].isSolo = true }
            if group.isShy == true { composition.layers[i].isShy = true }
        }
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
        guard TimelineFrameScheduler.hierarchyIsValid(in: composition) else { return false }
        project.compositions[index] = composition
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return true
    }

    static func unparentLayers(
        in project: inout EditorProject,
        layerIDs: Set<UUID>,
        compositionID: UUID? = nil
    ) {
        let targetID = compositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == targetID }) else { return }
        let hasParentedLayers = project.compositions[index].layers.contains {
            layerIDs.contains($0.id) && $0.parentLayerID != nil
        }
        guard hasParentedLayers,
              TimelineFrameScheduler.canEditLayers(layerIDs, in: project.compositions[index]) else { return }
        for layerIndex in project.compositions[index].layers.indices where layerIDs.contains(project.compositions[index].layers[layerIndex].id) {
            project.compositions[index].layers[layerIndex].parentLayerID = nil
        }
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
    }

    static func addVectorPath(
        to project: inout EditorProject,
        points: [[Double]],
        name: String = "Vector Path",
        compositionID: UUID? = nil,
        atFrame: Int = 0
    ) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == targetID }), points.count >= 2 else { return nil }
        var composition = project.compositions[index]
        let shape = TimelineShape(kind: .path, width: Double(composition.width), height: Double(composition.height), fillHex: "#3185FF", strokeHex: "#FFFFFF", strokeWidth: 5, points: points)
        let layer = TimelineLayer(name: name, trackIndex: TimelineEngine.nextAvailableTrackIndex(occupied: Set(composition.layers.map(\.trackIndex))), source: .shape, shape: shape, startFrame: max(atFrame, 0), durationFrames: max(composition.durationFrames - max(atFrame, 0), 1))
        composition.layers.append(layer)
        composition.layers = TimelineComposition.stableTrackOrder(composition.layers)
        project.compositions[index] = composition
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return layer.id
    }

    static func addTextLayer(to project: inout EditorProject, text: String, compositionID: UUID? = nil, atFrame: Int = 0) -> UUID? {
        let targetID = compositionID ?? project.rootCompositionID
        guard let rootIndex = project.compositions.firstIndex(where: { $0.id == targetID }) else { return nil }
        var root = project.compositions[rootIndex]
        let nextTrack = TimelineEngine.nextAvailableTrackIndex(occupied: Set(root.layers.map(\.trackIndex)))
        let layer = TimelineLayer(
            name: text.isEmpty ? "Text" : text,
            trackIndex: nextTrack,
            source: .text,
            text: text,
            startFrame: max(atFrame, 0),
            durationFrames: max(root.durationFrames - max(atFrame, 0), 1)
        )
        root.layers.append(layer)
        root.layers = TimelineComposition.stableTrackOrder(root.layers)
        project.compositions[rootIndex] = root
        invalidateCompositionAndAncestors(project: &project, compositionID: targetID)
        return layer.id
    }

    static func removeMediaAsset(_ mediaID: UUID, from project: inout EditorProject) {
        let affectedLayers = project.compositions.flatMap(\.layers).filter { $0.sourceMediaID == mediaID }
        guard !project.compositions.contains(where: { composition in
            let affectedIDs = Set(affectedLayers.filter { layer in composition.layers.contains(where: { $0.id == layer.id }) }.map(\.id))
            return !affectedIDs.isEmpty && !TimelineFrameScheduler.canEditLayers(affectedIDs, in: composition)
        }) else { return }
        let layerIDs = Set(affectedLayers.map(\.id))
        removeTimelineLayers(
            layerIDs,
            from: &project,
            compositionID: project.rootCompositionID,
            mediaIDsToRemove: [mediaID]
        )
    }

    static func removeTimelineLayers(
        _ layerIDs: Set<UUID>,
        from project: inout EditorProject,
        compositionID: UUID,
        mediaIDsToRemove: Set<UUID> = []
    ) {
        guard let target = project.compositions.first(where: { $0.id == compositionID }) else { return }
        let selectedLayers = target.layers.filter {
            (layerIDs.contains($0.id) || $0.sourceMediaID.map(layerIDs.contains) == true) &&
            TimelineFrameScheduler.canEditLayer($0.id, in: target)
        }
        let resolvedLayerIDs = Set(selectedLayers.map(\.id))
        let mediaIDs = mediaIDsToRemove.union(selectedLayers.compactMap { layer in
            layer.source == .media ? layer.sourceMediaID : nil
        })
        let removedPrecompositionIDs = Set(selectedLayers.compactMap(\.precompositionID))
        project.media.removeAll { mediaIDs.contains($0.id) }
        project.clips.removeAll { mediaIDs.contains($0.mediaID) }

        var affectedCompositionIDs = Set<UUID>()
        for compositionIndex in project.compositions.indices {
            let originalLayers = project.compositions[compositionIndex].layers
            let removedIDs = Set(originalLayers.compactMap { layer -> UUID? in
                if project.compositions[compositionIndex].id == compositionID && resolvedLayerIDs.contains(layer.id) {
                    return layer.id
                }
                if let mediaID = layer.sourceMediaID, mediaIDs.contains(mediaID) {
                    return layer.id
                }
                return nil
            })
            var updatedLayers: [TimelineLayer] = []
            for original in originalLayers where !removedIDs.contains(original.id) {
                var layer = original
                if let parentID = layer.parentLayerID, removedIDs.contains(parentID) {
                    layer.parentLayerID = nil
                }
                let retainedClips = layer.clips.filter { !mediaIDs.contains($0.mediaID) }
                if retainedClips != layer.clips {
                    layer.clips = retainedClips
                    if retainedClips.isEmpty {
                        layer.durationFrames = 1
                    } else {
                        let first = retainedClips.map(\.startFrame).min() ?? 0
                        let last = retainedClips.map(\.endFrame).max() ?? first + 1
                        layer.startFrame = first
                        layer.durationFrames = max(last - first, 1)
                    }
                }
                updatedLayers.append(layer)
            }
            if updatedLayers != originalLayers {
                project.compositions[compositionIndex].layers = updatedLayers
                affectedCompositionIDs.insert(project.compositions[compositionIndex].id)
            }
        }

        let allCompositionIDs = Set(project.compositions.map(\.id))
        var candidateCompositionIDs = removedPrecompositionIDs.intersection(allCompositionIDs)
        while !candidateCompositionIDs.isEmpty {
            let survivingIDs = allCompositionIDs.subtracting(candidateCompositionIDs)
            let referencedBySurvivors = Set(project.compositions
                .filter { survivingIDs.contains($0.id) }
                .flatMap { $0.layers.compactMap(\.precompositionID) })
            let newlyRemovable = candidateCompositionIDs.subtracting(referencedBySurvivors)
            guard !newlyRemovable.isEmpty else { break }
            let childIDs = Set(project.compositions
                .filter { newlyRemovable.contains($0.id) }
                .flatMap { $0.layers.compactMap(\.precompositionID) })
                .intersection(allCompositionIDs)
            let nextCandidates = childIDs.subtracting(candidateCompositionIDs)
            if nextCandidates.isEmpty {
                candidateCompositionIDs = newlyRemovable
                break
            }
            candidateCompositionIDs.formUnion(nextCandidates)
        }
        let survivingCompositionIDs = allCompositionIDs.subtracting(candidateCompositionIDs)
        let referencedBySurvivors = Set(project.compositions
            .filter { survivingCompositionIDs.contains($0.id) }
            .flatMap { $0.layers.compactMap(\.precompositionID) })
        let removableCompositionIDs = candidateCompositionIDs.subtracting(referencedBySurvivors)
        project.compositions.removeAll { removableCompositionIDs.contains($0.id) }

        let rootBeforeSynchronization = project.compositions.first(where: { $0.id == project.rootCompositionID })
        synchronizeRoot(project: &project, incrementRevision: false)
        let rootAfterSynchronization = project.compositions.first(where: { $0.id == project.rootCompositionID })
        if rootBeforeSynchronization != rootAfterSynchronization {
            affectedCompositionIDs.insert(project.rootCompositionID)
        }
        invalidateCompositionsAndAncestors(project: &project, compositionIDs: affectedCompositionIDs)
    }

    static func setRootCompositionDuration(project: inout EditorProject, seconds: Double) {
        guard seconds.isFinite else { return }
        let configuredSeconds = min(max(seconds, 5), 600)
        let rootID = project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == rootID }) else { return }
        let durationFrames = TimelineTimebase.frame(
            for: configuredSeconds,
            frameRate: project.compositions[index].frameRate
        )
        guard project.duration != configuredSeconds ||
            project.compositions[index].userDurationFrames != durationFrames else { return }
        project.duration = configuredSeconds
        project.compositions[index].userDurationFrames = durationFrames
        invalidateCompositionAndAncestors(project: &project, compositionID: rootID)
    }

    static func recalculateCompositionDuration(project: inout EditorProject, compositionID: UUID) {
        guard let index = project.compositions.firstIndex(where: { $0.id == compositionID }) else { return }
        project.compositions[index].recalculateDuration()
    }

    static func invalidate(_ composition: inout TimelineComposition) {
        composition.revision += 1
    }

    static func invalidateCompositionAndAncestors(project: inout EditorProject, compositionID: UUID) {
        invalidateCompositionsAndAncestors(project: &project, compositionIDs: [compositionID])
    }

    static func invalidateCompositionsAndAncestors(project: inout EditorProject, compositionIDs: Set<UUID>) {
        let validIDs = Set(project.compositions.map(\.id))
        var pending = compositionIDs.intersection(validIDs)
        guard !pending.isEmpty else { return }
        var changed = true
        while changed {
            changed = false
            for composition in project.compositions where !pending.contains(composition.id) {
                if composition.layers.contains(where: { $0.precompositionID.map(pending.contains) ?? false }) {
                    pending.insert(composition.id)
                    changed = true
                }
            }
        }

        let originalDurations = Dictionary(
            uniqueKeysWithValues: project.compositions.map { ($0.id, $0.durationFrames) }
        )
        var remaining = pending
        while !remaining.isEmpty {
            let leaves = Set(remaining.filter { compositionID in
                guard let composition = project.compositions.first(where: { $0.id == compositionID }) else {
                    return true
                }
                return !composition.layers.contains { layer in
                    layer.precompositionID.map(remaining.contains) ?? false
                }
            })
            let batch = leaves.isEmpty ? remaining : leaves

            for compositionID in batch {
                guard let index = project.compositions.firstIndex(where: { $0.id == compositionID }) else { continue }
                project.compositions[index].recalculateDuration()
                project.compositions[index].revision += 1
            }

            for childID in batch {
                guard let child = project.compositions.first(where: { $0.id == childID }),
                      let previousDuration = originalDurations[childID],
                      child.durationFrames != previousDuration else { continue }
                for parentIndex in project.compositions.indices where remaining.contains(project.compositions[parentIndex].id) && !batch.contains(project.compositions[parentIndex].id) {
                    for layerIndex in project.compositions[parentIndex].layers.indices
                    where project.compositions[parentIndex].layers[layerIndex].precompositionID == childID {
                        let parentLayer = project.compositions[parentIndex].layers[layerIndex]
                        let followsDuration = parentLayer.followsPrecompositionDuration ?? (parentLayer.durationFrames == previousDuration)
                        if followsDuration {
                            project.compositions[parentIndex].layers[layerIndex].durationFrames = child.durationFrames
                        }
                    }
                }
            }
            remaining.subtract(batch)
        }
    }
}
