import XCTest
@testable import FlowEditor

final class TimelineClipEditingTests: XCTestCase {
    func testSourceFrameMappingAcrossPlaybackModesAndRates() {
        let mediaID = UUID()
        let cases: [(String, TimelineClip, [Int], [Int?])] = [
            ("forward", TimelineClip(mediaID: mediaID, trackIndex: 0, sourceStartFrame: 10, durationFrames: 8, sourceDurationFrames: 100), [0, 1, 3], [10, 11, 13]),
            ("reverse", TimelineClip(mediaID: mediaID, trackIndex: 0, sourceStartFrame: 20, durationFrames: 8, isReversed: true, sourceDurationFrames: 100), [0, 1, 3], [20, 19, 17]),
            ("hold", TimelineClip(mediaID: mediaID, trackIndex: 0, sourceStartFrame: 7, durationFrames: 8, isHoldFrame: true, sourceDurationFrames: 100), [0, 3, 7], [7, 7, 7]),
            ("half-rate", TimelineClip(mediaID: mediaID, trackIndex: 0, sourceStartFrame: 10, durationFrames: 8, playbackRate: 0.5, sourceDurationFrames: 100), [0, 1, 2, 3], [10, 11, 11, 12]),
            ("double-rate", TimelineClip(mediaID: mediaID, trackIndex: 0, sourceStartFrame: 10, durationFrames: 8, playbackRate: 2, sourceDurationFrames: 100), [0, 1, 2, 3], [10, 12, 14, 16])
        ]
        for (name, clip, offsets, expected) in cases {
            XCTAssertEqual(offsets.map { clip.sourceFrame(atDestinationOffset: $0) }, expected, name)
        }
    }

