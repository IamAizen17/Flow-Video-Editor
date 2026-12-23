import Foundation

struct TimelineAudioSegment: Identifiable, Equatable {
    let id: UUID
    let layerID: UUID
    let mediaID: UUID
    let trackIndex: Int
    let sourceStartFrame: Int
    let sourceStartPhase: Double
    let destinationStartFrame: Int
    let durationFrames: Int
    let sourceDurationFrames: Int
    var sourceFrameRate: Int = 30
    var isReversed: Bool = false
    var timeRemapKeyframes: [TimelineKeyframe] = []
    var sourceFrameUpperBound: Int? = nil
    let playbackRate: Double
    let volume: Double
    let isMuted: Bool
    let fadeInFrames: Int
    let fadeOutFrames: Int
    let volumeKeyframes: [TimelineKeyframe]
    let effects: [AudioEffectPackage]

    var destinationEndFrame: Int {
        let (end, overflow) = max(destinationStartFrame, 0).addingReportingOverflow(max(durationFrames, 0))
        return overflow ? Int.max : end
    }
}

enum TimelineAudioScheduler {
    /// Audio modes that must not be scheduled as ordinary forward source ranges.
    /// Hold-frame clips are silent; time-remapped precomposition audio is explicitly unsupported.
    static func unsupportedAudioClipDescriptions(
        in composition: TimelineComposition,
        project: EditorProject
    ) -> [String] {
        var visited = Set<UUID>()
        var unsupported: [String] = []

        func collect(_ current: TimelineComposition) {
            guard visited.insert(current.id).inserted else { return }
            defer { visited.remove(current.id) }

            let visibleLayerIDs = TimelineFrameScheduler.visibleLayerIDs(in: current)
            for layer in current.layers where visibleLayerIDs.contains(layer.id) {
                if layer.source == .precomposition, layer.timeRemapKeyframes?.isEmpty == false {
                    unsupported.append("Time-remapped precomposition audio is unsupported for layer \(layer.id.uuidString).")
                    continue
                }
                if layer.source == .precomposition,
                   let nestedID = layer.precompositionID,
                   let nested = project.compositions.first(where: { $0.id == nestedID }) {
                    collect(nested)
                    continue
                }
                guard layer.source == .media,
                      let mediaID = layer.sourceMediaID,
                      let asset = project.media.first(where: { $0.id == mediaID }),
                      asset.kind == .audio || asset.kind == .video else { continue }
                for clip in layer.clips {
                    if clip.holdsSourceFrame {
                        unsupported.append("Hold-frame clip \(clip.id.uuidString) is intentionally silent.")
                    }
                }
            }
        }

        collect(composition)
        return Array(Set(unsupported)).sorted()
    }

