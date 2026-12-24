import SwiftUI
import UIKit

struct TimelinePanel: View {
    let media: [MediaAsset]
    let clips: [TimelineClip]
    @Binding var selectedAssetID: UUID?
    @Binding var selectedClipID: UUID?
    @Binding var selectedKeyframeIDs: Set<UUID>
    @Binding var selectedKeyframeProperty: String
    @Binding var copiedTimelineKeyframes: [TimelineKeyframe]
    @Binding var selectedAssetIDs: Set<UUID>
    @Binding var isSelectionMode: Bool
    var isSelectedLayerLocked: Bool = false
    var lockedAssetIDs: Set<UUID> = []
    var visibleAssetIDs: Set<UUID> = []
    var soloAssetIDs: Set<UUID> = []
    var mutedAudioAssetIDs: Set<UUID> = []
    var onSetLayerVisible: (UUID, Bool) -> Void = { _, _ in }
    var onSetLayerSolo: (UUID, Bool) -> Void = { _, _ in }
    var onSetLayerLocked: (UUID, Bool) -> Void = { _, _ in }
    var onSetAudioMuted: (UUID, Bool) -> Void = { _, _ in }
    var layerStartFrames: [UUID: Int] = [:]
    var layerParentIDs: [UUID: UUID] = [:]
    var onSelectMarker: (TimelineMarker) -> Void = { _ in }
    var onMoveMarker: (UUID, Int) -> Void = { _, _ in }
    var onCommitMarkerMove: () -> Void = {}
    var clipSnappingEnabled: Bool = true
    var magneticTimelineEnabled: Bool = true
    var showKeyframeTracks: Bool = false
    var markers: [TimelineMarker] = []
    var selectedMarkerID: UUID?
    var keyframes: [TimelineKeyframe] = []
    var layerKeyframes: [UUID: [TimelineKeyframe]] = [:]
    var waveforms: [UUID: AudioWaveformData] = [:]
    @ObservedObject var cacheCoverageStore: TimelineCacheCoverageStore
    @Binding var currentTime: Double
    @ObservedObject var playbackState: CompositionPlaybackState
    @Binding var viewport: TimelineViewportModel
    var duration: Double
    var compositionName: String = "Composition"
    var frameRate: Int
    var onSeek: (Double) -> Void
    var onScrub: (Double) -> Void
    var onMoveClip: (UUID, Int, Bool) -> Void
    var onTrimClip: (UUID, TimelineTrimEdge, Int, Bool) -> Void
    var onReorderLayer: (UUID, UUID) -> Void
    var onEditLayerKeyframes: (UUID, [TimelineKeyframe]) -> Void = { _, _ in }
    var onBeginEditTransaction: () -> Void = {}
    var onCommitEditTransaction: () -> Void = {}
    var onCancelEditTransaction: () -> Void = {}

    @State private var panLastTranslation: CGFloat = 0
    @State private var draggingClipID: UUID?
    @State private var clipDragStartFrame: Int?
    @State private var clipDragStartX: CGFloat?
    @State private var clipDragGrabOffsetFrames: Int?
    @State private var clipDragTranslation: CGFloat = 0
    @State private var draggingLayerID: UUID?
    @State private var reorderTargetLayerID: UUID?
    @State private var layerDragTranslation: CGFloat = 0
    @State private var layerDragHorizontalTranslation: CGFloat = 0
    @State private var draggingTrimClipID: UUID?
    @State private var draggingTrimEdge: TimelineTrimEdge?
    @State private var trimDragStartFrame: Int?
    @State private var trimDragStartX: CGFloat?
    @State private var trimDragGrabOffsetFrames: Int?
    @State private var trimTranslation: CGFloat = 0
    @State private var activeSnapFrame: Int?
    @State private var draggingMarkerID: UUID?
    @State private var markerDragStartFrame: Int?
    @State private var markerDragStartX: CGFloat?
    @State private var lastFrameBoundaryHaptic: Int?
    @State private var rangeSelectionAnchorIndex: Int?
    @State private var rangeSelectionBaseIDs: Set<UUID> = []
    @State private var collapsedLayerIDs: Set<UUID> = []
    @State private var isKeyframeMultiSelectEnabled = false
    @State private var selectedKeyframeLayerID: UUID?
    @State private var draggingKeyframeID: UUID?
    @State private var keyframeDragLayerID: UUID?
    @State private var keyframeDragBaseline: [TimelineKeyframe] = []
    @State private var keyframeDragIDs: Set<UUID> = []
    @State private var keyframeDragDelta = 0
    @State private var showingTimecodePrompt = false
    @State private var timecodeInput = "00:00:00:00"
    @State private var interactionController = TimelineInteractionController()
    @State private var viewportPanTransaction = TimelineGestureTransaction<TimelineViewportModel>()
    @State private var rulerViewportTransaction = TimelineGestureTransaction<TimelineViewportModel>()
    @State private var editViewportTransaction = TimelineGestureTransaction<TimelineViewportModel>()
    @State private var rulerStartPlayheadTime: Double?
    @State private var rulerLastTranslation: CGFloat = 0
    @State private var rangeSelectionBasePrimaryID: UUID?
    @State private var rangeSelectionBaseMode = false
    @GestureState private var isViewportPanActive = false
    @GestureState private var isRulerScrubActive = false
    @GestureState private var isClipMoveGestureActive = false
    @GestureState private var isTrimGestureActive = false
    @GestureState private var isMarkerMoveGestureActive = false
    @GestureState private var isTrackReorderGestureActive = false
    @GestureState private var isRangeSelectionGestureActive = false
    @GestureState private var isKeyframeMoveGestureActive = false

    private let labelWidth: CGFloat = EditorWorkspaceLayoutMetrics.timelineLabelWidth
    private let trackNameWidth: CGFloat = 50
    private let hierarchyControlWidth: CGFloat = 12
    private let trackControlWidth = EditorWorkspaceLayoutMetrics.timelineTrackControlWidth
    private let reorderControlWidth: CGFloat = EditorWorkspaceLayoutMetrics.timelineReorderControlWidth
    private let rowHeight: CGFloat = EditorWorkspaceLayoutMetrics.timelineLayerRowHeight
    private let basePointsPerSecond: CGFloat = 34.0
    private var pointsPerSecond: CGFloat { basePointsPerSecond * CGFloat(viewport.zoomScale) }
    private var playheadTime: Double {
        playbackState.isPlaying
            ? TimelineTimebase.seconds(for: playbackState.frame, frameRate: frameRate)
            : currentTime
    }

    private func playheadPositionX(in layout: TimelineCoordinateSpace) -> CGFloat {
        let frameTolerance = 0.5 / Double(max(frameRate, 1))
        let isCentered = viewport.followMode == .centered
            || (viewport.followMode == .off && abs(playheadTime - layout.viewportCenterTime) <= frameTolerance)
        return isCentered ? layout.laneWidth / 2 : layout.x(forSeconds: playheadTime)
    }

    private var orderedMedia: [MediaAsset] {
        TimelineLayerHierarchy.orderedMedia(
            media: media,
            clips: clips,
            parentIDs: layerParentIDs,
            collapsedLayerIDs: collapsedLayerIDs
        )
    }

    private func hierarchyDepth(for layerID: UUID) -> Int {
        TimelineLayerHierarchy.depth(of: layerID, parentIDs: layerParentIDs)
    }

    private func hasChildren(_ layerID: UUID) -> Bool {
        TimelineLayerHierarchy.hasChildren(layerID, parentIDs: layerParentIDs)
    }

    private func toggleCollapsedLayer(_ layerID: UUID) {
        if collapsedLayerIDs.contains(layerID) {
            collapsedLayerIDs.remove(layerID)
        } else {
            collapsedLayerIDs.insert(layerID)
        }
    }

