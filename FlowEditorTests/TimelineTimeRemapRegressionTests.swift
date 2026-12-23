import XCTest
@testable import FlowEditor

final class TimelineTimeRemapRegressionTests: XCTestCase {
    func testNearestSnapCandidateRespectsDistanceAndDeterministicTies() {
        XCTAssertEqual(
            TimelineEngine.nearestSnapCandidateFrame(101, candidates: [100, 102], tolerance: 2),
            100
        )
        XCTAssertEqual(
            TimelineEngine.nearestSnapCandidateFrame(108, candidates: [100, 110], tolerance: 2),
            110
        )
        XCTAssertNil(
            TimelineEngine.nearestSnapCandidateFrame(105, candidates: [100, 110], tolerance: 4)
        )
        XCTAssertNil(
            TimelineEngine.nearestSnapCandidateFrame(10, candidates: [], tolerance: 5)
        )
        XCTAssertNil(
            TimelineEngine.nearestSnapCandidateFrame(-10, candidates: [-12, -8], tolerance: 5)
        )
        XCTAssertEqual(
            TimelineEngine.snappedFrame(-3, candidates: [], tolerance: 5),
            0
        )
    }

    func testTrimStartCanExtendBackIntoAvailableForwardSourceFrames() throws {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 20,
            durationFrames: 10,
            sourceDurationFrames: 100
        )

        let extended = try XCTUnwrap(TimelineEngine.trimStart(clip, to: 5))

