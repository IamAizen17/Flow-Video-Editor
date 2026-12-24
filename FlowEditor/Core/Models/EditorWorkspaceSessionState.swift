import CoreGraphics
import Foundation

/// UI-only editor context stored separately from the serialized project document.
struct EditorWorkspaceSessionState: Codable, Equatable {
    let projectID: UUID
    var activeCompositionID: UUID?
    var selectedAssetID: UUID?
    var selectedAssetIDs: [UUID]
    var selectedClipID: UUID?
    var currentTime: Double
    var timelineCenterTime: Double
    var timelineZoomScale: Double
    var timelineFollowMode: TimelineViewportFollowMode
    var previewScale: Double
    var previewScaleMode: String
    var previewPanX: Double
    var previewPanY: Double
    var selectedTool: String
    var workspaceMode: String
    var activePanel: String

    init(
        projectID: UUID,
        activeCompositionID: UUID?,
        selectedAssetID: UUID?,
        selectedAssetIDs: Set<UUID>,
        selectedClipID: UUID?,
        currentTime: Double,
        timelineViewport: TimelineViewportModel,
        previewScale: Double,
        previewScaleMode: String,
        previewPanOffset: CGSize,
        selectedTool: String,
        workspaceMode: String,
        activePanel: String
    ) {
        self.projectID = projectID
        self.activeCompositionID = activeCompositionID
        self.selectedAssetID = selectedAssetID
        self.selectedAssetIDs = selectedAssetIDs.sorted { $0.uuidString < $1.uuidString }
        self.selectedClipID = selectedClipID
        self.currentTime = currentTime.isFinite ? max(currentTime, 0) : 0
        self.timelineCenterTime = timelineViewport.centerTime.isFinite ? max(timelineViewport.centerTime, 0) : 0
        self.timelineZoomScale = timelineViewport.zoomScale.isFinite
            ? min(max(timelineViewport.zoomScale, TimelineViewportModel.minimumZoomScale), TimelineViewportModel.maximumZoomScale)
            : 1
        self.timelineFollowMode = timelineViewport.followMode
        self.previewScale = previewScale.isFinite ? min(max(previewScale, 0.1), 8) : 1
        self.previewScaleMode = previewScaleMode
        self.previewPanX = previewPanOffset.width.isFinite ? Double(previewPanOffset.width) : 0
        self.previewPanY = previewPanOffset.height.isFinite ? Double(previewPanOffset.height) : 0
        self.selectedTool = selectedTool
        self.workspaceMode = workspaceMode
        self.activePanel = activePanel
    }
}
