import UIKit
import XCTest
@testable import FlowEditor

final class FlowVisionServiceTests: XCTestCase {
    func testPersonCutoutRejectsImageWithoutBackingCGImage() async {
        do {
            _ = try await FlowVisionService().createPersonCutout(from: UIImage())
            XCTFail("An image without a CGImage should be rejected.")
        } catch let error as FlowVisionError {
            XCTAssertEqual(error, .unsupportedImage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
