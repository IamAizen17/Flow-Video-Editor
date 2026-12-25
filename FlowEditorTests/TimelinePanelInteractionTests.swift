import XCTest
@testable import FlowEditor

final class TimelinePanelInteractionTests: XCTestCase {
    func testRulerScrubMapsFingerPositionToTimelineTime() {
        let layout = TimelineCoordinateSpace(
            laneWidth: 200,
            pointsPerSecond: 20,
            viewportCenterTime: 10
        )

        XCTAssertEqual(layout.seconds(forLaneX: 100), 10, accuracy: 0.0001)
        XCTAssertEqual(layout.seconds(forLaneX: 120), 11, accuracy: 0.0001)
        XCTAssertEqual(layout.seconds(forLaneX: 80), 9, accuracy: 0.0001)
    }

    func testRulerScrubClampsBeforeTimelineStart() {
        let layout = TimelineCoordinateSpace(
            laneWidth: 200,
            pointsPerSecond: 20,
            viewportCenterTime: 1
        )

        XCTAssertEqual(layout.seconds(forLaneX: 0), 0, accuracy: 0.0001)
    }

    func testHorizontalTimelinePanMovesTimeUnderTheCenterPlayhead() {
        var viewport = TimelineViewportModel()
        viewport.updateGeometry(laneWidth: 200, frameRate: 30, duration: 120)
        let initialCenter = viewport.centerTime

        viewport.pan(horizontalPoints: -34)

        XCTAssertEqual(viewport.centerTime, initialCenter + 1, accuracy: 0.0001)
        XCTAssertEqual(viewport.followMode, .off)
    }

    func testReverseTimelinePanMovesTimeBackwardUnderTheCenterPlayhead() {
        var viewport = TimelineViewportModel()
        viewport.updateGeometry(laneWidth: 200, frameRate: 30, duration: 120)
        let initialCenter = viewport.centerTime

        viewport.pan(horizontalPoints: 34)

        XCTAssertEqual(viewport.centerTime, initialCenter - 1, accuracy: 0.0001)
    }

    func testPrimarySelectionPrefersExplicitSelectedPrimary() {
        let first = UUID()
        let second = UUID()
        let third = UUID()

        XCTAssertEqual(
            TimelineLayerSelection.primarySelection(
                layerIDs: [first, second, third],
                selectedIDs: [first, second],
                preferredID: second
            ),
            second
        )
    }

    func testPrimarySelectionUsesTimelineOrderInsteadOfSetIterationOrder() {
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let selected: Set<UUID> = [third, first, second]

        for _ in 0..<20 {
            XCTAssertEqual(
                TimelineLayerSelection.primarySelection(
                    layerIDs: [second, first, third],
                    selectedIDs: selected
                ),
                second
            )
        }
    }

    func testPrimarySelectionReturnsNilForEmptyOrStaleSelection() {
        let first = UUID()
        let second = UUID()

        XCTAssertNil(
            TimelineLayerSelection.primarySelection(
                layerIDs: [first, second],
                selectedIDs: []
            )
        )
        XCTAssertNil(
            TimelineLayerSelection.primarySelection(
                layerIDs: [first, second],
                selectedIDs: [UUID()]
            )
        )
    }

    func testRangeSelectionClampsIndicesAndPreservesExistingSelection() {
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let existing = UUID()

        XCTAssertEqual(
            TimelineLayerSelection.rangeSelection(
                layerIDs: [first, second, third],
                anchorIndex: -4,
                targetIndex: 20,
                adding: [existing]
            ),
            [first, second, third, existing]
        )
    }

    func testLayerHierarchyKeepsVisualAndAudioTracksInSeparateStableGroups() {
        let visualBack = MediaAsset(originalName: "Visual back", relativePath: "v0", kind: .video)
        let visualFront = MediaAsset(originalName: "Visual front", relativePath: "v1", kind: .image)
        let audioBack = MediaAsset(originalName: "Audio back", relativePath: "a0", kind: .audio)
        let audioFront = MediaAsset(originalName: "Audio front", relativePath: "a1", kind: .audio)
        let clips = [
            TimelineClip(mediaID: visualBack.id, trackIndex: 0, startFrame: 0, durationFrames: 30),
            TimelineClip(mediaID: visualFront.id, trackIndex: 2, startFrame: 0, durationFrames: 30),
            TimelineClip(mediaID: audioBack.id, trackIndex: 0, startFrame: 0, durationFrames: 30),
            TimelineClip(mediaID: audioFront.id, trackIndex: 1, startFrame: 0, durationFrames: 30)
        ]
        let ordered = TimelineLayerHierarchy.orderedMedia(
            media: [visualBack, visualFront, audioBack, audioFront],
            clips: clips,
            parentIDs: [:],
            collapsedLayerIDs: []
        )
        XCTAssertEqual(ordered.map(\.id), [visualFront.id, visualBack.id, audioFront.id, audioBack.id])
    }

