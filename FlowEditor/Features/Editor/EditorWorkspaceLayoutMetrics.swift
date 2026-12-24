import Foundation

/// Computes the compact editor's vertical budget without relying on device-specific constants.
struct EditorWorkspaceLayoutMetrics: Equatable {
    static let transportHeight: CGFloat = 44
    static let resizeHandleHeight: CGFloat = 16
    static let timelineHeaderHeight: CGFloat = 42
    static let timelineRulerHeight: CGFloat = 25
    static let timelineLayerRowHeight: CGFloat = 40
    static let timelineLabelWidth: CGFloat = 126
    static let timelineReorderControlWidth: CGFloat = 40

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
        preferredTimelineFraction: CGFloat = 0.40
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
        let preferred = safeWorkspaceHeight * fraction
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