    var body: some View {
        let safeDuration = max(duration.isFinite ? duration : 60, 1)
        let clipsByMediaID = Dictionary(grouping: clips, by: \.mediaID)
        let rows = orderedMedia
        let rowIndices = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element.id, $0.offset) })
        let primaryID = rows.first(where: { $0.kind != .audio && $0.kind != .group })?.id
        let firstAudioID = rows.first(where: { $0.kind == .audio })?.id

        return AnyView(
        GeometryReader { geometry in
            let laneWidth = max(geometry.size.width - labelWidth - reorderControlWidth, 1)
            let layout = TimelineCoordinateSpace(
                viewport: viewport,
                laneWidth: laneWidth,
                frameRate: frameRate
            )

            AnyView(VStack(spacing: 0) {
                ruler(layout: layout, duration: safeDuration)
                cacheStatusStrip(layout: layout)
                if rows.isEmpty {
                    emptyState
                } else {
                    TimelineTrackListView {
                        rootCompositionRow(layout: layout, duration: safeDuration)
                        ForEach(rows) { asset in
                            if asset.id == firstAudioID {
                                audioSectionHeader
                            }
                            let assetClips = (clipsByMediaID[asset.id] ?? []).sorted { $0.startFrame < $1.startFrame }
                            if !assetClips.isEmpty || asset.kind == .group {
                                trackRow(
                                    asset,
                                    clips: asset.kind == .group ? [] : assetClips,
                                    index: rowIndices[asset.id] ?? 0,
                                    isPrimary: asset.id == primaryID,
                                    layout: layout
                                )
                            }
                            if showKeyframeTracks && selectedAssetID == asset.id {
                                keyframeTrackRow(layout: layout)
                            }
                        }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .updating($isViewportPanActive) { _, state, _ in state = true }
                            .onChanged { value in
                                let laneStartX = Double(value.startLocation.x - labelWidth)
                                let beganOnClip = clips.contains { clip in
                                    let startX = layout.x(forFrame: clip.startFrame, frameRate: frameRate)
                                    let endX = layout.x(forFrame: clip.endFrame, frameRate: frameRate)
                                    return laneStartX >= Double(min(startX, endX) - 14)
                                        && laneStartX <= Double(max(startX, endX) + 14)
                                }
                                if abs(value.translation.width) <= abs(value.translation.height) {
                                    if value.startLocation.x >= labelWidth,
                                       value.startLocation.x <= geometry.size.width - reorderControlWidth {
                                        _ = interactionController.begin(.verticalScroll)
                                    }
                                    return
                                }
                                guard value.startLocation.x >= labelWidth,
                                      value.startLocation.x <= geometry.size.width - reorderControlWidth,
                                      !beganOnClip,
                                      draggingClipID == nil,
                                      draggingTrimClipID == nil else { return }
                                if interactionController.owner == nil {
                                    guard interactionController.begin(.viewportPan) else { return }
                                }
                                guard interactionController.owner == .viewportPan else { return }
                                if !viewportPanTransaction.isActive {
                                    _ = viewportPanTransaction.begin(with: viewport)
                                }
                                let delta = value.translation.width - panLastTranslation
                                viewport.pan(horizontalPoints: Double(delta), duration: duration)
                                viewportPanTransaction.updatePreview(viewport)
                                panLastTranslation = value.translation.width
                                onScrub(viewport.centerTime)
                            }
                            .onEnded { value in
                                if interactionController.owner == .viewportPan {
                                    let projectedMomentum = (value.predictedEndTranslation.width - value.translation.width) * 0.22
                                    let momentum = min(max(projectedMomentum, -96), 96)
                                    if abs(momentum) >= 3 {
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            viewport.pan(horizontalPoints: Double(momentum), duration: duration)
                                        }
                                        viewportPanTransaction.updatePreview(viewport)
                                        onScrub(viewport.centerTime)
                                    }
                                }
                                if interactionController.commit(.viewportPan) {
                                    _ = viewportPanTransaction.commit()
                                    onSeek(viewport.centerTime)
                                } else {
                                    _ = interactionController.commit(.verticalScroll)
                                }
                                panLastTranslation = 0
                            }
                    )
                }
            }
            .overlay(alignment: .topLeading) {
                Rectangle()
                    .fill(FlowTheme.accent)
                    .frame(width: 1.5, height: max(geometry.size.height - 47, 1))
                    .shadow(color: FlowTheme.accent.opacity(0.35), radius: 3)
                    .offset(x: labelWidth + playheadPositionX(in: layout), y: 47)
                    .accessibilityElement()
                    .accessibilityLabel("Timeline playhead")
                    .accessibilityValue(TimelineTimebase.timecode(for: playbackState.frame, frameRate: frameRate))
                    .accessibilityIdentifier("editor.timeline.playhead")
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                if let activeSnapFrame {
                    Rectangle()
                        .fill(Color.cyan.opacity(0.95))
                        .frame(width: 1, height: max(geometry.size.height - 35, 1))
                        .shadow(color: Color.cyan.opacity(0.45), radius: 3)
                        .offset(x: labelWidth + layout.x(forFrame: activeSnapFrame, frameRate: frameRate), y: 35)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: clips.map(\.id)) { ids in
                if let selectedClipID, !ids.contains(selectedClipID) { self.selectedClipID = nil }
            }
            .onAppear {
                if !viewport.isConfigured {
                    viewport.seek(to: TimelineTimebase.frame(for: playheadTime, frameRate: frameRate))
                    viewport.updateGeometry(laneWidth: Double(laneWidth), frameRate: frameRate, duration: duration)
                    viewport.setFollowMode(.centered, frameRate: frameRate)
                } else {
                    viewport.updateGeometry(laneWidth: Double(laneWidth), frameRate: frameRate, duration: duration)
                }
            }
            .onChange(of: geometry.size.width) { _ in
                viewport.updateGeometry(laneWidth: Double(laneWidth), frameRate: frameRate, duration: duration)
            }
            .onChange(of: playbackState.frame) { frame in
                // Follow mode is selected when playback starts. Do not re-enable it
                // on every frame: manual pan/zoom must be able to suspend auto-follow.
                viewport.updatePlayback(frame: frame, frameRate: frameRate)
            }
            .onChange(of: currentTime) { time in
                viewport.seek(to: TimelineTimebase.frame(for: time, frameRate: frameRate))
            }
            .onChange(of: isViewportPanActive) { active in
                guard !active else { return }
                if let original = viewportPanTransaction.cancel() {
                    viewport = original
                    onSeek(original.centerTime)
                    _ = interactionController.cancel(.viewportPan)
                } else if interactionController.owner == .verticalScroll {
                    _ = interactionController.cancel(.verticalScroll)
                }
                panLastTranslation = 0
            }
            .onChange(of: isRulerScrubActive) { active in
                guard !active, rulerStartPlayheadTime != nil else { return }
                if let original = rulerViewportTransaction.cancel() {
                    viewport = original
                    onSeek(original.centerTime)
                }
                rulerStartPlayheadTime = nil
                rulerLastTranslation = 0
                lastFrameBoundaryHaptic = nil
                _ = interactionController.cancel(.rulerScrub)
            }
            .onChange(of: isClipMoveGestureActive) { active in
                guard !active, draggingClipID != nil else { return }
                if let original = editViewportTransaction.cancel() { viewport = original }
                onCancelEditTransaction()
                draggingClipID = nil
                clipDragStartFrame = nil
                clipDragStartX = nil
                clipDragGrabOffsetFrames = nil
                clipDragTranslation = 0
                activeSnapFrame = nil
                lastFrameBoundaryHaptic = nil
                _ = interactionController.cancel(.clipMove)
            }
            .onChange(of: isMarkerMoveGestureActive) { active in
                guard !active, draggingMarkerID != nil, markerDragStartFrame != nil else { return }
                if let original = editViewportTransaction.cancel() { viewport = original }
                _ = interactionController.cancel(.markerMove)
                onCancelEditTransaction()
                draggingMarkerID = nil
                markerDragStartFrame = nil
                markerDragStartX = nil
            }
            .onChange(of: isTrimGestureActive) { active in
                guard !active, draggingTrimClipID != nil else { return }
                if let original = editViewportTransaction.cancel() { viewport = original }
                onCancelEditTransaction()
                draggingTrimClipID = nil
                draggingTrimEdge = nil
                trimDragStartFrame = nil
                trimDragStartX = nil
                trimDragGrabOffsetFrames = nil
                trimTranslation = 0
                activeSnapFrame = nil
                lastFrameBoundaryHaptic = nil
                _ = interactionController.cancel(.trim)
            }
            .onChange(of: isTrackReorderGestureActive) { active in
                guard !active, draggingLayerID != nil else { return }
                onCancelEditTransaction()
                draggingLayerID = nil
                reorderTargetLayerID = nil
                layerDragTranslation = 0
                _ = interactionController.cancel(.trackReorder)
            }
            .onChange(of: isRangeSelectionGestureActive) { active in
                guard !active, rangeSelectionAnchorIndex != nil else { return }
                selectedAssetIDs = rangeSelectionBaseIDs
                selectedAssetID = rangeSelectionBasePrimaryID
                isSelectionMode = rangeSelectionBaseMode
                rangeSelectionAnchorIndex = nil
                rangeSelectionBaseIDs.removeAll()
                rangeSelectionBasePrimaryID = nil
                _ = interactionController.cancel(.rangeSelect)
            }
            .onChange(of: isKeyframeMoveGestureActive) { active in
                guard !active, draggingKeyframeID != nil else { return }
                resetKeyframeDrag(cancel: true)
            }
            )
        }
        .modifier(TimelinePinchZoomModifier(
            viewport: $viewport,
            interactionController: $interactionController,
            leadingInset: Double(labelWidth),
            trailingInset: Double(reorderControlWidth),
            isPlaybackActive: playbackState.isPlaying,
            frameRate: frameRate,
            duration: duration
        ))
        .background(FlowTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.timeline.panel")
        .alert("Go to Timecode", isPresented: $showingTimecodePrompt) {
            TextField("HH:MM:SS:FF", text: $timecodeInput)
            Button("Go") {
                if let frame = TimelineViewportModel.frame(fromTimecode: timecodeInput, frameRate: frameRate) {
                    viewport.seek(to: frame)
                    onSeek(TimelineTimebase.seconds(for: frame, frameRate: frameRate))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter hours, minutes, seconds and frames.")
        }
        )
    }

    private func ruler(layout: TimelineCoordinateSpace, duration: Double) -> some View {
        HStack(spacing: 0) {
            Button {
                viewport.setFollowMode(.centered, frameRate: frameRate)
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(viewport.followMode == .off ? FlowTheme.secondaryText : FlowTheme.accent)
                    .frame(width: labelWidth, alignment: .center)
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("Center timeline on playhead")
            .contextMenu {
                Button("Fit Composition") {
                    viewport.fitComposition(duration: duration, laneWidth: Double(layout.laneWidth))
                }
                Button("Fit Selection") {
                    let selectedIDs = selectedAssetIDs.isEmpty
                        ? Set(selectedAssetID.map { [$0] } ?? [])
                        : selectedAssetIDs
                    let selectedClips = clips.filter { selectedIDs.contains($0.mediaID) }
                    if let first = selectedClips.map(\.startFrame).min(),
                       let last = selectedClips.map(\.endFrame).max() {
                        let lowerTime = TimelineTimebase.seconds(for: first, frameRate: frameRate)
                        let upperTime = TimelineTimebase.seconds(for: last, frameRate: frameRate)
                        let minimumSpan = 1.0 / Double(max(frameRate, 1))
                        let selectionRange = ClosedRange<Double>(
                            uncheckedBounds: (lower: lowerTime, upper: max(upperTime, lowerTime + minimumSpan))
                        )
                        viewport.fit(range: selectionRange, duration: duration, laneWidth: Double(layout.laneWidth))
                    }
                }
                Button("Previous Frame") {
                    viewport.stepFrames(-1)
                    onSeek(TimelineTimebase.seconds(for: viewport.playheadFrame, frameRate: frameRate))
                }
                Button("Next Frame") {
                    viewport.stepFrames(1)
                    onSeek(TimelineTimebase.seconds(for: viewport.playheadFrame, frameRate: frameRate))
                }
                Button("Previous Second") {
                    viewport.stepSeconds(-1, frameRate: frameRate)
                    onSeek(TimelineTimebase.seconds(for: viewport.playheadFrame, frameRate: frameRate))
                }
                Button("Next Second") {
                    viewport.stepSeconds(1, frameRate: frameRate)
                    onSeek(TimelineTimebase.seconds(for: viewport.playheadFrame, frameRate: frameRate))
                }
                Button("Go to Timecode…") { showingTimecodePrompt = true }
                Button("Follow Playhead (Center)") {
                    viewport.setFollowMode(.centered, frameRate: frameRate)
                }
                Button("Follow Playhead (Edge)") {
                    viewport.setFollowMode(.edge, frameRate: frameRate)
                }
                Button("Stop Following") {
                    viewport.setFollowMode(.off, frameRate: frameRate)
                }
            }

            let tickInterval = rulerTickInterval(for: layout.pointsPerSecond)
            let visibleHalfSpan = Double(layout.laneWidth / 2) / Double(max(layout.pointsPerSecond, 0.001))
            let firstTick = max(Int(floor((layout.viewportCenterTime - visibleHalfSpan) / tickInterval)), 0)
            let lastTick = min(Int(ceil((layout.viewportCenterTime + visibleHalfSpan) / tickInterval)), Int(ceil(duration / tickInterval)))
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    guard firstTick <= lastTick else { return }
                    let baselineY: CGFloat = 24
                    var baseline = Path()
                    baseline.move(to: CGPoint(x: 0, y: baselineY))
                    baseline.addLine(to: CGPoint(x: size.width, y: baselineY))
                    context.stroke(baseline, with: .color(FlowTheme.separator.opacity(0.9)), lineWidth: 0.8)

                    for tick in firstTick...lastTick {
                        let tickTime = Double(tick) * tickInterval
                        let x = layout.x(forSeconds: tickTime)
                        let label = Text(rulerLabel(tickTime))
                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                            .foregroundColor(FlowTheme.secondaryText)
                        context.draw(label, at: CGPoint(x: x, y: 6), anchor: .center)

                        var majorTick = Path()
                        majorTick.move(to: CGPoint(x: x, y: 13))
                        majorTick.addLine(to: CGPoint(x: x, y: baselineY))
                        context.stroke(majorTick, with: .color(FlowTheme.secondaryText.opacity(0.8)), lineWidth: 1)

                        if layout.pointsPerSecond >= 12 && tickInterval <= 5 {
                            for subdivision in 1..<4 {
                                let subX = layout.x(forSeconds: tickTime + tickInterval * Double(subdivision) / 4)
                                let isMidpoint = subdivision == 2
                                var minorTick = Path()
                                minorTick.move(to: CGPoint(x: subX, y: baselineY - (isMidpoint ? 7 : 4)))
                                minorTick.addLine(to: CGPoint(x: subX, y: baselineY))
                                context.stroke(
                                    minorTick,
                                    with: .color(FlowTheme.separator.opacity(isMidpoint ? 0.9 : 0.65)),
                                    lineWidth: isMidpoint ? 0.9 : 0.7
                                )
                            }
                        }
                    }
                }
                .frame(width: layout.laneWidth, height: EditorWorkspaceLayoutMetrics.timelineRulerHeight)
                .accessibilityElement()
                .accessibilityLabel("Timeline ruler")
                .accessibilityIdentifier("editor.timeline.rulerLane")

                ForEach(markers) { marker in
                    let markerColor = markerTint(marker.color)
                    Button {
                        onSeek(TimelineTimebase.seconds(for: marker.frame, frameRate: frameRate))
                        onSelectMarker(marker)
                    } label: {
                        VStack(spacing: 0) {
                            Image(systemName: "flag.fill")
                                .font(.system(size: selectedMarkerID == marker.id ? 9 : 8, weight: .bold))
                                .foregroundStyle(selectedMarkerID == marker.id ? FlowTheme.background : markerColor)
                                .padding(4)
                                .background(selectedMarkerID == marker.id ? markerColor : FlowTheme.surface, in: Circle())
                                .overlay {
                                    Circle().stroke(
                                        selectedMarkerID == marker.id ? FlowTheme.accent : markerColor.opacity(0.8),
                                        lineWidth: selectedMarkerID == marker.id ? 1.4 : 0.8
                                    )
                                }
                            Rectangle().fill(markerColor.opacity(0.9)).frame(width: 1, height: 8)
                        }
                        .frame(width: EditorWorkspaceLayoutMetrics.timelineMarkerWidth, height: EditorWorkspaceLayoutMetrics.timelineMarkerHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .accessibilityLabel("Marker at frame \(marker.frame), \(TimelineTimebase.timecode(for: marker.frame, frameRate: frameRate)). Drag to move.")
                    .accessibilityValue(selectedMarkerID == marker.id ? "Selected" : "Not selected")
                    .accessibilityAddTraits(selectedMarkerID == marker.id ? .isSelected : [])
                    .accessibilityIdentifier("editor.timeline.marker.\(marker.id.uuidString)")
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 4)
                            .updating($isMarkerMoveGestureActive) { _, state, _ in state = true }
                            .onChanged { value in
                                if draggingMarkerID != marker.id {
                                    guard interactionController.begin(.markerMove) else { return }
                                    onBeginEditTransaction()
                                    _ = editViewportTransaction.begin(with: viewport)
                                    draggingMarkerID = marker.id
                                    markerDragStartFrame = marker.frame
                                    markerDragStartX = layout.x(forFrame: marker.frame, frameRate: frameRate)
                                        + value.startLocation.x
                                        - EditorWorkspaceLayoutMetrics.timelineMarkerWidth / 2
                                }
                                guard interactionController.owner == .markerMove,
                                      let startFrame = markerDragStartFrame,
                                      let startX = markerDragStartX else { return }
                                let pointerX = startX + value.translation.width
                                viewport.autoScroll(pointerX: Double(pointerX), duration: duration)
                                let currentLayout = TimelineCoordinateSpace(
                                    viewport: viewport,
                                    laneWidth: layout.laneWidth,
                                    frameRate: frameRate
                                )
                                let proposedFrame = TimelineTimebase.frame(
                                    for: currentLayout.seconds(forLaneX: pointerX),
                                    frameRate: frameRate
                                )
                                let targetFrame = snappedMarkerFrame(proposedFrame, excluding: marker.id)
                                onMoveMarker(marker.id, targetFrame)
                            }
                            .onEnded { _ in
                                guard draggingMarkerID == marker.id else { return }
                                _ = interactionController.commit(.markerMove)
                                _ = editViewportTransaction.commit()
                                onCommitMarkerMove()
                                draggingMarkerID = nil
                                markerDragStartFrame = nil
                                markerDragStartX = nil
                            }
                    )
                    .contextMenu {
                        Text("Frame \(marker.frame)")
                        Text("Time \(TimelineTimebase.timecode(for: marker.frame, frameRate: frameRate))")
                        Text("Timeline position \(marker.positionInFrames) frames")
                    }
                    .offset(x: layout.centeredX(forFrame: marker.frame, frameRate: frameRate, itemWidth: EditorWorkspaceLayoutMetrics.timelineMarkerWidth))
                }
            }
            .frame(width: layout.laneWidth, height: EditorWorkspaceLayoutMetrics.timelineRulerHeight, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .updating($isRulerScrubActive) { _, state, _ in state = true }
                    .onChanged { value in
                        if rulerStartPlayheadTime == nil {
                            guard interactionController.begin(.rulerScrub) else { return }
                            rulerStartPlayheadTime = playheadTime
                            rulerLastTranslation = 0
                            lastFrameBoundaryHaptic = nil
                            _ = rulerViewportTransaction.begin(with: viewport)
                        }
                        guard interactionController.owner == .rulerScrub else { return }
                        let delta = value.translation.width - rulerLastTranslation
                        viewport.pan(horizontalPoints: Double(delta), duration: duration)
                        rulerViewportTransaction.updatePreview(viewport)
                        rulerLastTranslation = value.translation.width
                        let targetFrame = TimelineTimebase.frame(for: viewport.centerTime, frameRate: frameRate)
                        emitFrameBoundaryHaptic(targetFrame, frameRate: frameRate)
                        onScrub(viewport.centerTime)
                    }
                    .onEnded { _ in
                        guard interactionController.commit(.rulerScrub) else { return }
                        _ = rulerViewportTransaction.commit()
                        rulerLastTranslation = 0
                        rulerStartPlayheadTime = nil
                        lastFrameBoundaryHaptic = nil
                        onSeek(viewport.centerTime)
                    }
            )
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { value in
                        let targetTime = frameAlignedTime(layout.seconds(forLaneX: value.location.x))
                        let delta = (layout.viewportCenterTime - targetTime) * Double(layout.pointsPerSecond)
                        viewport.pan(horizontalPoints: delta, duration: duration)
                        onScrub(viewport.centerTime)
                        onSeek(viewport.centerTime)
                    }
            )
            .frame(width: layout.laneWidth, height: EditorWorkspaceLayoutMetrics.timelineRulerHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
            Color.clear.frame(width: reorderControlWidth, height: EditorWorkspaceLayoutMetrics.timelineRulerHeight)
        }
        .frame(height: EditorWorkspaceLayoutMetrics.timelineRulerHeight)
        .background(FlowTheme.surface)
        .accessibilityIdentifier("editor.timeline.ruler")
    }

    private var audioSectionHeader: some View {
        HStack(spacing: 7) {
            Image(systemName: "waveform").font(.system(size: 8, weight: .bold))
            Text("AUDIO TRACKS").font(.system(size: 7, weight: .bold, design: .monospaced)).tracking(1)
            Spacer()
        }
        .foregroundStyle(FlowTheme.secondaryText)
        .padding(.leading, 12)
        .frame(height: 17)
        .background(FlowTheme.surface.opacity(0.95))
        .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
    }

    private func cacheStatusStrip(layout: TimelineCoordinateSpace) -> some View {
        let memoryFrames = cacheCoverageStore.ranges.filter { $0.level == .memory }
            .reduce(0) { $0 + max($1.endFrame - $1.startFrame, 0) }
        let diskFrames = cacheCoverageStore.ranges.filter { $0.level == .disk }
            .reduce(0) { $0 + max($1.endFrame - $1.startFrame, 0) }
        let playheadFrame = TimelineTimebase.frame(for: playheadTime, frameRate: frameRate)
        let memoryAtPlayhead = cacheCoverageStore.ranges.contains {
            $0.level == .memory && playheadFrame >= $0.startFrame && playheadFrame < $0.endFrame
        }
        let diskAtPlayhead = cacheCoverageStore.ranges.contains {
            $0.level == .disk && playheadFrame >= $0.startFrame && playheadFrame < $0.endFrame
        }

        return HStack(spacing: 0) {
            HStack(spacing: 2) {
                Circle()
                    .fill(memoryAtPlayhead ? Color.green : Color.green.opacity(0.35))
                    .frame(width: 5, height: 5)
                Text("M\(memoryFrames)")
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.green)
                Circle()
                    .fill(diskAtPlayhead ? Color.blue : Color.blue.opacity(0.35))
                    .frame(width: 5, height: 5)
                Text("D\(diskFrames)")
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.blue)
            }
            .padding(.leading, 8)
            .frame(width: labelWidth, alignment: .leading)

            Canvas { context, size in
                let width = max(size.width, 1)
                for range in cacheCoverageStore.ranges {
                    let startX = layout.x(forFrame: range.startFrame, frameRate: frameRate)
                    let endX = layout.x(forFrame: range.endFrame, frameRate: frameRate)
                    let left = max(min(startX, endX), 0)
                    let right = min(max(startX, endX), width)
                    guard right > left else { continue }
                    let rect = CGRect(x: left, y: 3, width: right - left, height: 5)
                    let color = range.level == .memory ? Color.green : Color.blue
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                }

                let playheadX = playheadPositionX(in: layout)
                if playheadX >= 0 && playheadX <= width {
                    var marker = Path()
                    marker.move(to: CGPoint(x: playheadX, y: 1))
                    marker.addLine(to: CGPoint(x: playheadX, y: 10))
                    context.stroke(marker, with: .color(FlowTheme.accent), lineWidth: 1.5)
                }
            }
            .frame(width: layout.laneWidth, height: 12)
            .background(FlowTheme.elevated.opacity(0.55))
            .clipped()
        }
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Cache. Memory frames: \(memoryFrames). Disk frames: \(diskFrames). " +
            "Playhead in memory: \(memoryAtPlayhead). Playhead on disk: \(diskAtPlayhead)."
        )
    }

    private func trackControls(for asset: MediaAsset) -> some View {
        let isVisible = visibleAssetIDs.contains(asset.id)
        let isSolo = soloAssetIDs.contains(asset.id)
        let isLocked = lockedAssetIDs.contains(asset.id)
        let isAudio = asset.kind == .audio
        return HStack(spacing: 1) {
            Button { onSetLayerVisible(asset.id, !isVisible) } label: {
                Image(systemName: isVisible ? "eye" : "eye.slash")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isVisible ? FlowTheme.secondaryText : .orange)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel(isVisible ? "Hide \(asset.originalName)" : "Show \(asset.originalName)")
            Button { onSetLayerSolo(asset.id, !isSolo) } label: {
                Text("S")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(isSolo ? FlowTheme.accent : FlowTheme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel(isSolo ? "Unsolo \(asset.originalName)" : "Solo \(asset.originalName)")
            if isAudio {
                Button { onSetAudioMuted(asset.id, !mutedAudioAssetIDs.contains(asset.id)) } label: {
                    Image(systemName: mutedAudioAssetIDs.contains(asset.id) ? "speaker.slash" : "speaker.wave.2")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(mutedAudioAssetIDs.contains(asset.id) ? .orange : FlowTheme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FlowEditorControlButtonStyle())
                .accessibilityLabel(mutedAudioAssetIDs.contains(asset.id) ? "Unmute \(asset.originalName)" : "Mute \(asset.originalName)")
            }
            Button { onSetLayerLocked(asset.id, !isLocked) } label: {
                Image(systemName: isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isLocked ? FlowTheme.accent : FlowTheme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel(isLocked ? "Unlock \(asset.originalName)" : "Lock \(asset.originalName)")
        }
        .frame(maxWidth: .infinity)
    }

    private func rootCompositionRow(layout: TimelineCoordinateSpace, duration: Double) -> some View {
        let startX = max(layout.x(forSeconds: 0), 0)
        let endX = min(layout.x(forSeconds: duration), layout.laneWidth)
        return HStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(FlowTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("ROOT")
                        .font(.system(size: 6, weight: .heavy, design: .monospaced))
                        .foregroundStyle(FlowTheme.accent)
                    Text(compositionName)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)
            .frame(width: labelWidth, height: rowHeight)
            .background(FlowTheme.elevated)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5).fill(FlowTheme.accent.opacity(0.10))
                RoundedRectangle(cornerRadius: 5).stroke(FlowTheme.accent.opacity(0.55), lineWidth: 1)
                Text("Composition range")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .padding(.horizontal, 6)
            }
            .frame(width: max(endX - startX, 1), height: 16)
            .offset(x: startX, y: 0)
            .frame(width: layout.laneWidth, height: rowHeight, alignment: .leading)
            .clipped()
            Image(systemName: "lock.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(FlowTheme.subtleText)
                .frame(width: reorderControlWidth, height: rowHeight)
                .background(FlowTheme.elevated)
        }
        .background(FlowTheme.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.accent.opacity(0.5)).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(compositionName), root composition track")
    }

    private func trackRow(
        _ asset: MediaAsset,
        clips: [TimelineClip],
        index: Int,
        isPrimary: Bool,
        layout: TimelineCoordinateSpace
    ) -> some View {
        let selected = selectedAssetIDs.contains(asset.id) || selectedAssetID == asset.id
        let tint = color(for: asset.labelColor)
        let rowKeyframes = layerKeyframes[asset.id] ?? []
        let fps = TimelineTimebase.normalizedFrameRate(frameRate)

        return HStack(spacing: 0) {
            Button {
                selectLayer(asset.id)
            } label: {
                TimelineLayerHierarchyLabel(
                    index: index,
                    iconName: icon(for: asset.kind),
                    title: asset.originalName,
                    selected: selected,
                    tint: tint,
                    isLocked: lockedAssetIDs.contains(asset.id),
                    isPrimary: isPrimary,
                    depth: hierarchyDepth(for: asset.id),
                    width: trackNameWidth,
                    height: rowHeight
                )
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .contextMenu {
                Button { selectLayer(asset.id) } label: { Label(selected ? "Deselect Layer" : "Select Layer", systemImage: "cursorarrow") }
                Button {
                    isSelectionMode = true
                    selectedAssetIDs.insert(asset.id)
                    selectedAssetID = asset.id
                } label: { Label("Select Multiple", systemImage: "checkmark.circle.badge.plus") }
                if hasChildren(asset.id) {
                    Button {
                        toggleCollapsedLayer(asset.id)
                    } label: {
                        Label(
                            collapsedLayerIDs.contains(asset.id) ? "Expand Children" : "Collapse Children",
                            systemImage: collapsedLayerIDs.contains(asset.id) ? "chevron.down" : "chevron.right"
                        )
                    }
                }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 14)
                    .updating($isRangeSelectionGestureActive) { _, state, _ in state = true }
                    .onChanged { value in
                        guard value.startLocation.x <= trackNameWidth,
                              abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                        if rangeSelectionAnchorIndex == nil {
                            guard interactionController.begin(.rangeSelect) else { return }
                            rangeSelectionAnchorIndex = index
                            rangeSelectionBaseIDs = selectedAssetIDs
                            rangeSelectionBasePrimaryID = selectedAssetID
                            rangeSelectionBaseMode = isSelectionMode
                            isSelectionMode = true
                        }
                        guard interactionController.owner == .rangeSelect else { return }
                        let layerRows = orderedMedia
                        guard let anchor = rangeSelectionAnchorIndex, !layerRows.isEmpty else { return }
                        let delta = Int((value.translation.height / rowHeight).rounded())
                        let target = min(max(anchor + delta, 0), layerRows.count - 1)
                        selectedAssetIDs = TimelineLayerSelection.rangeSelection(
                            layerIDs: layerRows.map(\.id),
                            anchorIndex: anchor,
                            targetIndex: target,
                            adding: rangeSelectionBaseIDs
                        )
                        selectedAssetID = asset.id
                    }
                    .onEnded { _ in
                        _ = interactionController.commit(.rangeSelect)
                        rangeSelectionAnchorIndex = nil
                        rangeSelectionBaseIDs.removeAll()
                        rangeSelectionBasePrimaryID = nil
                    }
            )
            .accessibilityHint("Swipe vertically in the layer column to select a range")
            .accessibilityAction(named: Text("Select Layer")) {
                selectLayer(asset.id)
            }

            TimelineLayerHierarchyDisclosure(
                hasChildren: hasChildren(asset.id),
                isCollapsed: collapsedLayerIDs.contains(asset.id),
                width: hierarchyControlWidth,
                height: rowHeight,
                onToggle: { toggleCollapsedLayer(asset.id) }
            )

            trackControls(for: asset)
                .frame(width: trackControlWidth, height: rowHeight)
                .background(isPrimary ? FlowTheme.elevated.opacity(0.95) : FlowTheme.surface)

            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: layout.laneWidth, height: rowHeight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedAssetID = nil
                        selectedAssetIDs.removeAll()
                        isSelectionMode = false
                    }

                ForEach(clips) { clip in
                    let startSeconds = TimelineTimebase.seconds(for: clip.startFrame, frameRate: fps)
                    let durationSeconds = Double(clip.durationFrames) / Double(fps)
                    let clipWidth = max(CGFloat(durationSeconds) * layout.pointsPerSecond, 10)
                    let moving = draggingClipID == clip.id
                    let clipSelected = selectedClipID == clip.id
                    let movePointerX = (clipDragStartX ?? 0) + clipDragTranslation
                    let movePointerFrame = TimelineTimebase.frame(
                        for: layout.seconds(forLaneX: movePointerX),
                        frameRate: fps
                    )
                    let moveTargetFrame = moving
                        ? snappedFrame(
                            max(movePointerFrame + (clipDragGrabOffsetFrames ?? 0), 0),
                            excluding: clip.id,
                            frameRate: fps
                        )
                        : clip.startFrame
                    let movePreviewOffset = moving
                        ? CGFloat(moveTargetFrame - clip.startFrame) / CGFloat(fps) * layout.pointsPerSecond
                        : 0
                    let clipOffset = max(
                        layout.x(forSeconds: startSeconds) + movePreviewOffset,
                        layout.x(forFrame: 0, frameRate: fps)
                    )
                    let trimming = draggingTrimClipID == clip.id
                    let trimPointerX = (trimDragStartX ?? 0) + trimTranslation
                    let trimPointerFrame = TimelineTimebase.frame(
                        for: layout.seconds(forLaneX: trimPointerX),
                        frameRate: fps
                    )
                    let trimPreviewFrame = snappedFrame(
                        trimPointerFrame + (trimDragGrabOffsetFrames ?? 0),
                        excluding: clip.id,
                        frameRate: fps
                    )
                    let leadingTarget = min(
                        max(trimPreviewFrame, clip.minimumStartFrame),
                        max(clip.endFrame - 1, 0)
                    )
                    let trailingTarget = min(
                        max(trimPreviewFrame, clip.startFrame + 1),
                        clip.maximumEndFrame
                    )
                    let leadingDelta = trimming && draggingTrimEdge == .leading
                        ? CGFloat(leadingTarget - clip.startFrame) / CGFloat(fps) * layout.pointsPerSecond
                        : 0
                    let trailingDelta = trimming && draggingTrimEdge == .trailing
                        ? CGFloat(trailingTarget - clip.endFrame) / CGFloat(fps) * layout.pointsPerSecond
                        : 0
                    let visibleOffset = clipOffset + leadingDelta
                    let visibleWidth = max(clipWidth - leadingDelta + trailingDelta, 10)

                    TimelineClipLaneItemView(
                        asset: asset,
                        clip: clip,
                        frameRate: fps,
                        width: visibleWidth,
                        selected: clipSelected,
                        tint: tint,
                        waveform: waveforms[asset.id]
                    )
                    .overlay(alignment: .leading) {
                        trimHandle(clip: clip, edge: .leading, layout: layout)
                    }
                    .overlay(alignment: .trailing) {
                        trimHandle(clip: clip, edge: .trailing, layout: layout)
                    }
                    .offset(x: max(visibleOffset, layout.x(forFrame: 0, frameRate: fps)), y: 4)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedClipID = clip.id }
                    .gesture(
                        DragGesture(minimumDistance: 5)
                            .updating($isClipMoveGestureActive) { _, state, _ in state = true }
                            .onChanged { value in
                                guard draggingTrimClipID == nil,
                                      !lockedAssetIDs.contains(asset.id),
                                      abs(value.translation.width) > abs(value.translation.height) else { return }
                                if draggingClipID != clip.id {
                                    guard interactionController.begin(.clipMove) else { return }
                                    _ = editViewportTransaction.begin(with: viewport)
                                    onBeginEditTransaction()
                                    lastFrameBoundaryHaptic = nil
                                    draggingClipID = clip.id
                                    clipDragStartFrame = clip.startFrame
                                    let startX = layout.x(forFrame: clip.startFrame, frameRate: fps) + value.startLocation.x
                                    let pointerStartFrame = TimelineTimebase.frame(
                                        for: layout.seconds(forLaneX: startX),
                                        frameRate: fps
                                    )
                                    clipDragStartX = startX
                                    clipDragGrabOffsetFrames = clip.startFrame - pointerStartFrame
                                }
                                guard interactionController.owner == .clipMove,
                                      let startX = clipDragStartX,
                                      let grabOffset = clipDragGrabOffsetFrames else { return }
                                let dragX = startX + value.translation.width
                                viewport.autoScroll(pointerX: Double(dragX), duration: duration)
                                editViewportTransaction.updatePreview(viewport)
                                let currentLayout = TimelineCoordinateSpace(
                                    viewport: viewport,
                                    laneWidth: layout.laneWidth,
                                    frameRate: fps
                                )
                                let pointerFrame = TimelineTimebase.frame(
                                    for: currentLayout.seconds(forLaneX: dragX),
                                    frameRate: fps
                                )
                                let candidateFrame = max(pointerFrame + grabOffset, 0)
                                emitFrameBoundaryHaptic(candidateFrame, frameRate: fps)
                                let nextSnapFrame = snapCandidateFrame(candidateFrame, excluding: clip.id, frameRate: fps)
                                setActiveSnapFrame(nextSnapFrame)
                                clipDragTranslation = value.translation.width
                            }
                            .onEnded { value in
                                guard interactionController.owner == .clipMove,
                                      draggingClipID == clip.id,
                                      clipDragStartFrame != nil else {
                                    if draggingClipID == clip.id {
                                        _ = interactionController.cancel(.clipMove)
                                        if let original = editViewportTransaction.cancel() { viewport = original }
                                        onCancelEditTransaction()
                                    }
                                    draggingClipID = nil
                                    clipDragStartFrame = nil
                                    clipDragStartX = nil
                                    clipDragGrabOffsetFrames = nil
                                    clipDragTranslation = 0
                                    activeSnapFrame = nil
                                    return
                                }
                                guard let startX = clipDragStartX,
                                      let grabOffset = clipDragGrabOffsetFrames else {
                                    _ = interactionController.cancel(.clipMove)
                                    if let original = editViewportTransaction.cancel() { viewport = original }
                                    onCancelEditTransaction()
                                    draggingClipID = nil
                                    clipDragStartFrame = nil
                                    clipDragStartX = nil
                                    clipDragGrabOffsetFrames = nil
                                    clipDragTranslation = 0
                                    activeSnapFrame = nil
                                    return
                                }
                                let dragX = startX + value.translation.width
                                viewport.autoScroll(pointerX: Double(dragX), duration: duration)
                                editViewportTransaction.updatePreview(viewport)
                                let currentLayout = TimelineCoordinateSpace(
                                    viewport: viewport,
                                    laneWidth: layout.laneWidth,
                                    frameRate: fps
                                )
                                let pointerFrame = TimelineTimebase.frame(
                                    for: currentLayout.seconds(forLaneX: dragX),
                                    frameRate: fps
                                )
                                let proposedFrame = max(pointerFrame + grabOffset, 0)
                                let target = snappedFrame(proposedFrame, excluding: clip.id, frameRate: fps)
                                onMoveClip(clip.id, target, true)
                                onCommitEditTransaction()
                                _ = interactionController.commit(.clipMove)
                                _ = editViewportTransaction.commit()
                                emitTimelineHaptic(.medium)
                                draggingClipID = nil
                                clipDragStartFrame = nil
                                clipDragStartX = nil
                                clipDragGrabOffsetFrames = nil
                                clipDragTranslation = 0
                                activeSnapFrame = nil
                                lastFrameBoundaryHaptic = nil
                            }
                    )
                    .accessibilityLabel("\(asset.originalName) clip")
                    .accessibilityValue("Starts at frame \(clip.startFrame), ends at frame \(clip.endFrame)")
                    .accessibilityHint("Adjust to move this clip one frame at a time")
                    .accessibilityAdjustableAction { direction in
                        let delta = direction == .increment ? 1 : -1
                        let target = max(TimelineEngine.destinationFrame(startFrame: clip.startFrame, offset: delta), 0)
                        onMoveClip(clip.id, target, true)
                        emitTimelineHaptic(.medium)
                    }
                }

                ForEach(rowKeyframes) { keyframe in
                    let layerStart = layerStartFrames[asset.id] ?? 0
                    let isKeyframeSelected = selectedKeyframeIDs.contains(keyframe.id)
                    let isDraggingKeyframe = draggingKeyframeID != nil
                        && keyframeDragLayerID == asset.id
                        && keyframeDragIDs.contains(keyframe.id)
                    let previewLocalFrame = isDraggingKeyframe
                        ? TimelineEngine.destinationFrame(startFrame: keyframe.frame, offset: keyframeDragDelta)
                        : keyframe.frame
                    AnyView(
                    Image(systemName: "diamond.fill")
                        .font(.system(size: isKeyframeSelected ? 10 : 8, weight: .bold))
                        .foregroundStyle(isKeyframeSelected ? FlowTheme.primaryText : FlowTheme.accent)
                        .frame(width: EditorWorkspaceLayoutMetrics.timelineMarkerWidth, height: EditorWorkspaceLayoutMetrics.timelineMarkerHeight)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectTimelineKeyframe(keyframe, layerID: asset.id)
                            onSeek(TimelineTimebase.seconds(
                                for: TimelineKeyframeEditing.compositionFrame(localFrame: keyframe.frame, layerStartFrame: layerStart),
                                frameRate: fps
                            ))
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default) {
                            selectTimelineKeyframe(keyframe, layerID: asset.id)
                            onSeek(TimelineTimebase.seconds(
                                for: TimelineKeyframeEditing.compositionFrame(localFrame: keyframe.frame, layerStartFrame: layerStart),
                                frameRate: fps
                            ))
                        }
                    .gesture(
                        DragGesture(minimumDistance: 3)
                            .updating($isKeyframeMoveGestureActive) { _, state, _ in state = true }
                            .onChanged { value in
                                updateKeyframeDrag(
                                    keyframe,
                                    layerID: asset.id,
                                    rowKeyframes: rowKeyframes,
                                    translation: value.translation.width,
                                    layout: layout,
                                    frameRate: fps
                                )
                            }
                            .onEnded { value in
                                finishKeyframeDrag(
                                    keyframe,
                                    layerID: asset.id,
                                    rowKeyframes: rowKeyframes,
                                    translation: value.translation.width,
                                    layout: layout,
                                    frameRate: fps
                                )
                            }
                    )
                    .contextMenu {
                        Button("Select Keyframe") {
                            isKeyframeMultiSelectEnabled = false
                            selectTimelineKeyframe(keyframe, layerID: asset.id)
                        }
                        Button(isKeyframeMultiSelectEnabled ? "Toggle Keyframe Selection" : "Enable Multi-Select") {
                            if isKeyframeMultiSelectEnabled {
                                selectTimelineKeyframe(keyframe, layerID: asset.id)
                            } else {
                                isKeyframeMultiSelectEnabled = true
                                selectTimelineKeyframe(keyframe, layerID: asset.id, forceAdd: true)
                            }
                        }
                        Divider()
                        Button("Copy Selected Keyframes") {
                            let ids = selectedKeyframeIDs.isEmpty ? [keyframe.id] : selectedKeyframeIDs
                            copiedTimelineKeyframes = rowKeyframes.filter { ids.contains($0.id) }
                        }
                        Button("Paste at Playhead") {
                            pasteTimelineKeyframes(into: asset.id, rowKeyframes: rowKeyframes, layerStartFrame: layerStart)
                        }
                        .disabled(copiedTimelineKeyframes.isEmpty)
                        Button("Delete Selected Keyframes", role: .destructive) {
                            deleteTimelineKeyframes(layerID: asset.id, rowKeyframes: rowKeyframes, fallbackID: keyframe.id)
                        }
                    }
                    .offset(
                        x: layout.centeredX(
                            forLocalFrame: previewLocalFrame,
                            layerStartFrame: layerStart,
                            frameRate: fps,
                            itemWidth: 18
                        ),
                        y: 0
                    )
                    .accessibilityLabel("\(keyframe.property) keyframe at local frame \(keyframe.frame)")
                    .accessibilityValue(isKeyframeSelected ? "Selected" : "Not selected")
                    .accessibilityHint("Drag to move. Use the context menu to copy, paste or delete.")
                    )
                }
            }
            .frame(width: layout.laneWidth, height: rowHeight, alignment: .topLeading)
            .background(isPrimary ? FlowTheme.surface.opacity(0.75) : FlowTheme.background.opacity(0.8))
            .clipped()
            .offset(x: draggingLayerID == asset.id ? layerDragHorizontalTranslation : 0)
            reorderHandle(for: asset, selected: selected, isPrimary: isPrimary, layout: layout)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
        .overlay(alignment: .top) {
            if reorderTargetLayerID == asset.id, draggingLayerID != asset.id {
                Rectangle().fill(FlowTheme.accent).frame(height: 2).padding(.leading, labelWidth)
            }
        }
        .offset(y: draggingLayerID == asset.id ? layerDragTranslation : 0)
    }

    private func reorderTargetID(for asset: MediaAsset, translationY: CGFloat) -> UUID? {
        let parentID = layerParentIDs[asset.id]
        let group = orderedMedia.filter {
            ($0.kind == .audio) == (asset.kind == .audio) && layerParentIDs[$0.id] == parentID
        }
        guard let currentIndex = group.firstIndex(where: { $0.id == asset.id }), !group.isEmpty else { return nil }
        let rowDelta = Int((translationY / rowHeight).rounded())
        let targetIndex = min(max(currentIndex + rowDelta, 0), group.count - 1)
        return group[targetIndex].id
    }
    
    private func reorderHandle(
        for asset: MediaAsset,
        selected: Bool,
        isPrimary: Bool,
        layout: TimelineCoordinateSpace
    ) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.secondaryText)
            .frame(width: reorderControlWidth, height: rowHeight)
            .background(isPrimary ? FlowTheme.elevated.opacity(0.95) : (selected ? FlowTheme.elevated : FlowTheme.surface))
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 2)
                    .updating($isTrackReorderGestureActive) { _, state, _ in state = true }
                    .onChanged { value in
                        guard !lockedAssetIDs.contains(asset.id) else { return }
                        if draggingLayerID != asset.id {
                            guard interactionController.begin(.trackReorder) else { return }
                            onBeginEditTransaction()
                        }
                        guard interactionController.owner == .trackReorder else { return }
                        draggingLayerID = asset.id
                        layerDragHorizontalTranslation = value.translation.width
                        layerDragTranslation = value.translation.height
                        if abs(value.translation.height) > abs(value.translation.width) {
                            reorderTargetLayerID = reorderTargetID(for: asset, translationY: value.translation.height)
                        } else {
                            reorderTargetLayerID = nil
                        }
                    }
                    .onEnded { value in
                        guard interactionController.owner == .trackReorder,
                              !lockedAssetIDs.contains(asset.id) else {
                            draggingLayerID = nil
                            reorderTargetLayerID = nil
                            layerDragTranslation = 0
                            layerDragHorizontalTranslation = 0
                            return
                        }

                        if abs(value.translation.width) > abs(value.translation.height) {
                            let currentStart = layerStartFrames[asset.id] ?? 0
                            let delta = layout.frameDelta(
                                forTranslation: value.translation.width,
                                frameRate: frameRate
                            )
                            let target = max(currentStart + delta, 0)
                            if target != currentStart {
                                onMoveClip(asset.id, target, true)
                                emitTimelineHaptic(.medium)
                            }
                        } else if let targetID = reorderTargetID(for: asset, translationY: value.translation.height),
                                  abs(value.translation.height) > rowHeight * 0.35 {
                            onReorderLayer(asset.id, targetID)
                            emitTimelineHaptic(.medium)
                        }

                        if draggingLayerID == asset.id { onCommitEditTransaction() }
                        _ = interactionController.commit(.trackReorder)
                        draggingLayerID = nil
                        reorderTargetLayerID = nil
                        layerDragTranslation = 0
                        layerDragHorizontalTranslation = 0
                    }
            )
            .accessibilityLabel("Move \(asset.originalName)")
            .accessibilityValue("Track position \((orderedMedia.firstIndex(where: { $0.id == asset.id }) ?? 0) + 1)")
            .accessibilityHint("Drag left or right to move the layer in time, or up and down to reorder it")
            .accessibilityAdjustableAction { direction in
                let translation = direction == .increment ? rowHeight : -rowHeight
                guard let targetID = reorderTargetID(for: asset, translationY: translation) else { return }
                onReorderLayer(asset.id, targetID)
                emitTimelineHaptic(.medium)
            }
    }

    private func trimHandle(
        clip: TimelineClip,
        edge: TimelineTrimEdge,
        layout: TimelineCoordinateSpace
    ) -> some View {
        Capsule()
            .fill(selectedClipID == clip.id ? FlowTheme.accent : Color.white.opacity(0.96))
            .frame(width: 4, height: 29)
            .overlay {
                Capsule().stroke(Color.black.opacity(0.24), lineWidth: 0.6)
            }
            .overlay {
                Capsule()
                    .fill(Color.black.opacity(0.26))
                    .frame(width: 1, height: 10)
            }
            .frame(width: 26, height: 44)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(edge == .leading ? "Trim clip start" : "Trim clip end")
            .accessibilityHint("Drag to change the clip boundary one frame at a time")
            .accessibilityIdentifier("editor.timeline.trim.\(edge == .leading ? "leading" : "trailing").\(clip.id.uuidString)")
            .highPriorityGesture(
                DragGesture(minimumDistance: 2)
                    .updating($isTrimGestureActive) { _, state, _ in state = true }
                    .onChanged { value in
                        guard !lockedAssetIDs.contains(clip.mediaID) else {
                            if draggingTrimClipID == clip.id && draggingTrimEdge == edge {
                                if let original = editViewportTransaction.cancel() { viewport = original }
                                onCancelEditTransaction()
                            }
                            _ = interactionController.cancel(.trim)
                            draggingTrimClipID = nil
                            draggingTrimEdge = nil
                            trimDragStartFrame = nil
                            trimDragStartX = nil
                            trimDragGrabOffsetFrames = nil
                            trimTranslation = 0
                            activeSnapFrame = nil
                            return
                        }
                        if draggingTrimClipID != clip.id || draggingTrimEdge != edge {
                            guard interactionController.begin(.trim) else { return }
                            _ = editViewportTransaction.begin(with: viewport)
                            onBeginEditTransaction()
                            lastFrameBoundaryHaptic = nil
                            draggingTrimClipID = clip.id
                            draggingTrimEdge = edge
                            let edgeFrame = edge == .leading ? clip.startFrame : clip.endFrame
                            let edgeX = layout.x(forFrame: edgeFrame, frameRate: frameRate)
                            let handleOriginX = edge == .leading ? edgeX : edgeX - 26
                            let pointerStartX = handleOriginX + value.startLocation.x
                            let pointerStartFrame = TimelineTimebase.frame(
                                for: layout.seconds(forLaneX: pointerStartX),
                                frameRate: frameRate
                            )
                            trimDragStartFrame = edgeFrame
                            trimDragStartX = pointerStartX
                            trimDragGrabOffsetFrames = edgeFrame - pointerStartFrame
                        }
                        guard interactionController.owner == .trim,
                              let startX = trimDragStartX,
                              let grabOffset = trimDragGrabOffsetFrames else { return }
                        let pointerX = startX + value.translation.width
                        viewport.autoScroll(pointerX: Double(pointerX), duration: duration)
                        editViewportTransaction.updatePreview(viewport)
                        let currentLayout = TimelineCoordinateSpace(
                            viewport: viewport,
                            laneWidth: layout.laneWidth,
                            frameRate: frameRate
                        )
                        let pointerFrame = TimelineTimebase.frame(
                            for: currentLayout.seconds(forLaneX: pointerX),
                            frameRate: frameRate
                        )
                        let proposedFrame = pointerFrame + grabOffset
                        emitFrameBoundaryHaptic(proposedFrame, frameRate: frameRate)
                        let snapCandidate = snapCandidateFrame(proposedFrame, excluding: clip.id, frameRate: frameRate)
                        switch edge {
                        case .leading:
                            setActiveSnapFrame(snapCandidate.flatMap {
                                $0 >= clip.minimumStartFrame && $0 < clip.endFrame ? $0 : nil
                            })
                        case .trailing:
                            setActiveSnapFrame(snapCandidate.flatMap {
                                $0 > clip.startFrame && $0 <= clip.maximumEndFrame ? $0 : nil
                            })
                        }
                        trimTranslation = value.translation.width
                    }
                    .onEnded { value in
                        guard interactionController.owner == .trim,
                              draggingTrimClipID == clip.id,
                              draggingTrimEdge == edge else {
                            if draggingTrimClipID == clip.id && draggingTrimEdge == edge {
                                _ = interactionController.cancel(.trim)
                                if let original = editViewportTransaction.cancel() { viewport = original }
                                onCancelEditTransaction()
                                draggingTrimClipID = nil
                                draggingTrimEdge = nil
                                trimDragStartFrame = nil
                                trimDragStartX = nil
                                trimDragGrabOffsetFrames = nil
                                trimTranslation = 0
                                activeSnapFrame = nil
                                lastFrameBoundaryHaptic = nil
                            }
                            return
                        }
                        guard !lockedAssetIDs.contains(clip.mediaID) else {
                            _ = interactionController.cancel(.trim)
                            if let original = editViewportTransaction.cancel() { viewport = original }
                            onCancelEditTransaction()
                            draggingTrimClipID = nil
                            draggingTrimEdge = nil
                            trimDragStartFrame = nil
                            trimDragStartX = nil
                            trimDragGrabOffsetFrames = nil
                            trimTranslation = 0
                            activeSnapFrame = nil
                            return
                        }
                        guard let startFrame = trimDragStartFrame,
                              let startX = trimDragStartX,
                              let grabOffset = trimDragGrabOffsetFrames else {
                            onCancelEditTransaction()
                            _ = interactionController.cancel(.trim)
                            if let original = editViewportTransaction.cancel() { viewport = original }
                            draggingTrimClipID = nil
                            draggingTrimEdge = nil
                            trimDragStartFrame = nil
                            trimDragStartX = nil
                            trimDragGrabOffsetFrames = nil
                            trimTranslation = 0
                            activeSnapFrame = nil
                            return
                        }
                        let pointerX = startX + value.translation.width
                        viewport.autoScroll(pointerX: Double(pointerX), duration: duration)
                        editViewportTransaction.updatePreview(viewport)
                        let currentLayout = TimelineCoordinateSpace(
                            viewport: viewport,
                            laneWidth: layout.laneWidth,
                            frameRate: frameRate
                        )
                        let pointerFrame = TimelineTimebase.frame(
                            for: currentLayout.seconds(forLaneX: pointerX),
                            frameRate: frameRate
                        )
                        let proposedFrame = pointerFrame + grabOffset
                        let snapped = snappedFrame(proposedFrame, excluding: clip.id, frameRate: frameRate)
                        let target: Int
                        switch edge {
                        case .leading:
                            target = min(max(snapped, clip.minimumStartFrame), max(clip.endFrame - 1, 0))
                        case .trailing:
                            target = min(max(snapped, startFrame + 1), clip.maximumEndFrame)
                        }
                        onTrimClip(clip.id, edge, target, true)
                        onCommitEditTransaction()
                        _ = interactionController.commit(.trim)
                        _ = editViewportTransaction.commit()
                        emitTimelineHaptic(.medium)
                        draggingTrimClipID = nil
                        draggingTrimEdge = nil
                        trimDragStartFrame = nil
                        trimDragStartX = nil
                        trimDragGrabOffsetFrames = nil
                        trimTranslation = 0
                        activeSnapFrame = nil
                        lastFrameBoundaryHaptic = nil
                    }
            )
            .accessibilityLabel(edge == .leading ? "Trim clip start" : "Trim clip end")
            .accessibilityValue("Frame \(edge == .leading ? clip.startFrame : clip.endFrame)")
            .accessibilityHint("Adjust to trim one frame at a time")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 1 : -1
                let target: Int
                switch edge {
                case .leading:
                    target = min(
                        max(TimelineEngine.destinationFrame(startFrame: clip.startFrame, offset: delta), clip.minimumStartFrame),
                        max(clip.endFrame - 1, 0)
                    )
                case .trailing:
                    target = min(
                        max(
                            TimelineEngine.destinationFrame(startFrame: clip.endFrame, offset: delta),
                            TimelineEngine.destinationFrame(startFrame: clip.startFrame, offset: 1)
                        ),
                        clip.maximumEndFrame
                    )
                }
                onTrimClip(clip.id, edge, target, true)
                emitTimelineHaptic(.medium)
            }
    }

    private func selectTimelineKeyframe(_ keyframe: TimelineKeyframe, layerID: UUID, forceAdd: Bool = false) {
        if selectedKeyframeProperty != keyframe.property || selectedKeyframeLayerID != layerID {
            selectedKeyframeIDs.removeAll()
        }
        selectedKeyframeLayerID = layerID
        selectedKeyframeProperty = keyframe.property
        if forceAdd {
            selectedKeyframeIDs.insert(keyframe.id)
        } else if isKeyframeMultiSelectEnabled {
            if selectedKeyframeIDs.contains(keyframe.id) {
                selectedKeyframeIDs.remove(keyframe.id)
            } else {
                selectedKeyframeIDs.insert(keyframe.id)
            }
        } else {
            selectedKeyframeIDs = [keyframe.id]
        }
        selectedAssetID = layerID
        selectedAssetIDs = [layerID]
        isSelectionMode = false
    }

    private func updateKeyframeDrag(
        _ keyframe: TimelineKeyframe,
        layerID: UUID,
        rowKeyframes: [TimelineKeyframe],
        translation: CGFloat,
        layout: TimelineCoordinateSpace,
        frameRate: Int
    ) {
        guard !lockedAssetIDs.contains(layerID) else { return }
        if draggingKeyframeID != keyframe.id || keyframeDragLayerID != layerID {
            guard interactionController.begin(.keyframeMove) else { return }
            onBeginEditTransaction()
            if selectedKeyframeProperty != keyframe.property || selectedKeyframeLayerID != layerID {
                selectedKeyframeIDs.removeAll()
                selectedKeyframeProperty = keyframe.property
                selectedKeyframeLayerID = layerID
            }
            if !selectedKeyframeIDs.contains(keyframe.id) {
                if isKeyframeMultiSelectEnabled {
                    selectedKeyframeIDs.insert(keyframe.id)
                } else {
                    selectedKeyframeIDs = [keyframe.id]
                }
            }
            keyframeDragLayerID = layerID
            keyframeDragBaseline = rowKeyframes
            keyframeDragIDs = Set(rowKeyframes.filter {
                selectedKeyframeIDs.contains($0.id) && $0.property == keyframe.property
            }.map(\.id))
            draggingKeyframeID = keyframe.id
        }
        guard interactionController.owner == .keyframeMove,
              let baseline = keyframeDragBaseline.first(where: { $0.id == keyframe.id }) else { return }

        let rawDelta = layout.frameDelta(forTranslation: translation, frameRate: frameRate)
        let proposedLocalFrame = TimelineEngine.destinationFrame(startFrame: baseline.frame, offset: rawDelta)
        let layerStart = layerStartFrames[layerID] ?? 0
        let proposedCompositionFrame = TimelineKeyframeEditing.compositionFrame(
            localFrame: proposedLocalFrame,
            layerStartFrame: layerStart
        )
        let occupiedFrames = Set(rowKeyframes.filter {
            $0.property == keyframe.property && !keyframeDragIDs.contains($0.id)
        }.map {
            TimelineKeyframeEditing.compositionFrame(localFrame: $0.frame, layerStartFrame: layerStart)
        })
        let candidates = keyframeSnapCandidates(excluding: keyframeDragIDs, frameRate: frameRate)
            .filter { !occupiedFrames.contains($0) }
        let snappedCompositionFrame = TimelineEngine.nearestSnapCandidateFrame(
            proposedCompositionFrame,
            candidates: candidates,
            tolerance: snapToleranceFrames(frameRate: frameRate)
        )
        let requestedDelta: Int
        if let snappedCompositionFrame {
            let snappedLocalFrame = TimelineKeyframeEditing.localFrame(
                compositionFrame: snappedCompositionFrame,
                layerStartFrame: layerStart
            )
            requestedDelta = snappedLocalFrame - baseline.frame
        } else {
            requestedDelta = rawDelta
        }
        keyframeDragDelta = TimelineKeyframeEditing.resolvedFrameDelta(
            keyframeDragBaseline,
            ids: keyframeDragIDs,
            requestedDelta: requestedDelta
        )
        let actualLocalFrame = TimelineEngine.destinationFrame(startFrame: baseline.frame, offset: keyframeDragDelta)
        let actualCompositionFrame = TimelineKeyframeEditing.compositionFrame(
            localFrame: actualLocalFrame,
            layerStartFrame: layerStart
        )
        setActiveSnapFrame(
            snappedCompositionFrame == actualCompositionFrame ? snappedCompositionFrame : nil
        )
    }

    private func finishKeyframeDrag(
        _ keyframe: TimelineKeyframe,
        layerID: UUID,
        rowKeyframes: [TimelineKeyframe],
        translation: CGFloat,
        layout: TimelineCoordinateSpace,
        frameRate: Int
    ) {
        guard interactionController.owner == .keyframeMove,
              draggingKeyframeID == keyframe.id,
              keyframeDragLayerID == layerID else {
            if draggingKeyframeID == keyframe.id { onCommitEditTransaction() }
            resetKeyframeDrag(cancel: false)
            return
        }
        updateKeyframeDrag(
            keyframe,
            layerID: layerID,
            rowKeyframes: rowKeyframes,
            translation: translation,
            layout: layout,
            frameRate: frameRate
        )
        let updated = TimelineKeyframeEditing.moving(
            keyframeDragBaseline,
            ids: keyframeDragIDs,
            by: keyframeDragDelta
        )
        onEditLayerKeyframes(layerID, updated)
        onCommitEditTransaction()
        _ = interactionController.commit(.keyframeMove)
        resetKeyframeDrag(cancel: false)
    }

    private func resetKeyframeDrag(cancel: Bool) {
        if cancel {
            _ = interactionController.cancel(.keyframeMove)
            if draggingKeyframeID != nil { onCancelEditTransaction() }
        }
        draggingKeyframeID = nil
        keyframeDragLayerID = nil
        keyframeDragBaseline.removeAll()
        keyframeDragIDs.removeAll()
        keyframeDragDelta = 0
        setActiveSnapFrame(nil)
    }

    private func keyframeSnapCandidates(excluding ids: Set<UUID>, frameRate: Int) -> [Int] {
        var candidates: [Int] = []
        if clipSnappingEnabled {
            candidates += clips.flatMap { [$0.startFrame, $0.endFrame] }
            candidates += layerKeyframes.flatMap { layerID, frames in
                let layerStart = layerStartFrames[layerID] ?? 0
                return frames.filter { !ids.contains($0.id) }.map {
                    TimelineKeyframeEditing.compositionFrame(localFrame: $0.frame, layerStartFrame: layerStart)
                }
            }
        }
        if magneticTimelineEnabled {
            candidates += markers.map(\.frame)
            candidates.append(viewport.playheadFrame)
            candidates.append(0)
            candidates.append(max(TimelineTimebase.frame(for: duration, frameRate: frameRate), 0))
        }
        return Array(Set(candidates)).sorted()
    }

    private func pasteTimelineKeyframes(into layerID: UUID, rowKeyframes: [TimelineKeyframe], layerStartFrame: Int) {
        guard !copiedTimelineKeyframes.isEmpty, !lockedAssetIDs.contains(layerID) else { return }
        let origin = copiedTimelineKeyframes.map(\.frame).min() ?? 0
        let pasteFrame = TimelineKeyframeEditing.localFrame(
            compositionFrame: viewport.playheadFrame,
            layerStartFrame: layerStartFrame
        )
        let pasted = copiedTimelineKeyframes.map { source -> TimelineKeyframe in
            var copy = source
            copy.id = UUID()
            copy.frame = TimelineEngine.destinationFrame(startFrame: pasteFrame, offset: source.frame - origin)
            return copy
        }
        let pastedIDs = Set(pasted.map(\.id))
        let pastedFrames = Set(pasted.map { "\($0.property)|\($0.frame)" })
        let retained = rowKeyframes.filter { !pastedFrames.contains("\($0.property)|\($0.frame)") }
        let updated = TimelineKeyframeEditing.canonicalized(retained + pasted, preferring: pastedIDs)
        onEditLayerKeyframes(layerID, updated)
        selectedKeyframeProperty = pasted.first?.property ?? selectedKeyframeProperty
        selectedKeyframeIDs = pastedIDs
        isKeyframeMultiSelectEnabled = pasted.count > 1
    }

    private func deleteTimelineKeyframes(layerID: UUID, rowKeyframes: [TimelineKeyframe], fallbackID: UUID) {
        guard !lockedAssetIDs.contains(layerID) else { return }
        let ids = selectedKeyframeIDs.isEmpty ? Set([fallbackID]) : selectedKeyframeIDs
        let updated = rowKeyframes.filter { !ids.contains($0.id) }
        onEditLayerKeyframes(layerID, updated)
        selectedKeyframeIDs.subtract(ids)
    }

    private func snapCandidates(excluding clipID: UUID, frameRate: Int) -> [Int] {
        var candidates: [Int] = []
        if clipSnappingEnabled {
            candidates += clips
                .filter { $0.id != clipID }
                .flatMap { [$0.startFrame, $0.endFrame] }
        }
        if clipSnappingEnabled {
            candidates += layerKeyframes.map { layerID, frames in
                let layerStart = layerStartFrames[layerID] ?? 0
                return frames.map { TimelineKeyframeEditing.compositionFrame(localFrame: $0.frame, layerStartFrame: layerStart) }
            }.flatMap { $0 }
        }
        if magneticTimelineEnabled {
            candidates += markers.map(\.frame)
            candidates.append(TimelineTimebase.frame(for: playheadTime, frameRate: frameRate))
            candidates.append(0)
            candidates.append(max(TimelineTimebase.frame(for: duration, frameRate: frameRate), 0))
        }
        return Array(Set(candidates)).sorted()
    }

    private func snapToleranceFrames(frameRate: Int) -> Int {
        let pointsPerFrame = max(viewport.pointsPerSecond / Double(max(frameRate, 1)), 0.001)
        return max(Int((10.0 / pointsPerFrame).rounded(.down)), 0)
    }

    private func snapCandidateFrame(_ proposedFrame: Int, excluding clipID: UUID, frameRate: Int) -> Int? {
        TimelineEngine.nearestSnapCandidateFrame(
            proposedFrame,
            candidates: snapCandidates(excluding: clipID, frameRate: frameRate),
            tolerance: max(frameRate / 8, 1)
        )
    }

    private func snappedFrame(_ proposedFrame: Int, excluding clipID: UUID, frameRate: Int) -> Int {
        TimelineEngine.snappedFrame(
            proposedFrame,
            candidates: snapCandidates(excluding: clipID, frameRate: frameRate),
            tolerance: max(frameRate / 8, 1)
        )
    }

    private func snappedMarkerFrame(_ proposedFrame: Int, excluding markerID: UUID) -> Int {
        var candidates: [Int] = []
        if clipSnappingEnabled {
            candidates += clips.flatMap { [$0.startFrame, $0.endFrame] }
            candidates += layerKeyframes.flatMap { layerID, frames in
                let layerStart = layerStartFrames[layerID] ?? 0
                return frames.map {
                    TimelineKeyframeEditing.compositionFrame(localFrame: $0.frame, layerStartFrame: layerStart)
                }
            }
        }
        if magneticTimelineEnabled {
            candidates += markers.filter { $0.id != markerID }.map(\.frame)
            candidates.append(viewport.playheadFrame)
            candidates.append(0)
            candidates.append(max(TimelineTimebase.frame(for: duration, frameRate: frameRate), 0))
        }
        return TimelineEngine.snappedFrame(
            proposedFrame,
            candidates: Array(Set(candidates)).sorted(),
            tolerance: max(frameRate / 8, 1)
        )
    }

    private func selectLayer(_ id: UUID) {
        if selectedAssetID != id {
            selectedKeyframeLayerID = nil
            selectedKeyframeIDs.removeAll()
            selectedKeyframeProperty = ""
        }
        if isSelectionMode {
            if selectedAssetIDs.contains(id) {
                selectedAssetIDs.remove(id)
            } else {
                selectedAssetIDs.insert(id)
            }
            selectedAssetID = TimelineLayerSelection.primarySelection(
                layerIDs: orderedMedia.map(\.id),
                selectedIDs: selectedAssetIDs,
                preferredID: selectedAssetID == id ? nil : id
            )
        } else {
            let isCurrent = selectedAssetID == id
            selectedAssetID = isCurrent ? nil : id
            selectedAssetIDs = isCurrent ? [] : [id]
        }
    }

    private func keyframeTrackRow(layout: TimelineCoordinateSpace) -> some View {
        TimelineKeyframeLaneView(
            keyframes: keyframes,
            layerStartFrame: selectedAssetID.flatMap { layerStartFrames[$0] } ?? 0,
            frameRate: frameRate,
            layout: layout,
            isMultiSelectEnabled: $isKeyframeMultiSelectEnabled,
            selectedKeyframeIDs: $selectedKeyframeIDs,
            selectedKeyframeProperty: $selectedKeyframeProperty,
            onSeek: onSeek,
            onSelect: { keyframe in
                if let selectedAssetID {
                    selectTimelineKeyframe(keyframe, layerID: selectedAssetID)
                }
            }
        )
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "rectangle.stack").font(.system(size: 23, weight: .light)).foregroundStyle(FlowTheme.accent.opacity(0.7))
            Text("Your timeline is empty").font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
            Text("Import media to create your first layer").font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rulerTickInterval(for pointsPerSecond: CGFloat) -> Double {
        TimelineRulerMetrics.tickInterval(pointsPerSecond: Double(pointsPerSecond), frameRate: frameRate)
    }

    private func markerTint(_ value: String) -> Color {
        switch value.lowercased() {
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "blue": return .blue
        case "purple": return .purple
        case "red": return .red
        case "white": return .white
        default: return FlowTheme.accent
        }
    }

    private func rulerLabel(_ seconds: Double) -> String {
        if pointsPerSecond >= 100 {
            let frame = TimelineTimebase.frame(for: seconds, frameRate: frameRate)
            return TimelineTimebase.timecode(for: frame, frameRate: frameRate)
        }
        let wholeSeconds = max(Int(seconds.rounded()), 0)
        return String(format: "%02d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }

    private func emitFrameBoundaryHaptic(_ frame: Int, frameRate: Int) {
        let fps = TimelineTimebase.normalizedFrameRate(frameRate)
        guard frame >= 0, frame % fps == 0, frame != lastFrameBoundaryHaptic else { return }
        lastFrameBoundaryHaptic = frame
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    private func setActiveSnapFrame(_ frame: Int?) {
        if frame != activeSnapFrame, frame != nil {
            emitTimelineHaptic(.light)
        }
        activeSnapFrame = frame
    }

    private func emitTimelineHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    private func frameAlignedTime(_ seconds: Double) -> Double {
        let frame = TimelineTimebase.frame(for: seconds, frameRate: frameRate)
        return TimelineTimebase.seconds(for: max(frame, 0), frameRate: frameRate)
    }

    private func color(for name: String) -> Color {
        switch name {
        case "Blue": return .blue
        case "Purple": return .purple
        case "Orange": return .orange
        case "Red": return .red
        case "Yellow": return .yellow
        case "Grey": return .gray
        default: return FlowTheme.accent
        }
    }

    private func icon(for kind: MediaKind) -> String {
        switch kind {
        case .video: return "video.fill"
        case .image: return "photo.fill"
        case .audio: return "waveform"
        case .unknown: return "doc.fill"
        case .precomposition: return "square.stack.3d.up.fill"
        case .shape: return "shapes"
        case .text: return "textformat"
        case .null: return "scope"
        case .adjustment: return "slider.horizontal.3"
        case .group: return "square.stack.3d.up"
        case .camera: return "camera"
        }
    }
}

private struct TimelinePinchZoomModifier: ViewModifier {
    @Binding var viewport: TimelineViewportModel
    @Binding var interactionController: TimelineInteractionController
    let leadingInset: Double
    let trailingInset: Double
    let isPlaybackActive: Bool
    let frameRate: Int
    let duration: Double
    @State private var lastMagnification: CGFloat?
    @State private var pinchViewportSnapshot: TimelineViewportModel?
    @GestureState private var isMagnifying = false

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content
                .background {
                    TimelineTwoFingerPanRecognizer(
                        viewport: $viewport,
                        interactionController: $interactionController,
                        duration: duration
                    )
                    .allowsHitTesting(false)
                }
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($isMagnifying) { _, state, _ in state = true }
                        .onChanged { value in
                            if interactionController.owner == nil {
                                guard interactionController.begin(.pinchZoom) else { return }
                                pinchViewportSnapshot = viewport
                            }
                            guard interactionController.owner == .pinchZoom else { return }
                            let previous = lastMagnification ?? 1
                            let magnification = max(value.magnification, 0.01)
                            let panelWidth = viewport.laneWidth + leadingInset + trailingInset
                            let keepPlayheadCentered = isPlaybackActive && viewport.followMode == .centered
                            let anchorX = keepPlayheadCentered
                                ? viewport.laneWidth / 2
                                : Double(value.startAnchor.x) * panelWidth - leadingInset
                            viewport.zoom(by: Double(magnification / max(previous, 0.01)), anchorX: anchorX, duration: duration)
                            if keepPlayheadCentered {
                                viewport.setFollowMode(.centered, frameRate: frameRate)
                            }
                            lastMagnification = magnification
                        }
                        .onEnded { _ in
                            _ = interactionController.commit(.pinchZoom)
                            pinchViewportSnapshot = nil
                            lastMagnification = nil
                        }
                )
                .onChange(of: isMagnifying) { active in
                    guard !active, let snapshot = pinchViewportSnapshot else { return }
                    viewport = snapshot
                    pinchViewportSnapshot = nil
                    lastMagnification = nil
                    _ = interactionController.cancel(.pinchZoom)
                }
        } else {
            content.background {
                TimelinePinchZoomRecognizer(
                    viewport: $viewport,
                    interactionController: $interactionController,
                    leadingInset: leadingInset,
                    duration: duration
                )
                .allowsHitTesting(false)
            }
        }
    }
}

