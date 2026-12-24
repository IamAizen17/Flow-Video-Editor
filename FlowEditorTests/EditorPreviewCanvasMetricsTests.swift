import XCTest
@testable import FlowEditor

final class EditorPreviewCanvasMetricsTests: XCTestCase {
    func testCanvasInsetsAreExcludedFromTheCompositionFitViewport() {
        let content = EditorPreviewCanvasMetrics.contentSize(
            for: CGSize(width: 320, height: 240)
        )

        XCTAssertEqual(content.width, 296, accuracy: 0.001)
        XCTAssertEqual(content.height, 224, accuracy: 0.001)
    }

    func testLandscapeCompositionFitsWithoutChangingAspectRatio() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1920,
            compositionHeight: 1080
        )

        XCTAssertEqual(metrics.size.width, 320, accuracy: 0.001)
        XCTAssertEqual(metrics.size.height, 180, accuracy: 0.001)
        XCTAssertEqual(metrics.size.width / metrics.size.height, 16.0 / 9.0, accuracy: 0.0001)
    }

    func testPortraitCompositionFitsWithoutChangingAspectRatio() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1080,
            compositionHeight: 1920
        )

        XCTAssertEqual(metrics.size.width, 135, accuracy: 0.001)
        XCTAssertEqual(metrics.size.height, 240, accuracy: 0.001)
        XCTAssertEqual(metrics.size.width / metrics.size.height, 9.0 / 16.0, accuracy: 0.0001)
    }

    func testZoomScalesTheAspectCorrectCanvasWithoutChangingItsRatio() {
        let fit = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1920,
            compositionHeight: 1080
        )
        let zoomed = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1920,
            compositionHeight: 1080,
            zoomScale: 2
        )

        XCTAssertEqual(zoomed.size.width, fit.size.width * 2, accuracy: 0.001)
        XCTAssertEqual(zoomed.size.height, fit.size.height * 2, accuracy: 0.001)
        XCTAssertEqual(zoomed.size.width / zoomed.size.height, 16.0 / 9.0, accuracy: 0.0001)
    }


    func testFillModeCoversContainerAndPreservesCompositionAspectRatio() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1920,
            compositionHeight: 1080,
            scaleMode: .fill
        )

        XCTAssertEqual(metrics.size.width, 426.6666667, accuracy: 0.01)
        XCTAssertEqual(metrics.size.height, 240, accuracy: 0.001)
        XCTAssertEqual(metrics.size.width / metrics.size.height, 16.0 / 9.0, accuracy: 0.0001)
    }

    func testActualModeMapsCompositionPixelsToDisplayPoints() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: 1920,
            compositionHeight: 1080,
            scaleMode: .actual,
            displayScale: 3
        )

        XCTAssertEqual(metrics.size.width, 640, accuracy: 0.001)
        XCTAssertEqual(metrics.size.height, 360, accuracy: 0.001)
    }


    func testCanvasNavigationRequiresExplicitNavigationMode() {
        XCTAssertFalse(EditorPreviewGesturePolicy.allowsCanvasNavigation(
            isNavigationEnabled: false,
            isScaleLocked: false,
            hasEditingOverlay: false
        ))
        XCTAssertTrue(EditorPreviewGesturePolicy.allowsCanvasNavigation(
            isNavigationEnabled: true,
            isScaleLocked: false,
            hasEditingOverlay: false
        ))
    }

    func testCanvasNavigationYieldsWhenScaleIsLockedOrEditingOverlayIsActive() {
        XCTAssertFalse(EditorPreviewGesturePolicy.allowsCanvasNavigation(
            isNavigationEnabled: true,
            isScaleLocked: true,
            hasEditingOverlay: false
        ))
        XCTAssertFalse(EditorPreviewGesturePolicy.allowsCanvasNavigation(
            isNavigationEnabled: true,
            isScaleLocked: false,
            hasEditingOverlay: true
        ))
    }

    func testPreviewPanIsClampedToCanvasOverflow() {
        let offset = EditorPreviewPanMetrics.clampedOffset(
            CGSize(width: 500, height: -500),
            containerSize: CGSize(width: 320, height: 240),
            canvasSize: CGSize(width: 640, height: 360)
        )

        XCTAssertEqual(offset.width, 160, accuracy: 0.001)
        XCTAssertEqual(offset.height, -60, accuracy: 0.001)
    }

    func testPreviewPanIsDisabledWhenCanvasFitsInsideContainer() {
        let offset = EditorPreviewPanMetrics.clampedOffset(
            CGSize(width: 80, height: -80),
            containerSize: CGSize(width: 320, height: 240),
            canvasSize: CGSize(width: 200, height: 100)
        )

        XCTAssertEqual(offset, CGSize.zero)
    }

    func testNonFinitePreviewPanCannotProduceNonFiniteOffset() {
        let offset = EditorPreviewPanMetrics.clampedOffset(
            CGSize(width: CGFloat.nan, height: CGFloat.infinity),
            containerSize: CGSize(width: 320, height: 240),
            canvasSize: CGSize(width: 640, height: 360)
        )

        XCTAssertEqual(offset, .zero)
    }

    func testExtremeScaleInputsCannotProduceInfinitePreviewGeometry() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: 320, height: 240),
            compositionWidth: Int.max,
            compositionHeight: Int.max,
            scaleMode: .actual,
            displayScale: CGFloat.leastNonzeroMagnitude,
            fitScale: CGFloat.greatestFiniteMagnitude,
            zoomScale: Double.infinity
        )

        XCTAssertTrue(metrics.size.width.isFinite)
        XCTAssertTrue(metrics.size.height.isFinite)
    }

    func testInvalidCompositionAndContainerDimensionsRemainFiniteAndNonnegative() {
        let metrics = EditorPreviewCanvasMetrics(
            containerSize: CGSize(width: CGFloat.infinity, height: CGFloat.nan),
            compositionWidth: -1920,
            compositionHeight: 0,
            fitScale: CGFloat.nan,
            zoomScale: Double.infinity
        )

        XCTAssertTrue(metrics.size.width.isFinite)
        XCTAssertTrue(metrics.size.height.isFinite)
        XCTAssertGreaterThanOrEqual(metrics.size.width, 0)
        XCTAssertGreaterThanOrEqual(metrics.size.height, 0)
    }
}
