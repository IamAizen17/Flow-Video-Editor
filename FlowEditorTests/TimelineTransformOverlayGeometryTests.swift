import XCTest
@testable import FlowEditor

final class TimelineTransformOverlayGeometryTests: XCTestCase {
    func testIdentityTransformProducesCenteredAspectCorrectBounds() {
        let corners = TimelineTransformOverlayGeometry.transformedCorners(
            for: .identity,
            sourceSize: CGSize(width: 200, height: 100),
            compositionSize: CGSize(width: 1000, height: 1000)
        )

        XCTAssertEqual(corners.count, 4)
        XCTAssertEqual(corners[0].x, 0.4, accuracy: 0.0001)
        XCTAssertEqual(corners[0].y, 0.45, accuracy: 0.0001)
        XCTAssertEqual(corners[2].x, 0.6, accuracy: 0.0001)
        XCTAssertEqual(corners[2].y, 0.55, accuracy: 0.0001)
    }

    func testPreviewMoveUsesCompositionAxesAndSnapsToCenterGuides() {
        let moved = TimelineTransformOverlayGeometry.moved(
            .identity,
            by: CGSize(width: 18, height: -12),
            compositionSize: CGSize(width: 1080, height: 1920),
            snapThreshold: 2
        )
        XCTAssertEqual(moved.transform.positionX, 18, accuracy: 0.0001)
        XCTAssertEqual(moved.transform.positionY, 12, accuracy: 0.0001)
        XCTAssertFalse(moved.snappedX)
        XCTAssertFalse(moved.snappedY)

        let snapped = TimelineTransformOverlayGeometry.moved(
            moved.transform,
            by: CGSize(width: -17, height: 12),
            compositionSize: CGSize(width: 1080, height: 1920),
            snapThreshold: 3
        )
        XCTAssertEqual(snapped.transform.positionX, 0, accuracy: 0.0001)
        XCTAssertEqual(snapped.transform.positionY, 0, accuracy: 0.0001)
        XCTAssertTrue(snapped.snappedX)
        XCTAssertTrue(snapped.snappedY)
    }

    func testScaleAndRotationHandlesClampAndUseDeterministicDeltas() {
        let scaled = TimelineTransformOverlayGeometry.scaled(.identity, by: 1.5)
        XCTAssertEqual(scaled.scaleX, 150, accuracy: 0.0001)
        XCTAssertEqual(scaled.scaleY, 150, accuracy: 0.0001)

        let rotated = TimelineTransformOverlayGeometry.rotated(
            .identity,
            from: CGPoint(x: 0, y: -1),
            to: CGPoint(x: 1, y: 0)
        )
        XCTAssertEqual(rotated.rotation, -90, accuracy: 0.0001)

        let clamped = TimelineTransformOverlayGeometry.scaled(.identity, by: 100)
        XCTAssertEqual(clamped.scaleX, 800, accuracy: 0.0001)
        XCTAssertEqual(clamped.scaleY, 800, accuracy: 0.0001)
    }

    func testAnchorOverlayUsesCompositionCenterAndInvertsPreviewYAxis() {
        var transform = TimelineTransform.identity
        transform.positionX = 270
        transform.positionY = -480

        let point = TimelineTransformOverlayGeometry.normalizedAnchorPoint(
            for: transform,
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        XCTAssertEqual(point.x, 0.75, accuracy: 0.0001)
        XCTAssertEqual(point.y, 0.75, accuracy: 0.0001)
    }

    func testAnchorOverlayUsesConfiguredCompositionAnchor() {
        var transform = TimelineTransform.identity
        transform.anchorX = 0.25
        transform.anchorY = 0.75

        let point = TimelineTransformOverlayGeometry.normalizedAnchorPoint(
            for: transform,
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        XCTAssertEqual(point.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(point.y, 0.25, accuracy: 0.0001)
    }

    func testMoveSnappingTargetsCompositionCenterWithNonDefaultAnchor() {
        var transform = TimelineTransform.identity
        transform.anchorX = 0.25
        transform.anchorY = 0.75
        transform.positionX = 240
        transform.positionY = -190

        let result = TimelineTransformOverlayGeometry.moved(
            transform,
            by: CGSize(width: 10, height: 10),
            compositionSize: CGSize(width: 1000, height: 800),
            snapThreshold: 2
        )

        XCTAssertTrue(result.snappedX)
        XCTAssertTrue(result.snappedY)
        XCTAssertEqual(result.transform.positionX, 250, accuracy: 0.0001)
        XCTAssertEqual(result.transform.positionY, -200, accuracy: 0.0001)
    }

    func testAnchorOverlayIsCenteredWhenPositionIsZero() {
        let point = TimelineTransformOverlayGeometry.normalizedAnchorPoint(
            for: .identity,
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        XCTAssertEqual(point.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(point.y, 0.5, accuracy: 0.0001)
    }

    func testAnchorOverlayRemainsCenteredForInvalidCompositionDimensions() {
        let point = TimelineTransformOverlayGeometry.normalizedAnchorPoint(
            for: .identity,
            compositionSize: .zero
        )

        XCTAssertEqual(point.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(point.y, 0.5, accuracy: 0.0001)
    }

    func testTransformedCornersRemainFiniteForInvalidSourceAndCompositionDimensions() {
        let corners = TimelineTransformOverlayGeometry.transformedCorners(
            for: .identity,
            sourceSize: CGSize(width: CGFloat.nan, height: 0),
            compositionSize: .zero
        )

        XCTAssertEqual(corners.count, 4)
        XCTAssertTrue(corners.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

}
