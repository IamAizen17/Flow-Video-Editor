import XCTest
@testable import FlowEditor

final class TimelineViewportModelTests: XCTestCase {

    func testRulerTicksUseCollisionFreeOneTwoFiveIntervals() {
        let cases: [(Double, Int)] = [
            (34, 30),
            (68, 30),
            (136, 30),
            (340, 30),
            (1_000, 60)
        ]

        for (pointsPerSecond, frameRate) in cases {
            let interval = TimelineRulerMetrics.tickInterval(
                pointsPerSecond: pointsPerSecond,
                frameRate: frameRate
            )
            XCTAssertGreaterThanOrEqual(interval * pointsPerSecond, 64 - 0.0001)
            XCTAssertTrue(interval.isFinite)
            XCTAssertGreaterThan(interval, 0)
            let frames = interval * Double(frameRate)
            XCTAssertEqual(frames, frames.rounded(), accuracy: 0.000001)
        }
    }

    func testRulerTickSpacingHandlesInvalidGeometrySafely() {
        let invalidGeometryInterval = TimelineRulerMetrics.tickInterval(pointsPerSecond: .nan, frameRate: 0)
        XCTAssertTrue(invalidGeometryInterval.isFinite)
        XCTAssertGreaterThanOrEqual(invalidGeometryInterval * 0.001, 64 - 0.0001)
        XCTAssertEqual(
            TimelineRulerMetrics.tickInterval(pointsPerSecond: 1_000, frameRate: 30),
            2.0 / 30.0,
            accuracy: 0.000001
        )
    }

    func testPanChangesViewportWithoutMovingPlayhead() {
        var viewport = TimelineViewportModel(centerTime: 10, playheadFrame: 90)
        viewport.updateGeometry(laneWidth: 340, frameRate: 30, duration: 120)
        let frame = viewport.playheadFrame
        let originalCenter = viewport.centerTime
        viewport.pan(horizontalPoints: 68)
        XCTAssertEqual(viewport.playheadFrame, frame)
        XCTAssertLessThan(viewport.centerTime, originalCenter)
        XCTAssertEqual(viewport.followMode, .off)
    }