    static func signature(
        in composition: TimelineComposition,
        project: EditorProject,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> String {
        let segments = segments(
            in: composition,
            project: project,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        let mediaIDs = Set(segments.map(\.mediaID))
        let mediaIdentity = project.media
            .filter { mediaIDs.contains($0.id) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { "\($0.id.uuidString):\($0.relativePath):\($0.kind.rawValue)" }
            .joined(separator: "|")
        let segmentIdentity = segments.map {
            let automation = (try? JSONEncoder().encode($0.volumeKeyframes)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let effects = (try? JSONEncoder().encode($0.effects)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            return [
                $0.id.uuidString, $0.layerID.uuidString, $0.mediaID.uuidString,
                String($0.trackIndex), String($0.sourceStartFrame), String($0.sourceStartPhase), String($0.destinationStartFrame),
                String($0.durationFrames), String($0.sourceDurationFrames), String($0.sourceFrameRate),
                String($0.isReversed), String($0.sourceFrameUpperBound ?? -1), String($0.playbackRate),
                (try? JSONEncoder().encode($0.timeRemapKeyframes)).flatMap { String(data: $0, encoding: .utf8) } ?? "",
                String($0.volume), String($0.isMuted), String($0.fadeInFrames), String($0.fadeOutFrames),
                automation, effects
            ].joined(separator: ":")
        }.joined(separator: "|")
        let payload = "\(project.id.uuidString):\(composition.id.uuidString):\(composition.frameRate):\(composition.durationFrames):\(mediaIdentity):\(segmentIdentity)"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in payload.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    static func segments(
        in composition: TimelineComposition,
        project: EditorProject,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) -> [TimelineAudioSegment] {
        var result: [TimelineAudioSegment] = []
        var visited = Set<UUID>()
        appendSegments(
            in: composition,
            project: project,
            rootFrameRate: composition.frameRate,
            timeOffset: 0,
            visibleStart: 0,
            visibleEnd: Double(composition.durationFrames) / Double(composition.frameRate),
            inheritedVolume: 1,
            inheritedMute: false,
            inheritedFadeInEndTime: nil,
            inheritedFadeOutStartTime: nil,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID,
            isWithinSoloScope: false,
            ancestors: &visited,
            into: &result
        )
        return result.enumerated().sorted {
            if $0.element.destinationStartFrame != $1.element.destinationStartFrame {
                return $0.element.destinationStartFrame < $1.element.destinationStartFrame
            }
            if $0.element.trackIndex != $1.element.trackIndex {
                return $0.element.trackIndex > $1.element.trackIndex
            }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    private static func containsLayer(
        _ layerID: UUID,
        in composition: TimelineComposition,
        project: EditorProject,
        visited: inout Set<UUID>
    ) -> Bool {
        guard visited.insert(composition.id).inserted else { return false }
        defer { visited.remove(composition.id) }
        if composition.layers.contains(where: { $0.id == layerID }) { return true }
        for layer in composition.layers where layer.source == .precomposition {
            guard let nestedID = layer.precompositionID,
                  let nested = project.compositions.first(where: { $0.id == nestedID }) else { continue }
            if containsLayer(layerID, in: nested, project: project, visited: &visited) { return true }
        }
        return false
    }

    private static func appendSegments(
        in composition: TimelineComposition,
        project: EditorProject,
        rootFrameRate: Int,
        timeOffset: Double,
        visibleStart: Double,
        visibleEnd: Double,
        inheritedVolume: Double,
        inheritedMute: Bool,
        inheritedFadeInEndTime: Double?,
        inheritedFadeOutStartTime: Double?,
        soloLayerID: UUID?,
        hiddenLayerID: UUID?,
        isWithinSoloScope: Bool,
        ancestors: inout Set<UUID>,
        into result: inout [TimelineAudioSegment]
    ) {
        guard rootFrameRate > 0, composition.frameRate > 0,
              !ancestors.contains(composition.id) else { return }
        ancestors.insert(composition.id)
        defer { ancestors.remove(composition.id) }

        let frameRate = Double(composition.frameRate)
        let visibleLayerIDs = TimelineFrameScheduler.visibleLayerIDs(in: composition)
        let hiddenLayerIDs = hiddenLayerID.map {
            TimelineFrameScheduler.descendantLayerIDs(in: composition, of: [$0])
        } ?? []
        let soloIncludedLayerIDs = TimelineFrameScheduler.soloIncludedLayerIDs(in: composition, soloLayerID: soloLayerID, includeAdjustmentDependencies: false)

        for layer in composition.layers where visibleLayerIDs.contains(layer.id) {
            guard !hiddenLayerIDs.contains(layer.id) else { continue }
            if layer.source == .precomposition, layer.timeRemapKeyframes?.isEmpty == false {
                continue
            }
            let matchesSolo = soloIncludedLayerIDs?.contains(layer.id) ?? false
            let nestedContainsSolo: Bool
            if let soloLayerID, layer.source == .precomposition,
               let nestedID = layer.precompositionID,
               let nested = project.compositions.first(where: { $0.id == nestedID }) {
                var searchPath = ancestors
                nestedContainsSolo = containsLayer(
                    soloLayerID,
                    in: nested,
                    project: project,
                    visited: &searchPath
                )
            } else {
                nestedContainsSolo = false
            }
            let hasSoloInComposition = soloIncludedLayerIDs != nil
            let isAllowedBySolo = !hasSoloInComposition
                || isWithinSoloScope
                || matchesSolo
                || nestedContainsSolo
            guard isAllowedBySolo else { continue }
            let childSoloScope = isWithinSoloScope || matchesSolo || nestedContainsSolo
            let settings = layer.audioSettings ?? TimelineAudioSettings()
            let volume = inheritedVolume * (settings.volume.isFinite ? min(max(settings.volume, 0), 4) : 1)
            let isMuted = inheritedMute || settings.isMuted
            if layer.source == .precomposition, let nestedID = layer.precompositionID,
               let nested = project.compositions.first(where: { $0.id == nestedID }) {
                let nestedStart = timeOffset + Double(layer.startFrame) / frameRate
                let nestedEnd = min(
                    visibleEnd,
                    nestedStart + Double(max(layer.durationFrames, 0)) / frameRate
                )
                guard nestedEnd > max(visibleStart, nestedStart) else { continue }
                let ownFadeInEnd = settings.fadeInFrames > 0
                    ? nestedStart + Double(settings.fadeInFrames) / frameRate
                    : nil
                let ownFadeOutStart = settings.fadeOutFrames > 0
                    ? nestedEnd - Double(settings.fadeOutFrames) / frameRate
                    : nil
                let combinedFadeInEnd = [inheritedFadeInEndTime, ownFadeInEnd].compactMap { $0 }.max()
                let combinedFadeOutStart = [inheritedFadeOutStartTime, ownFadeOutStart].compactMap { $0 }.min()
                appendSegments(
                    in: nested,
                    project: project,
                    rootFrameRate: rootFrameRate,
                    timeOffset: nestedStart,
                    visibleStart: max(visibleStart, nestedStart),
                    visibleEnd: nestedEnd,
                    inheritedVolume: volume,
                    inheritedMute: isMuted,
                    inheritedFadeInEndTime: combinedFadeInEnd,
                    inheritedFadeOutStartTime: combinedFadeOutStart,
                    soloLayerID: soloLayerID,
                    hiddenLayerID: hiddenLayerID,
                    isWithinSoloScope: childSoloScope,
                    ancestors: &ancestors,
                    into: &result
                )
                continue
            }

            guard layer.source == .media,
                  let mediaID = layer.sourceMediaID,
                  let asset = project.media.first(where: { $0.id == mediaID }),
                  asset.kind == .audio || asset.kind == .video else { continue }

            let clips = layer.clips.isEmpty
                ? [TimelineClip(id: layer.id, mediaID: mediaID, trackIndex: layer.trackIndex,
                    startFrame: layer.startFrame, sourceStartFrame: 0, durationFrames: layer.durationFrames)]
                : layer.clips
            let firstClipStartFrame = clips.map(\.startFrame).min() ?? layer.startFrame
            let lastClipEndFrame = clips.map(\.endFrame).max() ?? layer.endFrame

            for clip in clips {
                guard !clip.holdsSourceFrame,
                      clip.startFrame < composition.durationFrames else { continue }
                let duration = min(
                    max(clip.maximumPlayableDurationFrames, 0),
                    composition.durationFrames - clip.startFrame
                )
                guard duration > 0 else { continue }
                let rate = clip.playbackRate.isFinite ? min(max(clip.playbackRate, 0.05), 16) : 1
                let localStart = Double(clip.startFrame) / frameRate
                let localDuration = Double(duration) / frameRate
                let destinationStartSeconds = timeOffset + localStart
                let destinationEndSeconds = destinationStartSeconds + localDuration
                let clippedStart = max(destinationStartSeconds, visibleStart)
                let clippedEnd = min(destinationEndSeconds, visibleEnd)
                guard clippedEnd > clippedStart else { continue }

                let trimDeltaSeconds = clippedStart - destinationStartSeconds
                let destinationStartFrame = max(Int((clippedStart * Double(rootFrameRate)).rounded()), 0)
                let destinationDurationFrames = max(Int(((clippedEnd - clippedStart) * Double(rootFrameRate)).rounded()), 1)
                let localOffsetFrames = trimDeltaSeconds * frameRate

                let remapKeyframes = (layer.timeRemapKeyframes ?? []).map { keyframe -> TimelineKeyframe in
                    var mapped = keyframe
                    let compositionFrame = TimelineKeyframeEditing.compositionFrame(
                        localFrame: keyframe.frame,
                        layerStartFrame: layer.startFrame
                    )
                    mapped.frame = max(Int(((timeOffset + Double(compositionFrame) / frameRate) * Double(rootFrameRate)).rounded()), 0)
                    mapped.property = "timeRemap"
                    return mapped
                }.sorted { $0.frame < $1.frame }

                let exactSourceStartFrame: Double
                if !remapKeyframes.isEmpty {
                    let evaluator = TimelineGraphEngine.makeEvaluator(
                        keyframes: remapKeyframes,
                        property: "timeRemap",
                        fallback: [Double(clip.sourceStartFrame)]
                    )
                    guard let mappedSourceFrame = evaluator.value(at: Double(destinationStartFrame)).first,
                          mappedSourceFrame.isFinite,
                          mappedSourceFrame > -Double(Int.max - 1),
                          mappedSourceFrame < Double(Int.max - 1) else { continue }
                    let maximumSourceFrame = clip.sourceDurationFrames.map {
                        max($0 - 1, 0)
                    } ?? (Int.max - 2)
                    exactSourceStartFrame = min(max(mappedSourceFrame, 0), Double(maximumSourceFrame))
                } else {
                    let direction = clip.reversesPlayback ? -1.0 : 1.0
                    exactSourceStartFrame = Double(max(clip.sourceStartFrame, 0))
                        + clip.sourceFramePhase
                        + direction * localOffsetFrames * rate
                }

                guard exactSourceStartFrame.isFinite,
                      exactSourceStartFrame >= 0,
                      exactSourceStartFrame < Double(Int.max) else { continue }
                let roundedSourceStartFrame = exactSourceStartFrame.rounded()
                let sourceStartFrame = Int(roundedSourceStartFrame)
                let sourceStartPhase = exactSourceStartFrame - roundedSourceStartFrame
                let sourceDurationValue = (localDuration * frameRate * rate).rounded(.up)
                guard sourceDurationValue.isFinite, sourceDurationValue >= 1,
                      sourceDurationValue < Double(Int.max) else { continue }

                let appliesLayerFadeIn = clip.startFrame == firstClipStartFrame
                let appliesLayerFadeOut = clip.endFrame == lastClipEndFrame
                let localFadeIn = appliesLayerFadeIn
                    ? Double(min(max(settings.fadeInFrames, 0), duration)) / frameRate
                    : 0
                let localFadeOut = appliesLayerFadeOut
                    ? Double(min(max(settings.fadeOutFrames, 0), duration)) / frameRate
                    : 0
                let clipFadeInEnd = destinationStartSeconds + localFadeIn
                let clipFadeOutStart = destinationEndSeconds - localFadeOut
                let effectiveFadeInEnd = max(inheritedFadeInEndTime ?? destinationStartSeconds, clipFadeInEnd)
                let effectiveFadeOutStart = min(inheritedFadeOutStartTime ?? destinationEndSeconds, clipFadeOutStart)
                let fadeIn = min(
                    max(Int((max(effectiveFadeInEnd - clippedStart, 0) * Double(rootFrameRate)).rounded()), 0),
                    destinationDurationFrames
                )
                let fadeOut = min(
                    max(Int((max(clippedEnd - effectiveFadeOutStart, 0) * Double(rootFrameRate)).rounded()), 0),
                    max(destinationDurationFrames - fadeIn, 0)
                )

                let volumeKeyframes = (settings.volumeKeyframes ?? []).map { keyframe -> TimelineKeyframe in
                    var mapped = keyframe
                    let compositionFrame = TimelineKeyframeEditing.compositionFrame(
                        localFrame: keyframe.frame,
                        layerStartFrame: layer.startFrame
                    )
                    let localSeconds = Double(compositionFrame) / frameRate
                    mapped.frame = max(Int(((timeOffset + localSeconds) * Double(rootFrameRate)).rounded()), 0)
                    mapped.property = "audioVolume"
                    mapped.values = keyframe.values.map { min(max($0 * inheritedVolume, 0), 4) }
                    return mapped
                }.sorted { $0.frame < $1.frame }

                result.append(TimelineAudioSegment(
                    id: clip.id,
                    layerID: layer.id,
                    mediaID: mediaID,
                    trackIndex: layer.trackIndex,
                    sourceStartFrame: sourceStartFrame,
                    sourceStartPhase: sourceStartPhase,
                    destinationStartFrame: destinationStartFrame,
                    durationFrames: destinationDurationFrames,
                    sourceDurationFrames: max(Int(sourceDurationValue), 1),
                    sourceFrameRate: composition.frameRate,
                    isReversed: remapKeyframes.isEmpty && clip.reversesPlayback,
                    timeRemapKeyframes: remapKeyframes,
                    sourceFrameUpperBound: clip.sourceDurationFrames,
                    playbackRate: rate,
                    volume: min(max(volume, 0), 4),
                    isMuted: isMuted,
                    fadeInFrames: fadeIn,
                    fadeOutFrames: fadeOut,
                    volumeKeyframes: volumeKeyframes,
                    effects: settings.effects ?? []
                ))
            }
        }
    }

}
