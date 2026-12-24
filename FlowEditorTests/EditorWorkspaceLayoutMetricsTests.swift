import XCTest
@testable import FlowEditor

final class EditorWorkspaceLayoutMetricsTests: XCTestCase {
    func testCompactTimelineAllocationShrinksPreviewByAtLeastThirtyPercentAgainstNineteenPercentBaseline() {
        let baseline = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 700,
            isCompactViewport: true,
            preferredTimelineFraction: 0.19
        )
        let updated = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 700,
            isCompactViewport: true,
            preferredTimelineFraction: 0.40
        )

        XCTAssertEqual(updated.timelineHeight, 280, accuracy: 0.001)
        XCTAssertEqual(updated.previewHeight, 318, accuracy: 0.001)
        XCTAssertLessThanOrEqual(updated.previewHeight, baseline.previewHeight * 0.70)
    }

    func testDefaultAllocationTargetsThirtyPercentPreviewReductionAcrossWorkspaceHeights() {
        for workspaceHeight in [CGFloat(400), 500, 620, 700, 900, 1_100] {
            let isCompactViewport = workspaceHeight < 500
            let baseline = EditorWorkspaceLayoutMetrics(
                workspaceHeight: workspaceHeight,
                isCompactViewport: isCompactViewport,
                preferredTimelineFraction: 0.19
            )
            let updated = EditorWorkspaceLayoutMetrics(
                workspaceHeight: workspaceHeight,
                isCompactViewport: isCompactViewport,
                preferredTimelineFraction: 0.40,
                targetPreviewReduction: 0.30
            )
            let reduction = 1 - updated.previewHeight / baseline.previewHeight

            XCTAssertGreaterThanOrEqual(
                reduction,
                0.30 - 0.001,
                "A \(workspaceHeight)-point workspace must meet the preview reduction target."
            )
            XCTAssertGreaterThanOrEqual(updated.previewHeight, updated.previewMinimumHeight)
            XCTAssertLessThanOrEqual(updated.timelineHeight, updated.maximumTimelineHeight)
        }
    }

    func testCompactPhoneLandscapeKeepsPreviewMinimumAndUsesRemainingTimelineSpace() {
        let metrics = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 320,
            isCompactViewport: true
        )

        XCTAssertEqual(metrics.previewMinimumHeight, 48, accuracy: 0.001)
        XCTAssertEqual(metrics.timelineHeight, 128, accuracy: 0.001)
        XCTAssertEqual(metrics.previewHeight, 90, accuracy: 0.001)
        XCTAssertEqual(
            metrics.previewHeight + metrics.timelineHeight
                + EditorWorkspaceLayoutMetrics.transportHeight
                + EditorWorkspaceLayoutMetrics.resizeHandleHeight
                + EditorWorkspaceLayoutMetrics.timelineHeaderHeight,
            320,
            accuracy: 0.001
        )
    }

    func testVeryShortLandscapePreservesRulerAndPreviewWithoutOverflow() {
        let metrics = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 214,
            isCompactViewport: true
        )

        XCTAssertEqual(metrics.previewMinimumHeight, 48, accuracy: 0.001)
        XCTAssertEqual(metrics.timelineHeight, 64, accuracy: 0.001)
        XCTAssertEqual(metrics.previewHeight, 48, accuracy: 0.001)
        XCTAssertEqual(
            metrics.previewHeight + metrics.timelineHeight
                + EditorWorkspaceLayoutMetrics.transportHeight
                + EditorWorkspaceLayoutMetrics.resizeHandleHeight
                + EditorWorkspaceLayoutMetrics.timelineHeaderHeight,
            214,
            accuracy: 0.001
        )
    }

    func testUserResizedTimelineOverridesTheDefaultPreviewReductionTarget() {
        let metrics = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 700,
            isCompactViewport: false,
            requestedTimelineHeight: 180,
            targetPreviewReduction: 0.30
        )

        XCTAssertEqual(metrics.timelineHeight, 180, accuracy: 0.001)
        XCTAssertEqual(metrics.previewHeight, 418, accuracy: 0.001)
    }

    func testPersistedTimelineHeightIsClampedWhenViewportShrinks() {
        let metrics = EditorWorkspaceLayoutMetrics(
            workspaceHeight: 320,
            isCompactViewport: true,
            requestedTimelineHeight: 400
        )

        XCTAssertEqual(metrics.timelineHeight, metrics.maximumTimelineHeight, accuracy: 0.001)
        XCTAssertEqual(metrics.previewHeight, metrics.previewMinimumHeight, accuracy: 0.001)
    }

    func testInvalidWorkspaceHeightAndRequestedHeightCannotProduceNonFiniteLayout() {
        let metrics = EditorWorkspaceLayoutMetrics(
            workspaceHeight: .nan,
            isCompactViewport: true,
            requestedTimelineHeight: .infinity
        )

        XCTAssertTrue(metrics.timelineHeight.isFinite)
        XCTAssertTrue(metrics.previewHeight.isFinite)
        XCTAssertGreaterThanOrEqual(metrics.timelineHeight, 0)
        XCTAssertGreaterThanOrEqual(metrics.previewHeight, 0)
    }
}
