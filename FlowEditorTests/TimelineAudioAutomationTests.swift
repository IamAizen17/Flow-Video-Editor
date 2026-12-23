import AVFoundation
import Foundation
import XCTest
@testable import FlowEditor

final class TimelineAudioAutomationTests: XCTestCase {
    func testFractionalFrameEvaluationProducesContinuousBezierGain() throws {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "audioVolume", values: [0],
                easeOutSpeed: [0], easeOutInfluence: [0.45]),
            TimelineKeyframe(frame: 60, property: "audioVolume", values: [1],
                easeInSpeed: [0], easeInInfluence: [0.45])
        ]
        let atThirty = try XCTUnwrap(TimelineGraphEngine.evaluate(
            keyframes: keyframes, property: "audioVolume", at: 30, fallback: [0]
        ).first)
        let atHalfFrame = try XCTUnwrap(TimelineGraphEngine.evaluate(
            keyframes: keyframes, property: "audioVolume", at: 30.5, fallback: [0]
        ).first)
        let atThirtyOne = try XCTUnwrap(TimelineGraphEngine.evaluate(
            keyframes: keyframes, property: "audioVolume", at: 31, fallback: [0]
        ).first)
        XCTAssertGreaterThan(atHalfFrame, atThirty)
        XCTAssertLessThan(atHalfFrame, atThirtyOne)
        XCTAssertTrue(atHalfFrame.isFinite)
    }

    func testAdaptiveSamplerBoundsEveryIntegerFrameInterpolationError() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "audioVolume", values: [0],
                easeOutSpeed: [0], easeOutInfluence: [0.45]),
            TimelineKeyframe(frame: 120, property: "audioVolume", values: [1],
                easeInSpeed: [0], easeInInfluence: [0.45])
        ]
        func valueAt(_ frame: Int) -> Double {
            TimelineGraphEngine.evaluate(
                keyframes: keyframes, property: "audioVolume", at: frame, fallback: [0]
            ).first ?? 0
        }
        let tolerance = 0.001
        let frames = TimelineGraphEngine.adaptiveSampleFrames(
            between: [0, 120], maximumInterval: 6, tolerance: tolerance, valueAt: valueAt
        )
        var maximumError = 0.0
        for pair in zip(frames, frames.dropFirst()) {
            let span = pair.1 - pair.0
            let start = valueAt(pair.0)
            let end = valueAt(pair.1)
            for frame in (pair.0 + 1)..<pair.1 {
                let progress = Double(frame - pair.0) / Double(span)
                let linear = start + (end - start) * progress
                maximumError = max(maximumError, abs(valueAt(frame) - linear))
            }
        }
        XCTAssertLessThanOrEqual(maximumError, tolerance + 0.000_001)
        XCTAssertLessThanOrEqual(zip(frames, frames.dropFirst()).map { $1 - $0 }.max() ?? 0, 6)
    }

    func testAudioSegmentsRetainFractionalSourceFramePhase() throws {
        var project = EditorProject.make(name: "Fractional audio source phase")
        let media = MediaAsset(
            originalName: "Audio",
            relativePath: "Media/audio.m4a",
            kind: .audio
        )
        let sourceClip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 0,
            sourceStartFrame: 10,
            durationFrames: 8,
            playbackRate: 0.5,
            sourceDurationFrames: 100
        )
        let (_, rightClip) = try XCTUnwrap(TimelineEngine.split(sourceClip, at: 1))
        let layer = TimelineLayer(
            id: media.id,
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [rightClip],
            startFrame: rightClip.startFrame,
            durationFrames: rightClip.durationFrames
        )
        project.media = [media]
        project.compositions[0].layers = [layer]
        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let segments = TimelineAudioScheduler.segments(in: root, project: project)
        let segment = try XCTUnwrap(segments.first)
        XCTAssertEqual(segment.sourceStartFrame, rightClip.sourceStartFrame)
        XCTAssertEqual(segment.sourceStartPhase, rightClip.sourceFramePhase, accuracy: 0.000001)
    }

    func testAdaptiveSamplerEnforcesIntervalAndRefinesNonFiniteCurveProbes() {
        let frames = TimelineGraphEngine.adaptiveSampleFrames(
            between: [0, 240],
            maximumInterval: 6,
            tolerance: 0.001,
            valueAt: { frame in
                if frame == 120 { return .nan }
                let progress = Double(frame) / 240
                return progress * progress
            }
        )
        XCTAssertTrue(frames.contains(120))
        XCTAssertEqual(frames.first, 0)
        XCTAssertEqual(frames.last, 240)
        XCTAssertLessThanOrEqual(zip(frames, frames.dropFirst()).map { $1 - $0 }.max() ?? 0, 6)
    }

    func testAudioAutomationKeyframesMapFromLayerLocalToCompositionFrames() throws {
        var project = EditorProject.make(name: "Audio automation local time")
        let media = MediaAsset(
            originalName: "Audio",
            relativePath: "Media/audio.m4a",
            kind: .audio
        )
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 120,
            sourceStartFrame: 0,
            durationFrames: 60,
            sourceDurationFrames: 120
        )
        let layer = TimelineLayer(
            id: media.id,
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            startFrame: 120,
            durationFrames: 60,
            audioSettings: TimelineAudioSettings(volumeKeyframes: [
                TimelineKeyframe(frame: 0, property: "audioVolume", values: [0.25]),
                TimelineKeyframe(frame: 30, property: "audioVolume", values: [1])
            ])
        )
        project.media = [media]
        project.compositions[0].durationFrames = 240
        project.compositions[0].layers = [layer]
        let composition = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))

        let segment = try XCTUnwrap(TimelineAudioScheduler.segments(in: composition, project: project).first)

        XCTAssertEqual(segment.volumeKeyframes.map(\.frame), [120, 150])
        XCTAssertEqual(segment.volumeKeyframes.map(\.values), [[0.25], [1]])
    }
    func testReverseAndHoldFrameAudioAreReportedInsteadOfSilentlyOmitted() throws {
        var project = EditorProject.make(name: "Unsupported audio clip modes")
        let media = MediaAsset(
            originalName: "Audio",
            relativePath: "Media/audio.m4a",
            kind: .audio
        )
        let reverseClip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 0,
            sourceStartFrame: 20,
            durationFrames: 10,
            isReversed: true,
            sourceDurationFrames: 30
        )
        let holdClip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 5,
            durationFrames: 10,
            isHoldFrame: true,
            sourceDurationFrames: 30
        )
        let layer = TimelineLayer(
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [reverseClip, holdClip],
            startFrame: 0,
            durationFrames: 20
        )
        project.media = [media]
        project.compositions[0].durationFrames = 30
        project.compositions[0].layers = [layer]
        let composition = try XCTUnwrap(project.compositions.first)

        let descriptions = TimelineAudioScheduler.unsupportedAudioClipDescriptions(
            in: composition,
            project: project
        )

        XCTAssertEqual(descriptions.count, 1)
        XCTAssertTrue(descriptions.contains(where: { $0.contains("intentionally silent") }))
        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.count, 1)
        XCTAssertTrue(try XCTUnwrap(segments.first).isReversed)
    }

    func testHiddenAudioLayerDoesNotReportUnsupportedClipModes() throws {
        var project = EditorProject.make(name: "Hidden audio layer")
        let media = MediaAsset(
            originalName: "Audio",
            relativePath: "Media/audio.m4a",
            kind: .audio
        )
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            sourceStartFrame: 20,
            durationFrames: 10,
            isReversed: true,
            sourceDurationFrames: 30
        )
        let layer = TimelineLayer(
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            isVisible: false
        )
        project.media = [media]
        project.compositions[0].layers = [layer]
        let composition = try XCTUnwrap(project.compositions.first)

        XCTAssertTrue(TimelineAudioScheduler.unsupportedAudioClipDescriptions(
            in: composition,
            project: project
        ).isEmpty)
    }

    func testTimeRemappedAudioLayerIsReportedAndNotScheduledAtIncorrectSpeed() throws {
        var project = EditorProject.make(name: "Time remapped audio")
        let media = MediaAsset(
            originalName: "Audio",
            relativePath: "Media/audio.m4a",
            kind: .audio
        )
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 0,
            sourceStartFrame: 0,
            durationFrames: 30,
            sourceDurationFrames: 120
        )
        let layer = TimelineLayer(
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [0]),
                TimelineKeyframe(frame: 30, property: "timeRemap", values: [60])
            ],
            startFrame: 0,
            durationFrames: 30
        )
        project.media = [media]
        project.compositions[0].durationFrames = 60
        project.compositions[0].layers = [layer]
        let composition = try XCTUnwrap(project.compositions.first)

        let descriptions = TimelineAudioScheduler.unsupportedAudioClipDescriptions(
            in: composition,
            project: project
        )

        XCTAssertTrue(descriptions.isEmpty)
        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(try XCTUnwrap(segments.first).timeRemapKeyframes.count, 2)
        XCTAssertEqual(try XCTUnwrap(segments.first).sourceFrameUpperBound, 120)
    }

    func testAudioSoloMuteAndVisibilityMatchVisualTrackSemantics() throws {
        var project = EditorProject.make(name: "Audio track state semantics")
        let soloMedia = MediaAsset(originalName: "Solo", relativePath: "Media/solo.m4a", kind: .audio)
        let ordinaryMedia = MediaAsset(originalName: "Ordinary", relativePath: "Media/ordinary.m4a", kind: .audio)
        let hiddenMedia = MediaAsset(originalName: "Hidden", relativePath: "Media/hidden.m4a", kind: .audio)

        func makeLayer(_ media: MediaAsset, track: Int, solo: Bool = false, visible: Bool = true, muted: Bool = false) -> TimelineLayer {
            let clip = TimelineClip(
                mediaID: media.id,
                trackIndex: track,
                startFrame: 0,
                sourceStartFrame: 0,
                durationFrames: 30,
                sourceDurationFrames: 60
            )
            return TimelineLayer(
                name: media.originalName,
                trackIndex: track,
                source: .media,
                sourceMediaID: media.id,
                clips: [clip],
                startFrame: 0,
                durationFrames: 30,
                isVisible: visible,
                isSolo: solo,
                audioSettings: TimelineAudioSettings(isMuted: muted)
            )
        }

        let soloLayer = makeLayer(soloMedia, track: 0, solo: true, muted: true)
        let ordinaryLayer = makeLayer(ordinaryMedia, track: 1)
        let hiddenLayer = makeLayer(hiddenMedia, track: 2, visible: false)
        project.media = [soloMedia, ordinaryMedia, hiddenMedia]
        project.compositions[0].durationFrames = 30
        project.compositions[0].layers = [soloLayer, ordinaryLayer, hiddenLayer]
        let composition = try XCTUnwrap(project.compositions.first)

        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.map(\.layerID), [soloLayer.id])
        XCTAssertTrue(try XCTUnwrap(segments.first).isMuted)

        let visibleSoloLayers = TimelineFrameScheduler.activeLayers(in: composition, at: 0)
        XCTAssertEqual(visibleSoloLayers.map(\.id), [soloLayer.id])
    }

    func testNestedAudioUsesNestedSourceFrameRateAndRootDestinationFrameRate() throws {
        var project = EditorProject.make(name: "Nested audio frame-rate conversion")
        let media = MediaAsset(originalName: "Nested", relativePath: "Media/nested.m4a", kind: .audio)
        let clip = TimelineClip(mediaID: media.id, trackIndex: 0, startFrame: 0, sourceStartFrame: 0, durationFrames: 30, sourceDurationFrames: 90)
        let audioLayer = TimelineLayer(
            name: "Nested audio",
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [0]),
                TimelineKeyframe(frame: 30, property: "timeRemap", values: [30])
            ],
            startFrame: 0,
            durationFrames: 30,
            audioSettings: TimelineAudioSettings(volumeKeyframes: [
                TimelineKeyframe(frame: 0, property: "audioVolume", values: [0.5]),
                TimelineKeyframe(frame: 30, property: "audioVolume", values: [1])
            ])
        )
        let nested = TimelineComposition(name: "30 FPS nested", width: 1080, height: 1080, frameRate: 30, durationFrames: 30, layers: [audioLayer])
        let precompLayer = TimelineLayer(name: "Nested composition", trackIndex: 0, source: .precomposition, precompositionID: nested.id, startFrame: 0, durationFrames: 60)
        project.media = [media]
        project.compositions[0].frameRate = 60
        project.compositions[0].durationFrames = 60
        project.compositions[0].layers = [precompLayer]
        project.compositions.append(nested)

        let segments = TimelineAudioScheduler.segments(in: try XCTUnwrap(project.compositions.first), project: project)
        let segment = try XCTUnwrap(segments.first)
        XCTAssertEqual(segment.durationFrames, 60)
        XCTAssertEqual(segment.sourceDurationFrames, 30)
        XCTAssertEqual(segment.sourceFrameRate, 30)
        XCTAssertEqual(segment.sourceFrameUpperBound, 90)
        XCTAssertEqual(segment.destinationStartFrame, 0)
        XCTAssertEqual(segment.timeRemapKeyframes.map(\.frame), [0, 60])
        XCTAssertEqual(segment.volumeKeyframes.map(\.frame), [0, 60])
    }

    func testSplitKeepsFadeInAndFadeOutAtOuterClipBoundariesOnly() throws {
        var project = EditorProject.make(name: "Split audio fades")
        let media = MediaAsset(originalName: "Audio", relativePath: "Media/audio.m4a", kind: .audio)
        let clip = TimelineClip(mediaID: media.id, trackIndex: 0, startFrame: 0, sourceStartFrame: 0, durationFrames: 30, sourceDurationFrames: 90)
        let layer = TimelineLayer(name: "Audio", trackIndex: 0, source: .media, sourceMediaID: media.id, clips: [clip], startFrame: 0, durationFrames: 30, audioSettings: TimelineAudioSettings(fadeInFrames: 6, fadeOutFrames: 9))
        project.media = [media]
        project.compositions[0].durationFrames = 30
        project.compositions[0].layers = [layer]
        let splitID = try XCTUnwrap(TimelineEngine.splitClipIntoNewLayer(clip.id, at: 15, in: &project.compositions[0]))
        var splitMedia = media
        splitMedia.id = splitID
        project.media.append(splitMedia)

        let segments = TimelineAudioScheduler.segments(in: project.compositions[0], project: project)
            .sorted { $0.destinationStartFrame < $1.destinationStartFrame }
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].fadeInFrames, 6)
        XCTAssertEqual(segments[0].fadeOutFrames, 0)
        XCTAssertEqual(segments[1].fadeInFrames, 0)
        XCTAssertEqual(segments[1].fadeOutFrames, 9)
    }

    func testReversePCMRenderingReversesSamplesAndPreservesDuration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowReverseAudio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("ramp.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96_000)!
        buffer.frameLength = 96_000
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for frame in 0..<96_000 {
            let value = Float(frame) / 96_000
            channels[0][frame] = value
            channels[1][frame] = value
        }
        let sourceFile = try AVAudioFile(forWriting: sourceURL, settings: format.settings)
        try sourceFile.write(from: buffer)
        let segment = TimelineAudioSegment(
            id: UUID(), layerID: UUID(), mediaID: UUID(), trackIndex: 0,
            sourceStartFrame: 59, sourceStartPhase: 0,
            destinationStartFrame: 0, durationFrames: 30, sourceDurationFrames: 30,
            sourceFrameRate: 30, isReversed: true,
            playbackRate: 1, volume: 1, isMuted: false,
            fadeInFrames: 0, fadeOutFrames: 0, volumeKeyframes: [], effects: []
        )
        let outputURL = root.appendingPathComponent("reverse.caf")
        try TimelineAudioEffectRenderer.renderMappedSource(extractedURL: sourceURL, outputURL: outputURL, segment: segment, rootFrameRate: 30)
        let outputFile = try AVAudioFile(forReading: outputURL)
        XCTAssertEqual(outputFile.length, 48_000)
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        try outputFile.read(into: output, frameCount: 48_000)
        let outputChannels = try XCTUnwrap(output.floatChannelData)
        XCTAssertGreaterThan(outputChannels[0][0], outputChannels[0][47_999])
    }

    func testVariableRateRemapRendersContinuousSourceTraversal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowRemapAudio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("ramp.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96_000)!
        buffer.frameLength = 96_000
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for frame in 0..<96_000 {
            let value = Float(frame) / 96_000
            channels[0][frame] = value
            channels[1][frame] = value
        }
        let sourceFile = try AVAudioFile(forWriting: sourceURL, settings: format.settings)
        try sourceFile.write(from: buffer)
        let segment = TimelineAudioSegment(
            id: UUID(), layerID: UUID(), mediaID: UUID(), trackIndex: 0,
            sourceStartFrame: 0, sourceStartPhase: 0,
            destinationStartFrame: 0, durationFrames: 30, sourceDurationFrames: 60,
            sourceFrameRate: 30, isReversed: false,
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [0]),
                TimelineKeyframe(frame: 30, property: "timeRemap", values: [60])
            ],
            sourceFrameUpperBound: 60,
            playbackRate: 1, volume: 1, isMuted: false,
            fadeInFrames: 0, fadeOutFrames: 0, volumeKeyframes: [], effects: []
        )
        let outputURL = root.appendingPathComponent("remapped.caf")
        try TimelineAudioEffectRenderer.renderMappedSource(extractedURL: sourceURL, outputURL: outputURL, segment: segment, rootFrameRate: 30)
        let outputFile = try AVAudioFile(
            forReading: outputURL,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        XCTAssertEqual(outputFile.length, 48_000)
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        try outputFile.read(into: output, frameCount: 48_000)
        let outputChannels = try XCTUnwrap(output.floatChannelData)
        XCTAssertLessThan(outputChannels[0][0], 0.02)
        XCTAssertGreaterThan(outputChannels[0][47_999], 0.9)
    }

    func testAudioSchedulerScalesAcrossNinetySixSimultaneousTracks() {
        var project = EditorProject.make(name: "Audio scheduler stress")
        var media: [MediaAsset] = []
        var layers: [TimelineLayer] = []
        for index in 0..<96 {
            let asset = MediaAsset(originalName: "Track \(index)", relativePath: "Media/track-\(index).m4a", kind: .audio)
            let clip = TimelineClip(mediaID: asset.id, trackIndex: index, startFrame: 0, durationFrames: 1_800, sourceDurationFrames: 3_600)
            let automation = [
                TimelineKeyframe(frame: 0, property: "audioVolume", values: [0.5]),
                TimelineKeyframe(frame: 1_800, property: "audioVolume", values: [1])
            ]
            media.append(asset)
            layers.append(TimelineLayer(name: asset.originalName, trackIndex: index, source: .media, sourceMediaID: asset.id, clips: [clip], startFrame: 0, durationFrames: 1_800, audioSettings: TimelineAudioSettings(volumeKeyframes: automation)))
        }
        project.media = media
        project.compositions[0].durationFrames = 1_800
        project.compositions[0].layers = layers
        let segments = TimelineAudioScheduler.segments(in: project.compositions[0], project: project)
        XCTAssertEqual(segments.count, 96)
        XCTAssertEqual(Set(segments.map(\.layerID)).count, 96)
    }


    func testStationaryTimeRemapProducesSilenceInsteadOfHeldSampleAudio() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowHeldRemapAudio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceURL = root.appendingPathComponent("tone.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        buffer.frameLength = 48_000
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for frame in 0..<48_000 {
            let sample = Float(sin(Double(frame) * 2 * .pi * 440 / 48_000) * 0.2)
            channels[0][frame] = sample
            channels[1][frame] = sample
        }
        let sourceFile = try AVAudioFile(forWriting: sourceURL, settings: format.settings)
        try sourceFile.write(from: buffer)
        let segment = TimelineAudioSegment(
            id: UUID(), layerID: UUID(), mediaID: UUID(), trackIndex: 0,
            sourceStartFrame: 12, sourceStartPhase: 0,
            destinationStartFrame: 0, durationFrames: 30, sourceDurationFrames: 12,
            sourceFrameRate: 30, isReversed: false,
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [12], interpolation: .hold),
                TimelineKeyframe(frame: 30, property: "timeRemap", values: [12], interpolation: .hold)
            ],
            playbackRate: 1, volume: 1, isMuted: false,
            fadeInFrames: 0, fadeOutFrames: 0, volumeKeyframes: [], effects: []
        )
        let outputURL = root.appendingPathComponent("held.caf")
        try TimelineAudioEffectRenderer.renderMappedSource(extractedURL: sourceURL, outputURL: outputURL, segment: segment, rootFrameRate: 30)
        let outputFile = try AVAudioFile(forReading: outputURL)
        let output = AVAudioPCMBuffer(pcmFormat: outputFile.processingFormat, frameCapacity: 48_000)!
        try outputFile.read(into: output, frameCount: 48_000)
        let outputChannels = try XCTUnwrap(output.floatChannelData)
        let peak = (0..<48_000).map { abs(outputChannels[0][$0]) }.max() ?? 1
        XCTAssertLessThan(peak, 0.0001)
    }


    func testTimeRemappedPrecompositionAudioIsExplicitlyRejected() throws {
        var project = EditorProject.make(name: "Remapped precomposition audio")
        let media = MediaAsset(originalName: "Nested audio", relativePath: "Media/nested.m4a", kind: .audio)
        let clip = TimelineClip(mediaID: media.id, trackIndex: 0, startFrame: 0, durationFrames: 30, sourceDurationFrames: 90)
        let audioLayer = TimelineLayer(name: "Nested audio", trackIndex: 0, source: .media, sourceMediaID: media.id, clips: [clip], durationFrames: 30)
        let nested = TimelineComposition(name: "Nested", width: 1080, height: 1080, frameRate: 30, durationFrames: 30, layers: [audioLayer])
        let precompLayer = TimelineLayer(
            name: "Remapped precomp",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: nested.id,
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [0]),
                TimelineKeyframe(frame: 30, property: "timeRemap", values: [60])
            ],
            durationFrames: 30
        )
        project.media = [media]
        project.compositions[0].durationFrames = 30
        project.compositions[0].layers = [precompLayer]
        project.compositions.append(nested)

        let root = try XCTUnwrap(project.compositions.first)
        let warnings = TimelineAudioScheduler.unsupportedAudioClipDescriptions(in: root, project: project)
        XCTAssertTrue(warnings.contains(where: { $0.contains("Time-remapped precomposition audio is unsupported") }))
        XCTAssertTrue(TimelineAudioScheduler.segments(in: root, project: project).isEmpty)
    }


}

