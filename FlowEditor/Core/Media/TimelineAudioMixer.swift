import AVFoundation
import Foundation

enum TimelineAudioMixerError: LocalizedError {
    case mediaUnavailable(UUID)
    case compositionTrackUnavailable

    var errorDescription: String? {
        switch self {
        case .mediaUnavailable(let id):
            return "Audio media is missing from the project: \(id.uuidString)."
        case .compositionTrackUnavailable:
            return "Unable to allocate an audio track in the composition."
        }
    }
}

struct TimelineAudioComposition {
    let asset: AVMutableComposition
    let audioMix: AVMutableAudioMix
}

@MainActor
final class TimelineAudioMixer {
    func makePlayerItem(
        project: EditorProject,
        composition: TimelineComposition,
        repository: ProjectRepository,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) async throws -> AVPlayerItem? {
        guard let mixed = try await makeAudioComposition(
            project: project,
            composition: composition,
            repository: repository,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        ) else {
            return nil
        }
        let playerItem = AVPlayerItem(asset: mixed.asset)
        playerItem.audioMix = mixed.audioMix
        return playerItem
    }

    func makeAudioComposition(
        project: EditorProject,
        composition: TimelineComposition,
        repository: ProjectRepository,
        soloLayerID: UUID? = nil,
        hiddenLayerID: UUID? = nil
    ) async throws -> TimelineAudioComposition? {
        let segments = await Task.detached(priority: .utility) {
            TimelineAudioScheduler.segments(
                in: composition,
                project: project,
                soloLayerID: soloLayerID,
                hiddenLayerID: hiddenLayerID
            )
        }.value
        guard !segments.isEmpty else { return nil }

        let output = AVMutableComposition()
        let frameRate = Int32(TimelineTimebase.normalizedFrameRate(composition.frameRate))
        var sourceAssets: [UUID: (asset: AVURLAsset, tracks: [AVAssetTrack])] = [:]
        var mixParameters: [AVAudioMixInputParameters] = []

        for segment in segments {
            try Task.checkCancellation()
            guard let media = project.media.first(where: { $0.id == segment.mediaID }) else {
                throw TimelineAudioMixerError.mediaUnavailable(segment.mediaID)
            }
            let sourceURL = try repository.mediaURL(for: media, projectID: project.id)
            let activeEffects = segment.effects.filter(\.isEnabled)
            if !activeEffects.isEmpty || segment.isReversed || !segment.timeRemapKeyframes.isEmpty {
                let processedURL: URL
                do {
                    processedURL = try await TimelineAudioEffectRenderer.renderSegment(
                        sourceURL: sourceURL,
                        segment: segment,
                        frameRate: composition.frameRate
                    )
                } catch AudioExtractionError.sourceHasNoAudio {
                    continue
                }
                let processedAsset = AVURLAsset(url: processedURL)
                let processedTracks = try await processedAsset.loadTracks(withMediaType: .audio)
                for processedTrack in processedTracks {
                    let sourceRange = try await processedTrack.load(.timeRange)
                    guard CMTIME_IS_NUMERIC(sourceRange.start),
                          CMTIME_IS_NUMERIC(sourceRange.duration),
                          CMTimeCompare(sourceRange.duration, .zero) > 0 else { continue }
                    guard let destinationTrack = output.addMutableTrack(
                        withMediaType: .audio,
                        preferredTrackID: kCMPersistentTrackID_Invalid
                    ) else {
                        throw TimelineAudioMixerError.compositionTrackUnavailable
                    }
                    let destinationStart = CMTime(value: Int64(segment.destinationStartFrame), timescale: frameRate)
                    let requestedDuration = CMTime(value: Int64(max(segment.durationFrames, 1)), timescale: frameRate)
                    let actualDuration = CMTimeMinimum(sourceRange.duration, requestedDuration)
                    try destinationTrack.insertTimeRange(
                        CMTimeRange(start: sourceRange.start, duration: actualDuration),
                        of: processedTrack,
                        at: destinationStart
                    )
                    let parameters = AVMutableAudioMixInputParameters(track: destinationTrack)
                    parameters.setVolume(1, at: destinationStart)
                    mixParameters.append(parameters)
                }
                continue
            }

            let tracks: [AVAssetTrack]
            if let cached = sourceAssets[segment.mediaID] {
                tracks = cached.tracks
            } else {
                let asset = AVURLAsset(url: sourceURL)
                let loaded = try await asset.loadTracks(withMediaType: .audio)
                sourceAssets[segment.mediaID] = (asset, loaded)
                tracks = loaded
            }

            for sourceTrack in tracks {
                try Task.checkCancellation()
                let sourceTimeRange = try await sourceTrack.load(.timeRange)
                guard CMTIME_IS_NUMERIC(sourceTimeRange.start),
                      CMTIME_IS_NUMERIC(sourceTimeRange.duration) else { continue }
                let sourceOffset = CMTime(
                    seconds: (Double(segment.sourceStartFrame) + segment.sourceStartPhase) / Double(max(segment.sourceFrameRate, 1)),
                    preferredTimescale: 60_000
                )
                let sourceStart = CMTimeAdd(sourceTimeRange.start, sourceOffset)
                let sourceEnd = CMTimeRangeGetEnd(sourceTimeRange)
                guard CMTIME_IS_NUMERIC(sourceStart),
                      CMTIME_IS_NUMERIC(sourceEnd),
                      CMTimeCompare(sourceStart, sourceEnd) < 0 else { continue }

                let sourceFrameRate = Int32(TimelineTimebase.normalizedFrameRate(segment.sourceFrameRate))
                let requestedSourceDuration = CMTime(value: Int64(segment.sourceDurationFrames), timescale: sourceFrameRate)
                let availableSourceDuration = CMTimeSubtract(sourceEnd, sourceStart)
                let actualSourceDuration = CMTimeMinimum(requestedSourceDuration, availableSourceDuration)
                guard CMTIME_IS_NUMERIC(actualSourceDuration), CMTimeCompare(actualSourceDuration, .zero) > 0 else {
                    continue
                }

                let destinationStart = CMTime(value: Int64(segment.destinationStartFrame), timescale: frameRate)
                let destinationDuration = CMTime(
                    value: Int64(max(segment.durationFrames, 1)),
                    timescale: frameRate
                )
                guard CMTIME_IS_NUMERIC(destinationDuration), CMTimeCompare(destinationDuration, .zero) > 0 else {
                    continue
                }
                guard let destinationTrack = output.addMutableTrack(
                    withMediaType: .audio,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                ) else {
                    throw TimelineAudioMixerError.compositionTrackUnavailable
                }
                let sourceRange = CMTimeRange(start: sourceStart, duration: actualSourceDuration)
                try destinationTrack.insertTimeRange(sourceRange, of: sourceTrack, at: destinationStart)
                destinationTrack.scaleTimeRange(
                    CMTimeRange(start: destinationStart, duration: actualSourceDuration),
                    toDuration: destinationDuration
                )

                let parameters = AVMutableAudioMixInputParameters(track: destinationTrack)
                if segment.isMuted {
                    parameters.setVolume(0, at: destinationStart)
                } else {
                    let actualDurationFrames = max(
                        Int((CMTimeGetSeconds(destinationDuration) * Double(frameRate)).rounded()),
                        1
                    )
                    let startFrame = segment.destinationStartFrame
                    let endFrame = startFrame + actualDurationFrames
                    var automationFrames = Set([startFrame, endFrame])
                    for keyframe in segment.volumeKeyframes where keyframe.frame > startFrame && keyframe.frame < endFrame {
                        automationFrames.insert(keyframe.frame)
                    }
                    if segment.fadeInFrames > 0 {
                        automationFrames.insert(min(startFrame + segment.fadeInFrames, endFrame))
                    }
                    if segment.fadeOutFrames > 0 {
                        automationFrames.insert(max(endFrame - segment.fadeOutFrames, startFrame))
                    }
                    let baseFrames = automationFrames.sorted()
                    let automation = TimelineGraphEngine.makeEvaluator(
                        keyframes: segment.volumeKeyframes,
                        property: "audioVolume",
                        fallback: [segment.volume]
                    )
                    func gain(at frame: Int) -> Float {
                        let evaluated = automation.value(at: Double(frame)).first ?? segment.volume
                        let animated = evaluated.isFinite ? evaluated : segment.volume
                        let fadeIn = segment.fadeInFrames > 0
                            ? min(max(Double(frame - startFrame) / Double(segment.fadeInFrames), 0), 1)
                            : 1
                        let fadeOut = segment.fadeOutFrames > 0
                            ? min(max(Double(endFrame - frame) / Double(segment.fadeOutFrames), 0), 1)
                            : 1
                        let rawGain = animated * fadeIn * fadeOut
                        return Float(rawGain.isFinite ? min(max(rawGain, 0), 4) : 0)
                    }
                    let orderedFrames = TimelineGraphEngine.adaptiveSampleFrames(
                        between: baseFrames,
                        maximumInterval: 6,
                        tolerance: 0.001,
                        valueAt: { Double(gain(at: $0)) }
                    )
                    if let firstFrame = orderedFrames.first {
                        parameters.setVolume(gain(at: firstFrame), at: CMTime(value: Int64(firstFrame), timescale: frameRate))
                    }
                    for pair in zip(orderedFrames, orderedFrames.dropFirst()) {
                        let (fromFrame, toFrame) = pair
                        guard toFrame > fromFrame else { continue }
                        parameters.setVolumeRamp(
                            fromStartVolume: gain(at: fromFrame),
                            toEndVolume: gain(at: toFrame),
                            timeRange: CMTimeRange(
                                start: CMTime(value: Int64(fromFrame), timescale: frameRate),
                                duration: CMTime(value: Int64(toFrame - fromFrame), timescale: frameRate)
                            )
                        )
                    }
                }
                mixParameters.append(parameters)
            }
        }

        guard !mixParameters.isEmpty else { return nil }
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = mixParameters
        return TimelineAudioComposition(asset: output, audioMix: audioMix)
    }
}
