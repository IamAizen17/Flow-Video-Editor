import Foundation

/// Computes the compact editor's vertical budget without relying on device-specific constants.
struct EditorWorkspaceLayoutMetrics: Equatable {
    static let editorHeaderHeight: CGFloat = 48
    static let editorHeaderHorizontalPadding: CGFloat = 10
    static let editorHeaderVerticalPadding: CGFloat = 5
    static let previewHorizontalInset: CGFloat = 8
    static let panelHeaderHeight: CGFloat = 40
    static let minimumHitTarget: CGFloat = 44
    static let rulerMinimumLabelSpacing: CGFloat = 64
    static let transportHeight: CGFloat = 44
    static let resizeHandleHeight: CGFloat = 16
    static let timelineHeaderHeight: CGFloat = 42
    static let timelineRulerHeight: CGFloat = 25
    static let timelineLayerRowHeight: CGFloat = 40
    static let timelineLabelWidth: CGFloat = 126
    static let timelineReorderControlWidth: CGFloat = 40
    static let timelineTrackControlWidth: CGFloat = 64
    static let timelineMarkerWidth: CGFloat = 18
    static let timelineMarkerHeight: CGFloat = 22
    static let transportUndoRedoSpacing: CGFloat = 11
    static let transportStepSpacing: CGFloat = 8
    static let transportUtilitySpacing: CGFloat = 5
    static let transportUndoRedoWidth: CGFloat = 80
    static let transportPlaybackWidth: CGFloat = 126
    static let transportUtilityWidth: CGFloat = 100
    static let transportButtonSize: CGFloat = 34
    static let transportPlayButtonSize: CGFloat = 40
    static let transportUtilityButtonWidth: CGFloat = 30
    static let transportUtilityButtonHeight: CGFloat = 36
    static let toolDockButtonWidth: CGFloat = 58
    static let toolDockButtonHeight: CGFloat = 54
    static let toolDockIconSize: CGFloat = 20

    let workspaceHeight: CGFloat
    let previewMinimumHeight: CGFloat
    let minimumTimelineHeight: CGFloat
    let maximumTimelineHeight: CGFloat
    let timelineHeight: CGFloat
    let previewHeight: CGFloat

    init(
        workspaceHeight: CGFloat,
        isCompactViewport: Bool,
        requestedTimelineHeight: CGFloat? = nil,
        preferredTimelineFraction: CGFloat = 0.40,
        targetPreviewReduction: CGFloat = 0
    ) {
        let safeWorkspaceHeight = workspaceHeight.isFinite ? max(workspaceHeight, 0) : 0
        let isShortWorkspace = safeWorkspaceHeight < 360
        let previewMinimum = isShortWorkspace ? CGFloat(48) : (isCompactViewport ? CGFloat(92) : CGFloat(112))
        let timelineMinimum = isShortWorkspace ? CGFloat(64) : (isCompactViewport ? CGFloat(124) : CGFloat(144))
        let fixedNonPreviewChrome = Self.transportHeight + Self.resizeHandleHeight + Self.timelineHeaderHeight
        let maximumTimeline = max(safeWorkspaceHeight - previewMinimum - fixedNonPreviewChrome, 0)
        let minimumTimeline = min(timelineMinimum, maximumTimeline)
        let fraction = preferredTimelineFraction.isFinite
            ? min(max(preferredTimelineFraction, 0), 1)
            : 0.40
        let reduction = targetPreviewReduction.isFinite
            ? min(max(targetPreviewReduction, 0), 1)
            : 0
        let baselineTimeline = min(max(safeWorkspaceHeight * 0.19, minimumTimeline), maximumTimeline)
        let baselinePreview = max(safeWorkspaceHeight - baselineTimeline - fixedNonPreviewChrome, 0)
        let targetPreview = max(previewMinimum, baselinePreview * (1 - reduction))
        let timelineForPreviewTarget = min(
            max(safeWorkspaceHeight - fixedNonPreviewChrome - targetPreview, minimumTimeline),
            maximumTimeline
        )
        let preferred = max(safeWorkspaceHeight * fraction, timelineForPreviewTarget)
        let requested = requestedTimelineHeight.flatMap { $0.isFinite ? max($0, 0) : nil } ?? preferred
        let resolvedTimeline = min(max(requested, minimumTimeline), maximumTimeline)

        self.workspaceHeight = safeWorkspaceHeight
        self.previewMinimumHeight = previewMinimum
        self.minimumTimelineHeight = minimumTimeline
        self.maximumTimelineHeight = maximumTimeline
        self.timelineHeight = resolvedTimeline
        self.previewHeight = max(safeWorkspaceHeight - resolvedTimeline - fixedNonPreviewChrome, 0)
    }
}