    func testLayerHierarchyExpansionAndCollapseAreDeterministic() {
        let parent = MediaAsset(originalName: "Parent", relativePath: "p", kind: .group)
        let child = MediaAsset(originalName: "Child", relativePath: "c", kind: .video)
        let sibling = MediaAsset(originalName: "Sibling", relativePath: "s", kind: .video)
        let clips = [
            TimelineClip(mediaID: parent.id, trackIndex: 2, startFrame: 0, durationFrames: 30),
            TimelineClip(mediaID: child.id, trackIndex: 1, startFrame: 0, durationFrames: 30),
            TimelineClip(mediaID: sibling.id, trackIndex: 0, startFrame: 0, durationFrames: 30)
        ]
        let parents = [child.id: parent.id]
        let expanded = TimelineLayerHierarchy.orderedMedia(
            media: [parent, child, sibling],
            clips: clips,
            parentIDs: parents,
            collapsedLayerIDs: []
        )
        let collapsed = TimelineLayerHierarchy.orderedMedia(
            media: [parent, child, sibling],
            clips: clips,
            parentIDs: parents,
            collapsedLayerIDs: [parent.id]
        )
        XCTAssertEqual(expanded.map(\.id), [parent.id, child.id, sibling.id])
        XCTAssertEqual(collapsed.map(\.id), [parent.id, sibling.id])
        XCTAssertEqual(TimelineLayerHierarchy.depth(of: child.id, parentIDs: parents), 1)
        XCTAssertTrue(TimelineLayerHierarchy.hasChildren(parent.id, parentIDs: parents))
        XCTAssertFalse(TimelineLayerHierarchy.hasChildren(child.id, parentIDs: parents))
    }

    func testCollapsingNestedGroupHidesAllDescendants() {
        let root = MediaAsset(originalName: "Root", relativePath: "root", kind: .group)
        let nested = MediaAsset(originalName: "Nested", relativePath: "nested", kind: .group)
        let child = MediaAsset(originalName: "Child", relativePath: "child", kind: .video)
        let sibling = MediaAsset(originalName: "Sibling", relativePath: "sibling", kind: .video)
        let media = [root, nested, child, sibling]
        let clips = media.enumerated().map {
            TimelineClip(mediaID: $0.element.id, trackIndex: media.count - $0.offset, startFrame: 0, durationFrames: 30)
        }
        let parents = [nested.id: root.id, child.id: nested.id]

        let collapsedNested = TimelineLayerHierarchy.orderedMedia(
            media: media,
            clips: clips,
            parentIDs: parents,
            collapsedLayerIDs: [nested.id]
        )
        XCTAssertEqual(collapsedNested.map(\.id), [root.id, nested.id, sibling.id])

        let collapsedRoot = TimelineLayerHierarchy.orderedMedia(
            media: media,
            clips: clips,
            parentIDs: parents,
            collapsedLayerIDs: [root.id]
        )
        XCTAssertEqual(collapsedRoot.map(\.id), [root.id, sibling.id])
    }


    func testGraphCurveGestureOwnershipPreventsPanPinchAndHandleConflicts() {
        var controller = TimelineInteractionController()

        XCTAssertTrue(controller.begin(.keyframeMove))
        XCTAssertFalse(controller.begin(.viewportPan))
        XCTAssertFalse(controller.begin(.pinchZoom))
        XCTAssertEqual(controller.owner, .keyframeMove)
        XCTAssertTrue(controller.commit(.keyframeMove))
        XCTAssertNil(controller.owner)
        XCTAssertEqual(controller.phase, .committed)

        XCTAssertTrue(controller.begin(.viewportPan))
        XCTAssertFalse(controller.begin(.keyframeMove))
        XCTAssertFalse(controller.begin(.pinchZoom))
        XCTAssertTrue(controller.cancel(.viewportPan))
        XCTAssertNil(controller.owner)
        XCTAssertEqual(controller.phase, .cancelled)

        XCTAssertTrue(controller.begin(.pinchZoom))
        XCTAssertFalse(controller.begin(.keyframeMove))
        XCTAssertTrue(controller.commit(.pinchZoom))
        XCTAssertNil(controller.owner)
    }

    func testGraphCurveGestureCancellationRestoresOriginalKeyframes() {
        let original = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0]),
            TimelineKeyframe(frame: 20, property: "opacity", values: [100])
        ]
        var transaction = TimelineGestureTransaction<[TimelineKeyframe]>()

        XCTAssertTrue(transaction.begin(with: original))
        var preview = original
        preview[0].setEase(dimension: 0, outgoingSpeed: 4, outgoingInfluence: 0.2)
        transaction.updatePreview(preview)

        XCTAssertNotEqual(transaction.previewValue, Optional(original))
        XCTAssertEqual(transaction.cancel(), Optional(original))
        XCTAssertFalse(transaction.isActive)
        XCTAssertNil(transaction.previewValue)
    }

}
