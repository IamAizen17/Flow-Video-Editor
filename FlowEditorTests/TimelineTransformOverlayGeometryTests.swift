import XCTest
@testable import FlowEditor

final class TimelineTransformOverlayGeometryTests: XCTestCase {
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
}
