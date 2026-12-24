import XCTest
@testable import FlowEditor

final class TimelineTransformMutationTests: XCTestCase {
    func testStaticTransformChangesUpdateBaseValuesWithoutCreatingTracks() {
        let baseline = TimelineTransform.identity
        var updated = baseline
        updated.positionX = 120
        updated.rotation = 45

        let result = TimelineTransformMutation.applying(
            updated: updated,
            baseline: baseline,
            baseTransform: baseline,
            keyframes: [],
            frame: 18,
            autoKeyframeEnabled: false
        )

        XCTAssertEqual(result.baseTransform.positionX, 120)
        XCTAssertEqual(result.baseTransform.rotation, 45)
        XCTAssertTrue(result.keyframes.isEmpty)
    }

    func testExistingAnimatedPropertyCreatesKeyframeWhileStaticPropertiesUpdateBase() {
        let baseline = TimelineTransform.identity
        var updated = baseline
        updated.positionX = 240
        updated.positionY = -90
        updated.rotation = 30
        let existing = TimelineKeyframe(frame: 0, property: "position", values: [0, 0])

        let result = TimelineTransformMutation.applying(
            updated: updated,
            baseline: baseline,
            baseTransform: baseline,
            keyframes: [existing],
            frame: 24,
            autoKeyframeEnabled: false
        )

        XCTAssertEqual(result.baseTransform.rotation, 30)
        XCTAssertEqual(result.baseTransform.positionX, 0)
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "position" && $0.frame == 24 })?.typedValue, .vector2(240, -90))
    }

    func testAutoKeyframeCreatesTypedTracksAndLeavesBaseTransformUntouched() {
        let baseline = TimelineTransform.identity
        var updated = baseline
        updated.positionX = 100
        updated.scaleX = 150
        updated.scaleY = 125
        updated.rotation = -20

        let result = TimelineTransformMutation.applying(
            updated: updated,
            baseline: baseline,
            baseTransform: baseline,
            keyframes: [],
            frame: 9,
            autoKeyframeEnabled: true
        )

        XCTAssertEqual(result.baseTransform, baseline)
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "position" && $0.frame == 0 })?.typedValue, .vector2(0, 0))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "position" && $0.frame == 9 })?.typedValue, .vector2(100, 0))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "scale" && $0.frame == 0 })?.typedValue, .vector2(100, 100))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "scale" && $0.frame == 9 })?.typedValue, .vector2(150, 125))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "rotation" && $0.frame == 0 })?.typedValue, .scalar(0))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "rotation" && $0.frame == 9 })?.typedValue, .scalar(-20))
    }

    func testNegativeFrameIsClampedToZero() {
        let baseline = TimelineTransform.identity
        var updated = baseline
        updated.positionY = 12

        let result = TimelineTransformMutation.applying(
            updated: updated,
            baseline: baseline,
            baseTransform: baseline,
            keyframes: [],
            frame: -5,
            autoKeyframeEnabled: true
        )

        XCTAssertEqual(result.keyframes.first?.frame, 0)
    }
}