        XCTAssertEqual(extended.startFrame, 5)
        XCTAssertEqual(extended.sourceStartFrame, 15)
        XCTAssertEqual(extended.durationFrames, 15)
        XCTAssertEqual(extended.endFrame, clip.endFrame)
    }

    func testTrimPreviewBoundsMatchForwardAndReverseSourceAvailability() {
        let forward = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 100,
            sourceStartFrame: 20,
            durationFrames: 10,
            playbackRate: 2,
            sourceDurationFrames: 100
        )
        XCTAssertEqual(forward.minimumStartFrame, 90)
        XCTAssertEqual(forward.maximumEndFrame, 140)

        let reverse = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 100,
            sourceStartFrame: 50,
            durationFrames: 10,
            playbackRate: 2,
            isReversed: true,
            sourceDurationFrames: 100
        )
        XCTAssertEqual(reverse.minimumStartFrame, 76)
        XCTAssertEqual(reverse.maximumEndFrame, 126)

        let unknownReverse = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 100,
            sourceStartFrame: 50,
            durationFrames: 10,
            isReversed: true
        )
        XCTAssertEqual(unknownReverse.minimumStartFrame, 100)
    }

    func testTimelineCoordinateSpaceKeepsViewportIndependentFromPlayhead() {
        let layout = TimelineCoordinateSpace(
            laneWidth: 300,
            pointsPerSecond: 50,
            viewportCenterTime: 5
        )

        XCTAssertEqual(layout.x(forSeconds: 5), 150, accuracy: 0.001)
        XCTAssertEqual(layout.x(forSeconds: 7), 250, accuracy: 0.001)
        XCTAssertEqual(layout.x(forSeconds: 0), -100, accuracy: 0.001)
    }

    func testTrimEndCanExtendToAvailableSourceBoundary() throws {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 20,
            durationFrames: 10,
            sourceDurationFrames: 100
        )

        let extended = try XCTUnwrap(TimelineEngine.trimEnd(clip, to: 30))

        XCTAssertEqual(extended.startFrame, 10)
        XCTAssertEqual(extended.durationFrames, 20)
        XCTAssertEqual(extended.sourceFrame(atDestinationOffset: 19), 39)
        let sourceLimited = try XCTUnwrap(TimelineEngine.trimEnd(clip, to: 100))
        XCTAssertEqual(sourceLimited.durationFrames, 80)
        XCTAssertEqual(sourceLimited.endFrame, 90)
    }

    func testReverseTrimStartExtendsWithinKnownSourceDuration() throws {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 50,
            durationFrames: 10,
            isReversed: true,
            sourceDurationFrames: 100
        )

        let extended = try XCTUnwrap(TimelineEngine.trimStart(clip, to: 5))

        XCTAssertEqual(extended.startFrame, 5)
        XCTAssertEqual(extended.sourceStartFrame, 55)
        XCTAssertEqual(extended.durationFrames, 15)
        XCTAssertEqual(extended.endFrame, clip.endFrame)
    }

    func testRootSynchronizationKeepsLayerAndProjectClipTrackIndicesAligned() {
        var project = EditorProject.make(name: "Root track synchronization")
        let first = MediaAsset(id: UUID(), originalName: "First", relativePath: "Media/first.mov", kind: .video)
        let second = MediaAsset(id: UUID(), originalName: "Second", relativePath: "Media/second.mov", kind: .video)
        let firstClip = TimelineClip(mediaID: first.id, trackIndex: 3, startFrame: 0, durationFrames: 30)
        let secondClip = TimelineClip(mediaID: second.id, trackIndex: 4, startFrame: 0, durationFrames: 30)
        let firstLayer = TimelineLayer(
            id: first.id,
            name: first.originalName,
            trackIndex: 3,
            source: .media,
            sourceMediaID: first.id,
            clips: [firstClip],
            startFrame: 0,
            durationFrames: 30
        )
        let group = TimelineLayer(
            name: "Group",
            trackIndex: 10,
            source: .group,
            startFrame: 0,
            durationFrames: 30
        )
        project.media = [first, second]
        project.clips = [firstClip, secondClip]
        project.compositions[0].layers = [firstLayer, group]

        TimelineGraphEngine.synchronizeRoot(project: &project)

        let root = project.compositions[0]
        let secondLayer = root.layers.first(where: { $0.sourceMediaID == second.id })
        let synchronizedClip = project.clips.first(where: { $0.mediaID == second.id })
        XCTAssertEqual(secondLayer?.trackIndex, 11)
        XCTAssertEqual(secondLayer?.clips.first?.trackIndex, 11)
        XCTAssertEqual(synchronizedClip?.trackIndex, 11)
        XCTAssertEqual(root.layers.first(where: { $0.id == first.id })?.trackIndex, 3)
    }

    func testEnsureClipsPreservesExistingTrackOrderAndAppendsNewMedia() {
        let first = MediaAsset(id: UUID(), originalName: "First", relativePath: "Media/first.mov", kind: .video)
        let second = MediaAsset(id: UUID(), originalName: "Second", relativePath: "Media/second.mov", kind: .video)
        let third = MediaAsset(id: UUID(), originalName: "Third", relativePath: "Media/third.mov", kind: .video)
        let existing = [
            TimelineClip(mediaID: first.id, trackIndex: 9, startFrame: 0, durationFrames: 20),
            TimelineClip(mediaID: second.id, trackIndex: 2, startFrame: 5, durationFrames: 30)
        ]

        let result = TimelineEngine.ensureClips(
            media: [second, third, first],
            existing: existing,
            frameRate: 30,
            defaultDurationFrames: 90
        )
        let tracks = Dictionary(uniqueKeysWithValues: result.map { ($0.mediaID, $0.trackIndex) })

        XCTAssertEqual(tracks[first.id], 9)
        XCTAssertEqual(tracks[second.id], 2)
        XCTAssertEqual(tracks[third.id], 10)
    }

    func testReorderInsertionIndexAlwaysPlacesLayerBeforeTarget() {
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let order = [first, second, third]

        XCTAssertEqual(TimelineEngine.insertionIndex(before: third, movingLayerID: first, in: order), 1)
        XCTAssertEqual(TimelineEngine.insertionIndex(before: first, movingLayerID: third, in: order), 0)
        XCTAssertEqual(TimelineEngine.insertionIndex(before: third, movingLayerID: second, in: order), 1)
        XCTAssertEqual(TimelineEngine.insertionIndex(before: second, movingLayerID: first, in: order), 0)
        XCTAssertNil(TimelineEngine.insertionIndex(before: UUID(), movingLayerID: first, in: order))
    }

    func testAudioSchedulerRespectsGroupSoloAndVisibility() {
        var project = EditorProject.make(name: "Audio group state")
        let groupID = UUID()
        let groupedAudio = MediaAsset(
            id: UUID(),
            originalName: "Grouped audio",
            relativePath: "Media/grouped.m4a",
            kind: .audio
        )
        let unrelatedAudio = MediaAsset(
            id: UUID(),
            originalName: "Unrelated audio",
            relativePath: "Media/unrelated.m4a",
            kind: .audio
        )
        let groupedClip = TimelineClip(
            mediaID: groupedAudio.id,
            trackIndex: 0,
            startFrame: 0,
            durationFrames: 30,
            sourceDurationFrames: 100
        )
        let groupedLayer = TimelineLayer(
            id: groupedAudio.id,
            name: groupedAudio.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: groupedAudio.id,
            clips: [groupedClip],
            startFrame: 0,
            durationFrames: 30,
            parentLayerID: groupID
        )
        let group = TimelineLayer(
            id: groupID,
            name: "Audio Group",
            trackIndex: 2,
            source: .group,
            startFrame: 0,
            durationFrames: 30
        )
        let unrelatedLayer = TimelineLayer(
            id: unrelatedAudio.id,
            name: unrelatedAudio.originalName,
            trackIndex: 1,
            source: .media,
            sourceMediaID: unrelatedAudio.id,
            clips: [TimelineClip(mediaID: unrelatedAudio.id, trackIndex: 1, startFrame: 0, durationFrames: 30, sourceDurationFrames: 100)],
            startFrame: 0,
            durationFrames: 30
        )
        project.media = [groupedAudio, unrelatedAudio]
        project.compositions[0].layers = [group, groupedLayer, unrelatedLayer]

        let soloSegments = TimelineAudioScheduler.segments(
            in: project.compositions[0],
            project: project,
            soloLayerID: groupID
        )
        XCTAssertEqual(Set(soloSegments.map(\.layerID)), Set([groupedLayer.id]))

        project.compositions[0].layers[0].isVisible = false
        let hiddenSegments = TimelineAudioScheduler.segments(in: project.compositions[0], project: project)
        XCTAssertFalse(hiddenSegments.contains(where: { $0.layerID == groupedLayer.id }))
        XCTAssertTrue(hiddenSegments.contains(where: { $0.layerID == unrelatedLayer.id }))
    }

    func testGroupVisibilityAndLockPropagateToNestedChildren() {
        let groupID = UUID()
        let child = TimelineLayer(
            name: "Child",
            trackIndex: 0,
            source: .shape,
            startFrame: 0,
            durationFrames: 30,
            parentLayerID: groupID
        )
        let group = TimelineLayer(
            id: groupID,
            name: "Group",
            trackIndex: 1,
            source: .group,
            startFrame: 0,
            durationFrames: 30,
            isVisible: false,
            isLocked: true
        )
        let composition = TimelineComposition(
            name: "Group state",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 30,
            layers: [group, child]
        )

        XCTAssertTrue(TimelineFrameScheduler.activeLayers(in: composition, at: 5).isEmpty)
        XCTAssertEqual(TimelineFrameScheduler.lockedLayerIDs(in: composition), Set([groupID, child.id]))
    }

    func testSoloingGroupIncludesNestedDescendantsButExcludesUnrelatedLayers() throws {
        let groupID = UUID()
        let nestedGroupID = UUID()
        let child = TimelineLayer(
            name: "Child",
            trackIndex: 0,
            source: .shape,
            startFrame: 0,
            durationFrames: 30,
            parentLayerID: groupID
        )
        let nestedGroup = TimelineLayer(
            id: nestedGroupID,
            name: "Nested Group",
            trackIndex: 1,
            source: .group,
            startFrame: 0,
            durationFrames: 30,
            parentLayerID: groupID
        )
        let nestedChild = TimelineLayer(
            name: "Nested Child",
            trackIndex: 2,
            source: .text,
            startFrame: 0,
            durationFrames: 30,
            parentLayerID: nestedGroupID
        )
        let group = TimelineLayer(
            id: groupID,
            name: "Group",
            trackIndex: 3,
            source: .group,
            startFrame: 0,
            durationFrames: 30
        )
        let unrelated = TimelineLayer(
            name: "Unrelated",
            trackIndex: 4,
            source: .shape,
            startFrame: 0,
            durationFrames: 30
        )
        let composition = TimelineComposition(
            name: "Group solo",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 30,
            layers: [group, child, nestedGroup, nestedChild, unrelated]
        )

        let included = try XCTUnwrap(TimelineFrameScheduler.soloIncludedLayerIDs(in: composition, soloLayerID: groupID))
        XCTAssertEqual(included, Set([groupID, child.id, nestedGroupID, nestedChild.id]))

        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 5, soloLayerID: groupID)
        XCTAssertEqual(Set(active.map(\.id)), included)
        XCTAssertFalse(active.contains(where: { $0.id == unrelated.id }))
    }
    func testRequiredVisualSourceClassificationPreventsPartialComposites() {
        let videoID = UUID()
        let audioID = UUID()
        let video = MediaAsset(id: videoID, originalName: "Video", relativePath: "Media/video.mov", kind: .video)
        let audio = MediaAsset(id: audioID, originalName: "Audio", relativePath: "Media/audio.m4a", kind: .audio)
        let media = [video, audio]

        func layer(_ source: TimelineLayerSource, mediaID: UUID? = nil) -> TimelineLayer {
            TimelineLayer(
                name: source.rawValue,
                trackIndex: 0,
                source: source,
                sourceMediaID: mediaID,
                startFrame: 0,
                durationFrames: 10
            )
        }

        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.media, mediaID: videoID), media: media))
        XCTAssertFalse(TimelineFrameCompositor.requiresVisualSource(for: layer(.media, mediaID: audioID), media: media))
        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.media, mediaID: UUID()), media: media))
        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.shape), media: media))
        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.text), media: media))
        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.precomposition), media: media))
        XCTAssertTrue(TimelineFrameCompositor.requiresVisualSource(for: layer(.camera), media: media))
        XCTAssertFalse(TimelineFrameCompositor.requiresVisualSource(for: layer(.null), media: media))
        XCTAssertFalse(TimelineFrameCompositor.requiresVisualSource(for: layer(.group), media: media))
        XCTAssertFalse(TimelineFrameCompositor.requiresVisualSource(for: layer(.adjustment), media: media))
    }

    func testOverlappingLayersRemainActiveInStableTrackOrder() {
        let back = TimelineLayer(
            name: "Back", trackIndex: 0, source: .shape,
            startFrame: 0, durationFrames: 30
        )
        let front = TimelineLayer(
            name: "Front", trackIndex: 4, source: .shape,
            startFrame: 8, durationFrames: 12
        )
        let outside = TimelineLayer(
            name: "Outside", trackIndex: 2, source: .shape,
            startFrame: 21, durationFrames: 5
        )
        let hidden = TimelineLayer(
            name: "Hidden", trackIndex: 1, source: .shape,
            startFrame: 0, durationFrames: 30, isVisible: false
        )
        let composition = TimelineComposition(
            name: "Layer overlap", width: 100, height: 100, frameRate: 30,
            durationFrames: 30, layers: [front, outside, hidden, back]
        )

        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 10)
        XCTAssertEqual(active.map(\.id), [back.id, front.id])
    }

    func testOverlappingMediaLayersResolveIndependentSourceFrames() throws {
        let lowerMediaID = UUID()
        let upperMediaID = UUID()
        let lowerClip = TimelineClip(
            mediaID: lowerMediaID, trackIndex: 0, startFrame: 0,
            sourceStartFrame: 10, durationFrames: 20, sourceDurationFrames: 100
        )
        let upperClip = TimelineClip(
            mediaID: upperMediaID, trackIndex: 1, startFrame: 4,
            sourceStartFrame: 80, durationFrames: 10, sourceDurationFrames: 100
        )
        let lowerLayer = TimelineLayer(
            name: "Lower video", trackIndex: 0, source: .media,
            sourceMediaID: lowerMediaID, clips: [lowerClip],
            startFrame: 0, durationFrames: 20
        )
        let upperLayer = TimelineLayer(
            name: "Upper video", trackIndex: 1, source: .media,
            sourceMediaID: upperMediaID, clips: [upperClip],
            startFrame: 4, durationFrames: 10
        )
        let composition = TimelineComposition(
            name: "Independent source clocks", width: 100, height: 100, frameRate: 30,
            durationFrames: 20, layers: [upperLayer, lowerLayer]
        )

        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 6)
        XCTAssertEqual(active.map(\.id), [lowerLayer.id, upperLayer.id])
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: lowerLayer, at: 6), 16)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: upperLayer, at: 6), 82)
    }

    func testLayerWithMultipleClipsIsInactiveInsideTimelineGaps() throws {
        let mediaID = UUID()
        let firstClip = TimelineClip(
            mediaID: mediaID, trackIndex: 0, startFrame: 0,
            sourceStartFrame: 12, durationFrames: 5, sourceDurationFrames: 100
        )
        let secondClip = TimelineClip(
            mediaID: mediaID, trackIndex: 0, startFrame: 12,
            sourceStartFrame: 40, durationFrames: 6, sourceDurationFrames: 100
        )
        let segmented = TimelineLayer(
            name: "Segmented video", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [firstClip, secondClip],
            startFrame: 0, durationFrames: 24
        )
        let overlay = TimelineLayer(
            name: "Overlay", trackIndex: 1, source: .shape,
            startFrame: 0, durationFrames: 24
        )
        let composition = TimelineComposition(
            name: "Clip gaps", width: 100, height: 100, frameRate: 30,
            durationFrames: 24, layers: [segmented, overlay]
        )

        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: composition, at: 3).map(\.id), [segmented.id, overlay.id])
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: segmented, at: 3), 15)
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: composition, at: 8).map(\.id), [overlay.id])
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: segmented, at: 8))
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: composition, at: 14).map(\.id), [segmented.id, overlay.id])
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: segmented, at: 14), 42)
    }

    func testFrameBlendNeverRequestsPastLastSourceFrame() throws {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID, trackIndex: 0, startFrame: 5, sourceStartFrame: 0,
            durationFrames: 20, sourceDurationFrames: 30
        )
        let layer = TimelineLayer(
            name: "Boundary Remap", trackIndex: 0, source: .media, sourceMediaID: mediaID,
            clips: [clip],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [-2]),
                TimelineKeyframe(frame: 19, property: "timeRemap", values: [29.5])
            ],
            timeRemapInterpolation: .frameBlend, startFrame: 5, durationFrames: 20
        )

        XCTAssertNil(TimelineFrameScheduler.sourceFrameSample(for: layer, at: 4))
        let belowZero = try XCTUnwrap(TimelineFrameScheduler.sourceFrameSample(for: layer, at: 5))
        XCTAssertEqual(belowZero.lowerFrame, 0)
        XCTAssertEqual(belowZero.upperFrame, 1)
        XCTAssertEqual(belowZero.blendFraction, 0, accuracy: 0.000001)

        let fractionalLast = try XCTUnwrap(TimelineFrameScheduler.sourceFrameSample(for: layer, at: 24))
        XCTAssertEqual(fractionalLast.lowerFrame, 29)
        XCTAssertEqual(fractionalLast.upperFrame, 29)
        XCTAssertEqual(fractionalLast.blendFraction, 0, accuracy: 0.000001)
        XCTAssertNil(TimelineFrameScheduler.sourceFrameSample(for: layer, at: 25))
    }

    func testNonMonotonicRemapEvaluatesSourceFramesWithoutMonotonicAssumptions() throws {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID, trackIndex: 0, startFrame: 0, sourceStartFrame: 0,
            durationFrames: 12, sourceDurationFrames: 20
        )
        let layer = TimelineLayer(
            name: "Non-Monotonic Remap", trackIndex: 0, source: .media, sourceMediaID: mediaID,
            clips: [clip],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [2]),
                TimelineKeyframe(frame: 5, property: "timeRemap", values: [14]),
                TimelineKeyframe(frame: 10, property: "timeRemap", values: [4])
            ],
            timeRemapInterpolation: .nearest,
            startFrame: 0,
            durationFrames: 12
        )

        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 0), 2)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 5), 14)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 10), 4)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 11), 4)
    }

    func testSplitPreservesFractionalBezierEvaluationForLayerLocalTracks() throws {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID, trackIndex: 0, startFrame: 10, sourceStartFrame: 0,
            durationFrames: 30, sourceDurationFrames: 100
        )
        func curve(_ property: String, from: Double, to: Double) -> [TimelineKeyframe] {
            [
                TimelineKeyframe(frame: 0, property: property, values: [from],
                    easeOutSpeed: [0.4], easeOutInfluence: [0.42]),
                TimelineKeyframe(frame: 30, property: property, values: [to],
                    easeInSpeed: [-0.2], easeInInfluence: [0.31])
            ]
        }
        let source = TimelineLayer(
            name: "Animated", trackIndex: 0, source: .media, sourceMediaID: mediaID,
            clips: [clip],
            keyframes: curve("opacity", from: 0, to: 100),
            timeRemapKeyframes: curve("timeRemap", from: 8, to: 38),
            startFrame: 10, durationFrames: 30,
            effects: [
                TimelineEffect(
                    kind: .brightnessContrast,
                    parameters: ["brightness": 0.1, "contrast": 1],
                    keyframes: curve("brightness", from: 0.1, to: 0.8)
                )
            ],
            audioSettings: TimelineAudioSettings(
                volumeKeyframes: curve("audioVolume", from: 0, to: 1),
                effects: [AudioEffectPackage(kind: .delay, parameters: ["delayTime": 0.3, "feedback": 20])]
            )
        )
        var composition = TimelineComposition(
            name: "Split Regression", width: 100, height: 100, frameRate: 30,
            durationFrames: 60, layers: [source]
        )
        let rightID = try XCTUnwrap(TimelineEngine.splitClipIntoNewLayer(clip.id, at: 23, in: &composition))
        let right: TimelineLayer = try XCTUnwrap(composition.layers.first(where: { $0.id == rightID }))
        XCTAssertEqual(right.audioSettings?.effects, source.audioSettings?.effects)
        let tracks: [(String, [TimelineKeyframe], [TimelineKeyframe])] = [
            ("opacity", source.keyframes, right.keyframes),
            ("brightness", source.effects?.first?.keyframes ?? [], right.effects?.first?.keyframes ?? []),
            ("timeRemap", source.timeRemapKeyframes ?? [], right.timeRemapKeyframes ?? []),
            ("audioVolume", source.audioSettings?.volumeKeyframes ?? [], right.audioSettings?.volumeKeyframes ?? [])
        ]
        for (property, originalKeys, rebasedKeys) in tracks {
            for localFrame in 0...17 {
                let original = TimelineGraphEngine.evaluate(
                    keyframes: originalKeys, property: property, at: localFrame + 13, fallback: [0]
                ).first ?? 0
                let rebased = TimelineGraphEngine.evaluate(
                    keyframes: rebasedKeys, property: property, at: localFrame, fallback: [0]
                ).first ?? 0
                XCTAssertEqual(rebased, original, accuracy: 0.0001, "Track \(property), frame \(localFrame)")
            }
        }
    }

    func testPrecomposePreservesSourceMappingAndLayerLocalTimeRemap() throws {
        let mediaID = UUID()
        let mediaLayer = TimelineLayer(
            name: "Retimed Media", trackIndex: 0, source: .media, sourceMediaID: mediaID,
            clips: [TimelineClip(
                mediaID: mediaID, trackIndex: 0, startFrame: 40, sourceStartFrame: 3,
                durationFrames: 24, sourceDurationFrames: 80
            )],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [3]),
                TimelineKeyframe(frame: 24, property: "timeRemap", values: [30],
                    easeInSpeed: [0], easeInInfluence: [0.35])
            ],
            timeRemapInterpolation: .frameBlend,
            startFrame: 40, durationFrames: 24,
            effects: [
                TimelineEffect(
                    kind: .brightnessContrast,
                    parameters: ["brightness": 0.2, "contrast": 1],
                    keyframes: [
                        TimelineKeyframe(frame: 0, property: "brightness", values: [0.2]),
                        TimelineKeyframe(frame: 24, property: "brightness", values: [0.9])
                    ]
                )
            ],
            audioSettings: TimelineAudioSettings(
                volumeKeyframes: [
                    TimelineKeyframe(frame: 0, property: "audioVolume", values: [1]),
                    TimelineKeyframe(frame: 24, property: "audioVolume", values: [0.5])
                ],
                effects: [AudioEffectPackage(kind: .reverb, parameters: ["preset": 3, "wetDryMix": 40])]
            )
        )
        let companion = TimelineLayer(name: "Companion", trackIndex: 1, source: .shape,
            startFrame: 44, durationFrames: 20)
        var parent = TimelineComposition(name: "Parent", width: 100, height: 100,
            frameRate: 30, durationFrames: 100, layers: [mediaLayer, companion])

        let nested: TimelineComposition = try XCTUnwrap(TimelineGraphEngine.precompose(
            parent: &parent, selectedLayerIDs: [mediaLayer.id, companion.id], name: "Nested"
        ))
        let nestedMedia: TimelineLayer = try XCTUnwrap(nested.layers.first(where: { $0.id == mediaLayer.id }))
        XCTAssertEqual(nestedMedia.startFrame, 0)
        XCTAssertEqual(nestedMedia.clips.first?.startFrame, 0)
        XCTAssertEqual(nestedMedia.timeRemapKeyframes?.map(\.frame), [0, 24])
        XCTAssertEqual(nestedMedia.effects?.first?.keyframes?.map(\.frame), [0, 24])
        XCTAssertEqual(nestedMedia.audioSettings?.effects, mediaLayer.audioSettings?.effects)
        XCTAssertEqual(nestedMedia.audioSettings?.volumeKeyframes?.map(\.frame), [0, 24])

        for parentFrame in 40...63 {
            let nestedFrame = parentFrame - 40
            let before = TimelineFrameScheduler.sourceFrameSample(for: mediaLayer, at: parentFrame)
            let after = TimelineFrameScheduler.sourceFrameSample(for: nestedMedia, at: nestedFrame)
            XCTAssertEqual(after?.lowerFrame, before?.lowerFrame)
            XCTAssertEqual(after?.upperFrame, before?.upperFrame)
            XCTAssertEqual(after?.blendFraction ?? -1, before?.blendFraction ?? -2, accuracy: 0.000001)
        }
    }
}