    func testPanCannotMoveTimelineBeforeFrameZero() {
        var viewport = TimelineViewportModel(centerTime: 0)
        viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 60)
        viewport.pan(horizontalPoints: 10_000)
        XCTAssertEqual(viewport.centerTime, 0, accuracy: 0.000001)
        XCTAssertEqual(viewport.frame(atX: 200, frameRate: 30), 0)
    }

    func testRulerSeekDoesNotChangeViewportOffset() {
        var viewport = TimelineViewportModel(centerTime: 20, playheadFrame: 0)
        viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 120)
        let offset = viewport.offset
        viewport.seek(to: 900)
        XCTAssertEqual(viewport.offset, offset, accuracy: 0.000001)
        XCTAssertEqual(viewport.playheadFrame, 900)
    }

    func testSeekKeepsCenteredViewportAndTimelineContentAligned() {
        var viewport = TimelineViewportModel(centerTime: 4, followMode: .centered)
        viewport.updateGeometry(laneWidth: 360, frameRate: 30, duration: 120)

        for frame in [90, 450, 1_200, 2_400] {
            viewport.seek(to: frame, frameRate: 30)
            let transform = viewport.makeTransform(frameRate: 30)
            XCTAssertEqual(transform.x(forFrame: frame), 180, accuracy: 0.0001)
            XCTAssertEqual(viewport.centerTime, Double(frame) / 30, accuracy: 0.0001)
            XCTAssertEqual(transform.frame(atX: 180), frame)
        }
    }

    func testSeekPreservesManualViewportWhenFollowIsOff() {
        var viewport = TimelineViewportModel(centerTime: 20, followMode: .off)
        viewport.updateGeometry(laneWidth: 360, frameRate: 30, duration: 120)
        let originalOffset = viewport.offset

        viewport.seek(to: 900, frameRate: 30)

        XCTAssertEqual(viewport.offset, originalOffset, accuracy: 0.000001)
        XCTAssertEqual(viewport.makeTransform(frameRate: 30).x(forFrame: 900), (30 - originalOffset) * viewport.pointsPerSecond, accuracy: 0.0001)
    }

    func testZoomKeepsGestureAnchorTimeStable() {
        var viewport = TimelineViewportModel(centerTime: 30)
        viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 120)
        let anchorX = 85.0
        let anchorTime = viewport.offset + anchorX / viewport.pointsPerSecond
        viewport.zoom(by: 2.5, anchorX: anchorX)
        let updatedAnchorTime = viewport.offset + anchorX / viewport.pointsPerSecond
        XCTAssertEqual(updatedAnchorTime, anchorTime, accuracy: 0.000001)
    }

    func testPlaybackFollowModesAndManualNavigation() {
        var viewport = TimelineViewportModel(centerTime: 0, followMode: .centered)
        viewport.updateGeometry(laneWidth: 300, frameRate: 30, duration: 120)
        viewport.updatePlayback(frame: 900, frameRate: 30)
        XCTAssertEqual(viewport.centerTime, 30, accuracy: 0.000001)

        viewport.setFollowMode(.off, frameRate: 30)
        let manuallyChosenOffset = viewport.offset
        viewport.seek(to: 1_800)
        XCTAssertEqual(viewport.offset, manuallyChosenOffset, accuracy: 0.000001)

        viewport.setFollowMode(.edge, frameRate: 30)
        viewport.updatePlayback(frame: 3_600, frameRate: 30)
        XCTAssertTrue(viewport.visibleTimeRange.contains(120) || viewport.offset > manuallyChosenOffset)
    }


    func testCenteredPlaybackKeepsPlayheadAtViewportCenterAcrossFrameUpdates() {
        var viewport = TimelineViewportModel(centerTime: 0)
        viewport.updateGeometry(laneWidth: 360, frameRate: 30, duration: 120)
        viewport.setFollowMode(.centered, frameRate: 30)

        for frame in stride(from: 30, through: 1_800, by: 30) {
            viewport.updatePlayback(frame: frame, frameRate: 30)
            let transform = viewport.makeTransform(frameRate: 30)
            XCTAssertEqual(transform.x(forFrame: frame), 180, accuracy: 0.0001)
            XCTAssertEqual(viewport.centerTime, Double(frame) / 30, accuracy: 0.0001)
        }
    }

    func testZoomAroundPlayheadPreservesCenteredPlaybackViewport() {
        var viewport = TimelineViewportModel(centerTime: 0)
        viewport.updateGeometry(laneWidth: 360, frameRate: 30, duration: 120)
        viewport.setFollowMode(.centered, frameRate: 30)
        viewport.updatePlayback(frame: 600, frameRate: 30)
        let originalZoom = viewport.zoomScale

        viewport.zoom(by: 1.75, anchorX: 180)
        XCTAssertEqual(viewport.followMode, .off)
        viewport.setFollowMode(.centered, frameRate: 30)

        XCTAssertEqual(viewport.zoomScale, originalZoom * 1.75, accuracy: 0.0001)
        XCTAssertEqual(viewport.makeTransform(frameRate: 30).x(forFrame: 600), 180, accuracy: 0.0001)
    }

    func testManualPanSuspendsCenteredPlaybackFollowUntilExplicitlyResumed() {
        var viewport = TimelineViewportModel(centerTime: 0)
        viewport.updateGeometry(laneWidth: 360, frameRate: 30, duration: 120)
        viewport.setFollowMode(.centered, frameRate: 30)
        viewport.updatePlayback(frame: 300, frameRate: 30)

        viewport.pan(horizontalPoints: 90)
        XCTAssertEqual(viewport.followMode, .off)
        let manuallyChosenOffset = viewport.offset

        viewport.updatePlayback(frame: 330, frameRate: 30)
        XCTAssertEqual(viewport.followMode, .off)
        XCTAssertEqual(viewport.offset, manuallyChosenOffset, accuracy: 0.000001)
        XCTAssertNotEqual(
            viewport.makeTransform(frameRate: 30).x(forFrame: 330),
            180,
            accuracy: 0.0001
        )

        viewport.setFollowMode(.centered, frameRate: 30)
        viewport.updatePlayback(frame: 360, frameRate: 30)
        XCTAssertEqual(viewport.makeTransform(frameRate: 30).x(forFrame: 360), 180, accuracy: 0.0001)
    }

    func testFitCompositionAndSelectionRange() {
        var viewport = TimelineViewportModel()
        viewport.fitComposition(duration: 60, laneWidth: 360)
        XCTAssertEqual(viewport.visibleTimeRange.lowerBound, 0, accuracy: 0.000001)
        XCTAssertGreaterThanOrEqual(viewport.visibleTimeRange.upperBound, 60)

        viewport.fit(range: 12...18, duration: 60, laneWidth: 360)
        XCTAssertEqual(viewport.visibleTimeRange.lowerBound, 12, accuracy: 0.000001)
        XCTAssertEqual(viewport.visibleTimeRange.upperBound, 18, accuracy: 0.000001)
    }

    func testFrameAndSecondSteppingClampAndTimecodeRounding() {
        var viewport = TimelineViewportModel(playheadFrame: 0)
        viewport.stepFrames(-1)
        XCTAssertEqual(viewport.playheadFrame, 0)
        viewport.stepSeconds(2, frameRate: 30)
        XCTAssertEqual(viewport.playheadFrame, 60)
        viewport.stepFrames(1)
        XCTAssertEqual(viewport.playheadFrame, 61)
        XCTAssertEqual(TimelineViewportModel.frame(fromTimecode: "00:00:02:01", frameRate: 30), 61)
        XCTAssertNil(TimelineViewportModel.frame(fromTimecode: "00:60:00:00", frameRate: 30))
        XCTAssertNil(TimelineViewportModel.frame(fromTimecode: "00:00:00:30", frameRate: 30))
    }

    func testEdgeAutoScrollAndResponsiveGeometry() {
        var viewport = TimelineViewportModel(centerTime: 20)
        viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 120)
        let initialOffset = viewport.offset
        viewport.autoScroll(pointerX: 395)
        XCTAssertGreaterThan(viewport.offset, initialOffset)

        let offset = viewport.offset
        viewport.updateGeometry(laneWidth: 220, frameRate: 30, duration: 120)
        XCTAssertEqual(viewport.offset, offset, accuracy: 0.000001)
        XCTAssertGreaterThan(viewport.visibleTimeRange.upperBound, viewport.visibleTimeRange.lowerBound)
    }

    func testSharedVisibleRangeMapsIntoLayerLocalGraphTime() {
        var viewport = TimelineViewportModel(centerTime: 10)
        viewport.fit(range: 8...12, duration: 30, laneWidth: 340)
        let localRange = viewport.localFrameRange(relativeTo: 120, frameRate: 30)
        XCTAssertEqual(localRange.lowerBound, 120)
        XCTAssertEqual(localRange.upperBound, 240)
    }

    func testVeryLongTimelineAndIntegerOverflowRemainBounded() {
        var viewport = TimelineViewportModel(centerTime: Double(Int.max), playheadFrame: Int.max)
        viewport.updateGeometry(laneWidth: 500, frameRate: 240, duration: Double(Int.max))
        viewport.zoom(by: 1_000_000, anchorX: 250)
        viewport.stepFrames(Int.max)
        XCTAssertLessThanOrEqual(viewport.centerTime, TimelineViewportModel.maximumTimeSeconds)
        XCTAssertEqual(viewport.playheadFrame, Int.max)
        XCTAssertTrue(viewport.visibleTimeRange.lowerBound.isFinite)
        XCTAssertTrue(viewport.visibleTimeRange.upperBound.isFinite)
    }

    func testAnchoredZoomRemainsStableAtBothLaneEdgesAcrossIncrementalUpdates() {
        for anchorX in [0.0, 200.0, 400.0] {
            var viewport = TimelineViewportModel(centerTime: 24)
            viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 180)
            let anchoredTime = viewport.offset + anchorX / viewport.pointsPerSecond
            viewport.zoom(by: 1.4, anchorX: anchorX)
            viewport.zoom(by: 1.3, anchorX: anchorX)
            viewport.zoom(by: 1 / 1.2, anchorX: anchorX)
            let updatedTime = viewport.offset + anchorX / viewport.pointsPerSecond
            XCTAssertEqual(updatedTime, anchoredTime, accuracy: 0.000001)
        }
    }

    func testGeometryChangesPreserveViewportTimeOrigin() {
        var viewport = TimelineViewportModel(centerTime: 32, zoomScale: 1.5)
        viewport.updateGeometry(laneWidth: 420, frameRate: 30, duration: 240)
        let originalOffset = viewport.offset
        let originalVisibleStart = viewport.visibleTimeRange.lowerBound

        viewport.updateGeometry(laneWidth: 220, frameRate: 30, duration: 240)
        XCTAssertEqual(viewport.offset, originalOffset, accuracy: 0.000001)
        XCTAssertEqual(viewport.visibleTimeRange.lowerBound, originalVisibleStart, accuracy: 0.000001)

        viewport.updateGeometry(laneWidth: 720, frameRate: 30, duration: 240)
        XCTAssertEqual(viewport.offset, originalOffset, accuracy: 0.000001)
        XCTAssertGreaterThan(viewport.visibleTimeRange.upperBound, originalVisibleStart)
    }

    func testGestureArbiterRejectsConcurrentMutationsAndTracksCancellation() {
        var arbiter = TimelineInteractionController()
        XCTAssertTrue(arbiter.begin(.clipMove))
        XCTAssertEqual(arbiter.owner, .clipMove)
        XCTAssertEqual(arbiter.phase, .active)
        XCTAssertFalse(arbiter.begin(.viewportPan))
        XCTAssertFalse(arbiter.commit(.viewportPan))
        XCTAssertTrue(arbiter.cancel(.clipMove))
        XCTAssertNil(arbiter.owner)
        XCTAssertEqual(arbiter.phase, .cancelled)

        XCTAssertTrue(arbiter.begin(.rulerScrub))
        XCTAssertTrue(arbiter.commit(.rulerScrub))
        XCTAssertNil(arbiter.owner)
        XCTAssertEqual(arbiter.phase, .committed)
    }

    func testGestureTransactionRestoresSnapshotOnCancelAndKeepsPreviewOnCommit() {
        var transaction = TimelineGestureTransaction<TimelineViewportModel>()
        let original = TimelineViewportModel(centerTime: 12, playheadFrame: 90)
        var preview = original
        preview.pan(horizontalPoints: 68)

        XCTAssertTrue(transaction.begin(with: original))
        transaction.updatePreview(preview)
        XCTAssertEqual(transaction.cancel(), original)
        XCTAssertFalse(transaction.isActive)

        XCTAssertTrue(transaction.begin(with: original))
        transaction.updatePreview(preview)
        XCTAssertEqual(transaction.commit(), preview)
        XCTAssertFalse(transaction.isActive)
    }

    func testSharedTransformFrameDeltaSaturatesAtIntegerLimits() {
        var viewport = TimelineViewportModel(centerTime: 10)
        viewport.updateGeometry(laneWidth: 400, frameRate: 30, duration: 180)
        let transform = viewport.makeTransform(frameRate: 30)
        XCTAssertEqual(transform.frameDelta(forTranslation: Double.greatestFiniteMagnitude), Int.max)
        XCTAssertEqual(transform.frameDelta(forTranslation: -Double.greatestFiniteMagnitude), Int.min)
    }

    func testSharedViewportTransformAlignsTimelineAndGraphCoordinates() {
        var viewport = TimelineViewportModel(centerTime: 18, zoomScale: 1.7)
        viewport.updateGeometry(laneWidth: 420, frameRate: 30, duration: 180)

        let transform = viewport.makeTransform(frameRate: 30)
        let timelineLayout = TimelineCoordinateSpace(
            viewport: viewport,
            laneWidth: 420,
            frameRate: 30
        )

        for frame in [0, 30, 240, 540, 1_200] {
            let sharedX = transform.x(forFrame: frame)
            let timelineX = Double(timelineLayout.x(forFrame: frame, frameRate: 30))
            XCTAssertEqual(timelineX, sharedX, accuracy: 0.0001)
            XCTAssertEqual(transform.frame(atX: sharedX), frame)
        }

        XCTAssertEqual(
            transform.localFrameRange(relativeTo: 120),
            viewport.localFrameRange(relativeTo: 120, frameRate: 30)
        )
    }

    func testPinchZoomGestureHasExclusiveOwnershipAndCancellation() {
        var arbiter = TimelineInteractionController()
        XCTAssertTrue(arbiter.begin(.pinchZoom))
        XCTAssertFalse(arbiter.begin(.viewportPan))
        XCTAssertFalse(arbiter.begin(.clipMove))
        XCTAssertTrue(arbiter.cancel(.pinchZoom))
        XCTAssertNil(arbiter.owner)
        XCTAssertEqual(arbiter.phase, .cancelled)
    }
}