private struct TimelinePinchZoomRecognizer: UIViewRepresentable {
    @Binding var viewport: TimelineViewportModel
    @Binding var interactionController: TimelineInteractionController
    let leadingInset: Double
    let duration: Double

    func makeCoordinator() -> Coordinator {
        Coordinator(viewport: $viewport, interactionController: $interactionController, leadingInset: leadingInset, duration: duration)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.surfaceView = view
        DispatchQueue.main.async {
            context.coordinator.attachRecognizer()
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.viewport = $viewport
        context.coordinator.interactionController = $interactionController
        context.coordinator.leadingInset = leadingInset
        context.coordinator.duration = duration
        context.coordinator.surfaceView = uiView
        context.coordinator.attachRecognizer()
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detachRecognizer()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var viewport: Binding<TimelineViewportModel>
        var interactionController: Binding<TimelineInteractionController>
        var leadingInset: Double
        var duration: Double
        weak var surfaceView: UIView?
        weak var recognizerHost: UIView?
        private var pinchRecognizer: UIPinchGestureRecognizer?
        private var previousScale: CGFloat = 1
        private var viewportSnapshot: TimelineViewportModel?
        private var acquiredGesture = false

        init(
            viewport: Binding<TimelineViewportModel>,
            interactionController: Binding<TimelineInteractionController>,
            leadingInset: Double,
            duration: Double
        ) {
            self.viewport = viewport
            self.interactionController = interactionController
            self.leadingInset = leadingInset
            self.duration = duration
        }

        func attachRecognizer() {
            guard let surfaceView, let host = surfaceView.superview else { return }
            guard recognizerHost !== host else { return }
            detachRecognizer()

            let recognizer = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            host.addGestureRecognizer(recognizer)
            pinchRecognizer = recognizer
            recognizerHost = host
        }

        func detachRecognizer() {
            cancelActivePinch()
            if let pinchRecognizer {
                recognizerHost?.removeGestureRecognizer(pinchRecognizer)
            }
            pinchRecognizer = nil
            recognizerHost = nil
            previousScale = 1
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard let surfaceView else { return false }
            return surfaceView.bounds.contains(touch.location(in: surfaceView))
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                previousScale = 1
                acquiredGesture = interactionController.wrappedValue.begin(.pinchZoom)
                if acquiredGesture {
                    viewportSnapshot = viewport.wrappedValue
                }
            case .changed:
                guard acquiredGesture,
                      interactionController.wrappedValue.owner == .pinchZoom,
                      factorIsValid(recognizer.scale),
                      let surfaceView else { return }
                let currentScale = max(recognizer.scale, 0.01)
                let factor = currentScale / max(previousScale, 0.01)
                previousScale = currentScale
                let location = recognizer.location(in: surfaceView)
                viewport.wrappedValue.zoom(by: Double(factor), anchorX: Double(location.x) - leadingInset, duration: duration)
            case .ended:
                if acquiredGesture {
                    _ = interactionController.wrappedValue.commit(.pinchZoom)
                    viewportSnapshot = nil
                }
                acquiredGesture = false
                previousScale = 1
            case .cancelled, .failed:
                cancelActivePinch()
            default:
                break
            }
        }

        private func factorIsValid(_ scale: CGFloat) -> Bool {
            scale.isFinite && scale > 0
        }

        private func cancelActivePinch() {
            guard acquiredGesture else { return }
            if let viewportSnapshot {
                viewport.wrappedValue = viewportSnapshot
            }
            _ = interactionController.wrappedValue.cancel(.pinchZoom)
            viewportSnapshot = nil
            acquiredGesture = false
            previousScale = 1
        }
    }
}

