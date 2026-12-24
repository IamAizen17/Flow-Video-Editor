import XCTest
@testable import FlowEditor

final class EditorTransformOverlayGeometryTests: XCTestCase {
    func testIdentityTransformBoundsMatchCenteredSourceRect() {
        let state = EditorTransformOverlayState(
            transform: .identity,
            sourceSize: CGSize(width: 400, height: 200),
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        let corners = EditorTransformOverlayGeometry.corners(for: state)

        XCTAssertEqual(corners.count, 4)
        XCTAssertEqual(corners[0].x, 340.0 / 1080.0, accuracy: 0.0001)
        XCTAssertEqual(corners[1].x, 740.0 / 1080.0, accuracy: 0.0001)
        XCTAssertEqual(corners[2].y, 860.0 / 1920.0, accuracy: 0.0001)
        XCTAssertEqual(corners[0].y, 1060.0 / 1920.0, accuracy: 0.0001)
    }

    func testPositionOffsetsMoveOverlayInCompositorCoordinateDirection() {
        var transform = TimelineTransform.identity
        transform.positionX = 108
        transform.positionY = 192
        let state = EditorTransformOverlayState(
            transform: transform,
            sourceSize: CGSize(width: 400, height: 200),
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        let center = EditorTransformOverlayGeometry.center(for: state)

        XCTAssertEqual(center.x, 0.6, accuracy: 0.0001)
        XCTAssertEqual(center.y, 0.4, accuracy: 0.0001)
    }

    func testPreviewTranslationConvertsPointsToCompositionUnitsAndInvertsYAxis() {
        let delta = EditorTransformOverlayGeometry.compositionDelta(
            from: CGSize(width: 20, height: 10),
            previewSize: CGSize(width: 360, height: 640),
            compositionSize: CGSize(width: 1080, height: 1920)
        )

        XCTAssertEqual(delta.x, 60, accuracy: 0.0001)
        XCTAssertEqual(delta.y, -30, accuracy: 0.0001)
    }

    func testInvalidSourceAndCompositionDimensionsRemainFinite() {
        let state = EditorTransformOverlayState(
            transform: .identity,
            sourceSize: CGSize(width: .nan, height: 0),
            compositionSize: .zero
        )

        let corners = EditorTransformOverlayGeometry.corners(for: state)
        XCTAssertEqual(corners.count, 4)
        XCTAssertTrue(corners.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }
}
