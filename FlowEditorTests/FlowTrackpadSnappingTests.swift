import XCTest
@testable import FlowEditor

final class FlowTrackpadSnappingTests: XCTestCase {
    func testSnappingRoundsToNearestStep() {
        XCTAssertEqual(FlowTrackpadSnapping.value(12.4, step: 5, enabled: true), 10)
        XCTAssertEqual(FlowTrackpadSnapping.value(12.6, step: 5, enabled: true), 15)
        XCTAssertEqual(FlowTrackpadSnapping.value(-12.6, step: 5, enabled: true), -15)
    }

    func testDisabledSnappingPreservesContinuousValue() {
        XCTAssertEqual(FlowTrackpadSnapping.value(12.6, step: 5, enabled: false), 12.6)
    }

    func testInvalidStepAndNonFiniteValuesAreNotSnapped() {
        XCTAssertEqual(FlowTrackpadSnapping.value(12.6, step: 0, enabled: true), 12.6)
        XCTAssertEqual(FlowTrackpadSnapping.value(12.6, step: .nan, enabled: true), 12.6)
        XCTAssertTrue(FlowTrackpadSnapping.value(.infinity, step: 5, enabled: true).isInfinite)
    }
}
