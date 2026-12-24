import UIKit
import XCTest
@testable import FlowEditor

final class FlowVisionEngineTests: XCTestCase {
    func testImageAnalysisRejectsImageWithoutBackingCGImage() async {
        do {
            _ = try await FlowVisionEngine().analyzeImage(UIImage())
            XCTFail("An image without a CGImage should be rejected.")
        } catch let error as FlowVisionEngineError {
            XCTAssertEqual(error, .unsupportedImage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPersonCutoutRejectsImageWithoutBackingCGImage() async {
        do {
            _ = try await FlowVisionEngine().createPersonCutout(from: UIImage())
            XCTFail("An image without a CGImage should be rejected.")
        } catch let error as FlowVisionEngineError {
            XCTAssertEqual(error, .unsupportedImage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

final class FlowVisionVideoTrackerTests: XCTestCase {
    func testTrackerRejectsInvalidNormalizedSeedBeforeOpeningVideo() async {
        do {
            _ = try await FlowVisionVideoTracker().trackObject(
                in: URL(fileURLWithPath: "/missing/video.mov"),
                normalizedSeed: CGRect(x: 0.8, y: 0.8, width: 0.5, height: 0.5)
            )
            XCTFail("An out-of-bounds tracking region should be rejected.")
        } catch is FlowVisionTrackingError {
            // Expected validation failure.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

@MainActor
final class FlowAIProjectMediaTests: XCTestCase {
    func testGeneratedOutputIsAddedToMediaBinWithoutCreatingTimelineClip() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowAIProjectMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let store = ProjectStore(repository: repository)
        guard let project = store.createProject(name: "AI Output Test") else {
            XCTFail("The test project should be created.")
            return
        }

        let output = root.appendingPathComponent("analysis.json")
        try Data("{\"result\":true}".utf8).write(to: output)
        let updated = try await store.addGeneratedMedia(from: output, to: project)

        XCTAssertEqual(updated.media.count, 1)
        XCTAssertEqual(updated.media.first?.kind, .unknown)
        XCTAssertEqual(updated.clips, project.clips)
        XCTAssertEqual(updated.compositions, project.compositions)
        let storedURL = try repository.mediaURL(for: updated.media[0], projectID: updated.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storedURL.path))
    }
}
