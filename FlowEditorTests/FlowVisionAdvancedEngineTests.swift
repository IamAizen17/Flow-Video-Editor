import CoreGraphics
import XCTest
@testable import FlowEditor

final class FlowVisionAdvancedEngineTests: XCTestCase {
    func testRectangleTrackerRejectsOutOfBoundsSeedBeforeOpeningVideo() async {
        do {
            _ = try await FlowVisionAdvancedEngine().trackRectangle(
                in: URL(fileURLWithPath: "/missing/video.mov"),
                seed: CGRect(x: 0.8, y: 0.8, width: 0.4, height: 0.4)
            )
            XCTFail("An out-of-bounds rectangle must be rejected.")
        } catch let error as FlowVisionAdvancedError {
            guard case .invalidTrackingSeed = error else {
                XCTFail("Expected invalidTrackingSeed, received \(error).")
                return
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testOpticalFlowVectorMagnitudeIsEuclideanLength() {
        let vector = FlowVisionMotionVector(x: 10, y: 20, dx: 3, dy: 4)
        XCTAssertEqual(vector.magnitude, 5, accuracy: 0.0001)
    }

    func testRegistrationResultRoundTripsThroughJSON() throws {
        let original = FlowVisionRegistrationResult(
            kind: .homography,
            transform: [1, 0, 0, 0, 1, 0, 0, 0, 1]
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(FlowVisionRegistrationResult.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testCoreMLPredictionsAreCodable() throws {
        let original = FlowVisionCoreMLPrediction(index: 0, label: "sample-class", confidence: 0.75)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(FlowVisionCoreMLPrediction.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
