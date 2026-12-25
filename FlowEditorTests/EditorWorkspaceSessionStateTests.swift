import XCTest
@testable import FlowEditor

final class EditorWorkspaceSessionStateTests: XCTestCase {
    func testWorkspaceSessionRoundTripsWithoutSerializingProjectContent() throws {
        let projectID = UUID()
        let firstLayerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let secondLayerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        var viewport = TimelineViewportModel(
            centerTime: 12,
            zoomScale: 2.5,
            playheadFrame: 360,
            followMode: .centered
        )
        viewport.updateGeometry(laneWidth: 420, frameRate: 30, duration: 60)

        let state = EditorWorkspaceSessionState(
            projectID: projectID,
            activeCompositionID: UUID(),
            selectedAssetID: firstLayerID,
            selectedAssetIDs: [secondLayerID, firstLayerID],
            selectedClipID: UUID(),
            currentTime: 12,
            timelineViewport: viewport,
            previewScale: 1.5,
            previewScaleMode: "fill",
            previewPanOffset: CGSize(width: 18, height: -12),
            selectedTool: "shape",
            workspaceMode: "Expanded",
            activePanel: "transform"
        )

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(EditorWorkspaceSessionState.self, from: data)

        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.projectID, projectID)
        XCTAssertEqual(decoded.selectedAssetIDs, [firstLayerID, secondLayerID])
        XCTAssertEqual(decoded.activePanel, "transform")
    }

    func testWorkspaceSessionClampsInvalidPresentationValues() {
        let state = EditorWorkspaceSessionState(
            projectID: UUID(),
            activeCompositionID: nil,
            selectedAssetID: nil,
            selectedAssetIDs: [],
            selectedClipID: nil,
            currentTime: .nan,
            timelineViewport: TimelineViewportModel(),
            previewScale: .infinity,
            previewScaleMode: "fit",
            previewPanOffset: CGSize(width: CGFloat.nan, height: CGFloat.infinity),
            selectedTool: "select",
            workspaceMode: "Compact",
            activePanel: "none"
        )

        XCTAssertEqual(state.currentTime, 0)
        XCTAssertEqual(state.previewScale, 1)
        XCTAssertEqual(state.previewPanX, 0)
        XCTAssertEqual(state.previewPanY, 0)
    }
}