    func testLeadingTrimExtendsWithinSourceBoundsInBothDirections() throws {
        let forward = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 20, durationFrames: 10, sourceDurationFrames: 100)
        let reverse = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 50, durationFrames: 10, isReversed: true, sourceDurationFrames: 100)
        let forwardExtended = try XCTUnwrap(TimelineEngine.trimStart(forward, to: 5))
        XCTAssertEqual(forwardExtended.startFrame, 5)
        XCTAssertEqual(forwardExtended.sourceStartFrame, 15)
        XCTAssertEqual(forwardExtended.durationFrames, 15)
        let reverseExtended = try XCTUnwrap(TimelineEngine.trimStart(reverse, to: 5))
        XCTAssertEqual(reverseExtended.startFrame, 5)
        XCTAssertEqual(reverseExtended.sourceStartFrame, 55)
        XCTAssertEqual(reverseExtended.durationFrames, 15)

        let forwardAtBoundary = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 3, durationFrames: 10, sourceDurationFrames: 100)
        XCTAssertNil(TimelineEngine.trimStart(forwardAtBoundary, to: 6))
        let reverseAtBoundary = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 95, durationFrames: 10, isReversed: true, sourceDurationFrames: 100)
        XCTAssertNil(TimelineEngine.trimStart(reverseAtBoundary, to: 5))
    }

    func testTrailingTrimCapsForwardAndReverseRetimedClips() throws {
        let forward = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 20, durationFrames: 5, playbackRate: 2, sourceDurationFrames: 30)
        let reverse = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 5, durationFrames: 5, playbackRate: 2, isReversed: true, sourceDurationFrames: 30)
        let forwardExtended = try XCTUnwrap(TimelineEngine.trimEnd(forward, to: 40))
        XCTAssertEqual(forwardExtended.durationFrames, 5)
        XCTAssertEqual(forwardExtended.endFrame, 15)
        let reverseExtended = try XCTUnwrap(TimelineEngine.trimEnd(reverse, to: 40))
        XCTAssertEqual(reverseExtended.durationFrames, 3)
        XCTAssertEqual(reverseExtended.endFrame, 13)
        XCTAssertNil(TimelineEngine.trimEnd(forward, to: 10))
    }

    func testHoldFrameCanExtendWithoutReadingPastItsSourceFrame() throws {
        let hold = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 7, durationFrames: 5, isHoldFrame: true, sourceDurationFrames: 8)
        let extended = try XCTUnwrap(TimelineEngine.trimEnd(hold, to: 100))
        XCTAssertEqual(extended.durationFrames, 90)
        XCTAssertEqual(extended.sourceFrame(atDestinationOffset: 89), 7)
        let invalidHold = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 8, durationFrames: 5, isHoldFrame: true, sourceDurationFrames: 8)
        XCTAssertNil(TimelineEngine.trimEnd(invalidHold, to: 20))
    }

    func testUnknownDurationUsesOnlyProvableSourceBounds() throws {
        let forward = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 20, durationFrames: 10)
        XCTAssertNil(TimelineEngine.trimEnd(forward, to: 30))
        let forwardLeading = try XCTUnwrap(TimelineEngine.trimStart(forward, to: 5))
        XCTAssertEqual(forwardLeading.sourceStartFrame, 15)

        let reverse = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 5, durationFrames: 3, isReversed: true)
        let reverseTrailing = try XCTUnwrap(TimelineEngine.trimEnd(reverse, to: 30))
        XCTAssertEqual(reverseTrailing.durationFrames, 6)
        XCTAssertEqual(reverseTrailing.sourceFrame(atDestinationOffset: 5), 0)
        XCTAssertNil(TimelineEngine.trimStart(reverse, to: 5))
    }

    func testMoveAndSplitPreserveSourceMapping() throws {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 2, startFrame: 10, sourceStartFrame: 40, durationFrames: 20, playbackRate: 1.5, sourceDurationFrames: 100)
        let moved = TimelineEngine.move(clip, to: 30)
        XCTAssertEqual(moved.sourceStartFrame, clip.sourceStartFrame)
        XCTAssertEqual((0..<clip.durationFrames).map { moved.sourceFrame(atDestinationOffset: $0) },
                       (0..<clip.durationFrames).map { clip.sourceFrame(atDestinationOffset: $0) })
        let (left, right) = try XCTUnwrap(TimelineEngine.split(clip, at: 20))
        XCTAssertEqual(left.endFrame, right.startFrame)
        XCTAssertEqual(left.sourceFrame(atDestinationOffset: 9), clip.sourceFrame(atDestinationOffset: 9))
        XCTAssertEqual(right.sourceStartFrame, clip.sourceFrame(atDestinationOffset: 10))
        XCTAssertEqual(right.endFrame, clip.endFrame)
    }

    func testFractionalSourcePhaseSurvivesSplitTrimAndPersistence() throws {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 10,
            durationFrames: 8,
            playbackRate: 0.5,
            sourceDurationFrames: 100
        )

        let (left, right) = try XCTUnwrap(TimelineEngine.split(clip, at: 11))
        for offset in 0..<right.durationFrames {
            XCTAssertEqual(
                right.sourceFrame(atDestinationOffset: offset),
                clip.sourceFrame(atDestinationOffset: offset + 1),
                "Split mapping diverged at right-segment offset \(offset)"
            )
        }

        let leadingTrim = try XCTUnwrap(TimelineEngine.trimStart(clip, to: 9))
        for offset in 0..<leadingTrim.durationFrames {
            XCTAssertEqual(
                leadingTrim.sourceFrame(atDestinationOffset: offset),
                clip.sourceFrame(atSignedDestinationOffset: offset - 1),
                "Leading-trim mapping diverged at offset \(offset)"
            )
        }

        let encoded = try JSONEncoder().encode(right)
        let decoded = try JSONDecoder().decode(TimelineClip.self, from: encoded)
        XCTAssertEqual(decoded.sourceFramePhase, right.sourceFramePhase, accuracy: 0.000001)
        for offset in 0..<decoded.durationFrames {
            XCTAssertEqual(decoded.sourceFrame(atDestinationOffset: offset), right.sourceFrame(atDestinationOffset: offset))
        }

        XCTAssertEqual(left.endFrame, right.startFrame)

        let reverse = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 20,
            durationFrames: 8,
            playbackRate: 0.5,
            isReversed: true,
            sourceDurationFrames: 100
        )
        let (_, reverseRight) = try XCTUnwrap(TimelineEngine.split(reverse, at: 11))
        for offset in 0..<reverseRight.durationFrames {
            XCTAssertEqual(
                reverseRight.sourceFrame(atDestinationOffset: offset),
                reverse.sourceFrame(atDestinationOffset: offset + 1)
            )
        }
        let reverseLeadingTrim = try XCTUnwrap(TimelineEngine.trimStart(reverse, to: 9))
        for offset in 0..<reverseLeadingTrim.durationFrames {
            XCTAssertEqual(
                reverseLeadingTrim.sourceFrame(atDestinationOffset: offset),
                reverse.sourceFrame(atSignedDestinationOffset: offset - 1)
            )
        }
    }

    func testSplitUpdatesLayerBoundsAndRootProjectClipMirrors() throws {
        var project = EditorProject.make(name: "Clip split mirror regression")
        let media = MediaAsset(
            originalName: "Source",
            relativePath: "Media/source.mov",
            kind: .video
        )
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 10,
            durationFrames: 20,
            sourceDurationFrames: 100
        )
        let layer = TimelineLayer(
            id: media.id,
            name: media.originalName,
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            startFrame: 10,
            durationFrames: 20
        )
        project.media = [media]
        project.clips = [clip]
        project.compositions[0].layers = [layer]

        let splitLayerID = try XCTUnwrap(
            TimelineEngine.splitClipIntoNewLayer(clip.id, at: 20, in: &project.compositions[0])
        )
        var splitAsset = media
        splitAsset.id = splitLayerID
        splitAsset.originalName += " Split"
        project.media.append(splitAsset)
        project.clips = project.compositions[0].layers.flatMap(\.clips)
        TimelineGraphEngine.synchronizeRoot(project: &project)

        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let originalLayer = try XCTUnwrap(root.layers.first(where: { $0.id == media.id }))
        let splitLayer = try XCTUnwrap(root.layers.first(where: { $0.id == splitLayerID }))
        XCTAssertEqual(originalLayer.startFrame, 10)
        XCTAssertEqual(originalLayer.durationFrames, 10)
        XCTAssertEqual(splitLayer.startFrame, 20)
        XCTAssertEqual(splitLayer.durationFrames, 10)
        XCTAssertEqual(
            Set(project.clips.map(\.id)),
            Set(root.layers.flatMap(\.clips).map(\.id))
        )
        XCTAssertEqual(
            project.clips.sorted { $0.startFrame < $1.startFrame }.map(\.id),
            root.layers.flatMap(\.clips).sorted { $0.startFrame < $1.startFrame }.map(\.id)
        )
    }

    func testTrimRespectsAdjacentClipBoundariesUnlessOverlapIsExplicit() throws {
        let first = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 0, sourceStartFrame: 0, durationFrames: 10, sourceDurationFrames: 100)
        let second = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 20, durationFrames: 10, sourceDurationFrames: 100)
        let third = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 30, sourceStartFrame: 40, durationFrames: 10, sourceDurationFrames: 100)
        let firstExtended = try XCTUnwrap(TimelineEngine.trimEnd(first, to: 25, adjacentClips: [first, second, third]))
        XCTAssertEqual(firstExtended.endFrame, second.startFrame)
        let secondLeading = try XCTUnwrap(TimelineEngine.trimStart(second, to: 5, adjacentClips: [first, second, third]))
        XCTAssertEqual(secondLeading.startFrame, first.endFrame)
        let explicitOverlap = try XCTUnwrap(TimelineEngine.trimEnd(first, to: 25, adjacentClips: [first, second], allowsOverlap: true))
        XCTAssertEqual(explicitOverlap.endFrame, 25)
    }

    func testMovingClipsCannotOverlapAdjacentSegmentsUnlessExplicit() throws {
        let previous = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 0, durationFrames: 10)
        let moving = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, durationFrames: 10)
        let next = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 25, durationFrames: 10)
        let siblings = [previous, moving, next]

        let clampedLeft = try XCTUnwrap(TimelineEngine.move(moving, to: 0, adjacentClips: siblings))
        XCTAssertEqual(clampedLeft.startFrame, previous.endFrame)
        let clampedRight = try XCTUnwrap(TimelineEngine.move(moving, to: 100, adjacentClips: siblings))
        XCTAssertEqual(clampedRight.startFrame, next.startFrame - moving.durationFrames)
        XCTAssertEqual(clampedRight.endFrame, next.startFrame)

        let explicitOverlap = try XCTUnwrap(
            TimelineEngine.move(moving, to: 30, adjacentClips: siblings, allowsOverlap: true)
        )
        XCTAssertEqual(explicitOverlap.startFrame, 30)
    }

    func testFrameZeroAndIntegerOverflowAreClamped() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 10, durationFrames: 5, sourceDurationFrames: 100)
        XCTAssertEqual(TimelineEngine.move(clip, to: Int.min).startFrame, 0)
        XCTAssertEqual(TimelineEngine.move(clip, by: Int.max).startFrame, Int.max)
        XCTAssertEqual(TimelineEngine.destinationFrame(startFrame: Int.max - 1, offset: 10), Int.max)
        XCTAssertEqual(TimelineEngine.trimEnd(clip, to: Int.max)?.durationFrames, 90)
    }
    func testSchedulerHandlesSeventyTracksAndSevenHundredClipsAcrossNestedCompositions() {
        func makeLayers(count: Int, clipsPerLayer: Int, trackOffset: Int = 0) -> [TimelineLayer] {
            (0..<count).map { layerIndex in
                let clips = (0..<clipsPerLayer).map { clipIndex in
                    TimelineClip(
                        mediaID: UUID(),
                        trackIndex: trackOffset + layerIndex,
                        startFrame: clipIndex * 30,
                        durationFrames: 30,
                        sourceDurationFrames: clipsPerLayer * 30
                    )
                }
                return TimelineLayer(
                    name: "Track \(trackOffset + layerIndex)",
                    trackIndex: trackOffset + layerIndex,
                    source: .null,
                    clips: clips,
                    startFrame: 0,
                    durationFrames: clipsPerLayer * 30
                )
            }
        }

        let nestedID = UUID()
        let nestedLayers = makeLayers(count: 10, clipsPerLayer: 10)
        let nested = TimelineComposition(
            id: nestedID,
            name: "Nested stress composition",
            width: 1080,
            height: 1080,
            frameRate: 30,
            durationFrames: 300,
            layers: nestedLayers
        )
        var rootLayers = makeLayers(count: 60, clipsPerLayer: 10)
        rootLayers.append(TimelineLayer(
            name: "Nested composition",
            trackIndex: 60,
            source: .precomposition,
            precompositionID: nestedID,
            startFrame: 0,
            durationFrames: 300
        ))
        let root = TimelineComposition(
            name: "Root stress composition",
            width: 1080,
            height: 1080,
            frameRate: 60,
            durationFrames: 300,
            layers: rootLayers
        )

        XCTAssertEqual(root.layers.count, 61)
        XCTAssertEqual(root.layers.flatMap(\.clips).count, 600)
        XCTAssertEqual(nested.layers.count, 10)
        XCTAssertEqual(nested.layers.flatMap(\.clips).count, 100)
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: root, at: 15).count, 61)

        let nestedFrame = TimelineFrameScheduler.nestedCompositionFrame(
            parentLocalFrame: 15,
            parentFrameRate: root.frameRate,
            nestedFrameRate: nested.frameRate,
            nestedDurationFrames: nested.durationFrames
        )
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: nested, at: nestedFrame).count, 10)
    }

}