private struct TimelineTwoFingerPanRecognizer: UIViewRepresentable {
    @Binding var viewport: TimelineViewportModel
    @Binding var interactionController: TimelineInteractionController
    let duration: Double

    func makeCoordinator() -> Coordinator {
        Coordinator(viewport: $viewport, interactionController: $interactionController, duration: duration)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.surfaceView = view
        DispatchQueue.main.async { context.coordinator.attachRecognizer() }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.viewport = $viewport
        context.coordinator.interactionController = $interactionController
        context.coordinator.duration = duration
        context.coordinator.surfaceView = uiView
        context.coordinator.attachRecognizer()
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detachRecognizer()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var viewport: Binding<TimelineViewportModel>
        var interactionController: Binding<TimelineInteractionController>
        var duration: Double
        weak var surfaceView: UIView?
        weak var recognizerHost: UIView?
        private var panRecognizer: UIPanGestureRecognizer?
        private var previousTranslation: CGFloat = 0
        private var snapshot: TimelineViewportModel?
        private var ownsGesture = false

        init(viewport: Binding<TimelineViewportModel>, interactionController: Binding<TimelineInteractionController>, duration: Double) {
            self.viewport = viewport
            self.interactionController = interactionController
            self.duration = duration
        }

        func attachRecognizer() {
            guard let surfaceView, let host = surfaceView.superview else { return }
            guard recognizerHost !== host else { return }
            detachRecognizer()
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            recognizer.minimumNumberOfTouches = 2
            recognizer.maximumNumberOfTouches = 2
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            host.addGestureRecognizer(recognizer)
            panRecognizer = recognizer
            recognizerHost = host
        }

        func detachRecognizer() {
            cancelGesture()
            if let panRecognizer { recognizerHost?.removeGestureRecognizer(panRecognizer) }
            panRecognizer = nil
            recognizerHost = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let surfaceView else { return false }
            return surfaceView.bounds.contains(touch.location(in: surfaceView))
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                previousTranslation = 0
                ownsGesture = interactionController.wrappedValue.begin(.twoFingerPan)
                if ownsGesture { snapshot = viewport.wrappedValue }
            case .changed:
                guard ownsGesture,
                      interactionController.wrappedValue.owner == .twoFingerPan else { return }
                let translation = recognizer.translation(in: recognizer.view).x
                let delta = translation - previousTranslation
                previousTranslation = translation
                viewport.wrappedValue.pan(horizontalPoints: Double(delta), duration: duration)
            case .ended:
                if ownsGesture { _ = interactionController.wrappedValue.commit(.twoFingerPan) }
                clearGesture()
            case .cancelled, .failed:
                cancelGesture()
            default:
                break
            }
        }

        private func cancelGesture() {
            guard ownsGesture else { return }
            if let snapshot { viewport.wrappedValue = snapshot }
            _ = interactionController.wrappedValue.cancel(.twoFingerPan)
            clearGesture()
        }

        private func clearGesture() {
            snapshot = nil
            ownsGesture = false
            previousTranslation = 0
        }
    }
}
