import SwiftUI

private func isSpatialTimelineProperty(_ property: String) -> Bool {
    TimelineGraphEngine.isSpatialProperty(property)
}

private enum TimelineGraphMode: String, CaseIterable, Identifiable {
    case value
    case speed
    case curve
    var id: String { rawValue }
    var title: String {
        switch self {
        case .value: return "Value"
        case .speed: return "Speed"
        case .curve: return "Easing"
        }
    }
}

struct TimelineGraphEditorPanel: View {
    private enum HandleKind {
        case incoming
        case outgoing
    }

    private let onApply: ([TimelineKeyframe]) -> Void
    private let onPreviewChange: ([TimelineKeyframe]) -> Void
    private let onSelectionChange: (String, Set<UUID>) -> Void
    private let onClose: (() -> Void)?
    private let onHistoryTransactionChanged: (Bool) -> Void
    private let onSeekFrame: ((Int) -> Void)?
    private let currentFrame: Int
    private let frameRate: Int
    private let compositionDurationFrames: Int
    private let initialKeyframes: [TimelineKeyframe]
    private let layerStartFrame: Int
    @Binding private var viewport: TimelineViewportModel
    private var currentGraphFrame: Int {
        viewport.isConfigured ? TimelineKeyframeEditing.localFrame(compositionFrame: viewport.playheadFrame, layerStartFrame: layerStartFrame) : currentFrame
    }
    @Environment(\.dismiss) private var dismiss
    @State private var keyframes: [TimelineKeyframe]
    @State private var selectedProperty: String
    @State private var selectedDimension = 0
    @State private var graphMode: TimelineGraphMode = .value
    @State private var allowCurveOvershoot = false
    @State private var showingVelocityEditor = false
    @State private var selectedKeyframeID: UUID?
    @State private var selectedKeyframeIDs: Set<UUID> = []
    @State private var gestureArbiter = TimelineInteractionController()
    @State private var keyframeGestureSnapshot: [TimelineKeyframe]?
    @State private var viewportGestureSnapshot: TimelineViewportModel?
    @State private var selectedKeyframeIDBeforeDrag: UUID?
    @State private var selectedKeyframeIDsBeforeDrag: Set<UUID> = []
    @GestureState private var isKeyframeGestureActive = false
    @State private var isMultiSelectEnabled = false
    @State private var keyframeDragBaselines: [UUID: TimelineKeyframe] = [:]
    @State private var keyframeDragAnchorID: UUID?
    @State private var copiedCurve: TimelineKeyframe?
    @State private var copiedKeyframe: TimelineKeyframe?
    @State private var copiedKeyframes: [TimelineKeyframe] = []

    init(
        keyframes: [TimelineKeyframe],
        currentFrame: Int = 0,
        frameRate: Int = 30,
        compositionDurationFrames: Int = 0,
        initialProperty: String? = nil,
        initialSelectedKeyframeIDs: Set<UUID> = [],
        layerStartFrame: Int = 0,
        viewport: Binding<TimelineViewportModel>,
        onSeekFrame: ((Int) -> Void)? = nil,
        onPreviewChange: @escaping ([TimelineKeyframe]) -> Void = { _ in },
        onSelectionChange: @escaping (String, Set<UUID>) -> Void = { _, _ in },
        onClose: (() -> Void)? = nil,
        onHistoryTransactionChanged: @escaping (Bool) -> Void = { _ in },
        onApply: @escaping ([TimelineKeyframe]) -> Void
    ) {
        self.onApply = onApply
        self.onPreviewChange = onPreviewChange
        self.onSelectionChange = onSelectionChange
        self.onClose = onClose
        self.onHistoryTransactionChanged = onHistoryTransactionChanged
        self.onSeekFrame = onSeekFrame
        self.currentFrame = max(currentFrame, 0)
        self.frameRate = min(max(frameRate, 1), 240)
        self.compositionDurationFrames = max(compositionDurationFrames, 0)
        let sortedKeyframes = keyframes.sorted {
            if $0.frame != $1.frame { return $0.frame < $1.frame }
            if $0.property != $1.property { return $0.property < $1.property }
            return $0.id.uuidString < $1.id.uuidString
        }
        let resolvedProperty = initialProperty.flatMap { requested in
            sortedKeyframes.contains(where: { $0.property == requested }) ? requested : nil
        } ?? (sortedKeyframes.first?.property ?? "")
        let selectedTrackKeyframe = sortedKeyframes.first { $0.property == resolvedProperty }
        let initialSelection = sortedKeyframes.filter {
            $0.property == resolvedProperty && initialSelectedKeyframeIDs.contains($0.id)
        }.map(\.id)
        let firstID = initialSelection.first ?? selectedTrackKeyframe?.id
        self.initialKeyframes = sortedKeyframes
        self.layerStartFrame = max(layerStartFrame, 0)
        self._viewport = viewport
        _keyframes = State(initialValue: sortedKeyframes)
        _selectedProperty = State(initialValue: resolvedProperty)
        _graphMode = State(initialValue: isSpatialTimelineProperty(resolvedProperty) ? .speed : .value)
        _selectedKeyframeID = State(initialValue: firstID)
        _selectedKeyframeIDs = State(initialValue: initialSelection.isEmpty ? (firstID.map { Set([$0]) } ?? []) : Set(initialSelection))
    }

    private var propertyNames: [String] {
        Array(Set(keyframes.map(\.property)).union(selectedProperty.isEmpty ? [] : [selectedProperty])).sorted()
    }

    private var propertyKeyframes: [TimelineKeyframe] {
        TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == selectedProperty })
    }

    private var dimensionCount: Int {
        max(propertyKeyframes.map { $0.values.count }.max() ?? 1, 1)
    }

    private var graphTabBinding: Binding<String> {
        Binding(
            get: { graphMode.rawValue },
            set: { graphMode = TimelineGraphMode(rawValue: $0) ?? .value }
        )
    }

    private var panelReadouts: [FlowPropertyPanelReadout] {
        let selected = selectedKeyframe
        let value = selected?.values.indices.contains(selectedDimension) == true
            ? selected?.values[selectedDimension].formatted(.number.precision(.fractionLength(0...2))) ?? "—"
            : "—"
        return [
            FlowPropertyPanelReadout(id: "frame", title: "Frame", value: selected.map { String($0.frame) } ?? "—"),
            FlowPropertyPanelReadout(id: "value", title: "Value", value: value)
        ]
    }

    private var panelActions: [FlowPropertyPanelAction] {
        [
            FlowPropertyPanelAction(id: "previous", title: "Previous", symbol: "chevron.left",
                isEnabled: !propertyKeyframes.isEmpty, action: { selectNeighbor(-1) }),
            FlowPropertyPanelAction(id: "next", title: "Next", symbol: "chevron.right",
                isEnabled: !propertyKeyframes.isEmpty, action: { selectNeighbor(1) }),
            FlowPropertyPanelAction(id: "add", title: "Add Key", symbol: "plus",
                action: addKeyframeAtPlayhead),
            FlowPropertyPanelAction(id: "delete", title: "Delete", symbol: "trash",
                isEnabled: selectedKeyframeID != nil, action: deleteSelectedKeyframe)
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(FlowTheme.secondaryText.opacity(0.45))
                .frame(width: 38, height: 4)
                .padding(.top, 7)
                .padding(.bottom, 4)
            header
            Rectangle().fill(FlowTheme.separator).frame(height: 1)
            if propertyNames.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    graphUtilityRail
                    Rectangle().fill(FlowTheme.separator).frame(width: 0.7)
                    VStack(spacing: 0) {
                        HStack(spacing: 4) {
                            propertyToolbar.frame(maxWidth: .infinity)
                            graphToolbar
                        }
                        .padding(.trailing, 8)
                        graph
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .layoutPriority(1)
                        graphFooter
                    }
                }
            }
        }
        .background(FlowTheme.background.ignoresSafeArea())
        .onAppear { onSelectionChange(selectedProperty, selectedKeyframeIDs) }
        .onChange(of: keyframes, perform: onPreviewChange)
        .onChange(of: selectedProperty) { _ in
            selectedDimension = 0
            graphMode = isSpatialTimelineProperty(selectedProperty) ? .speed : .value
            selectedKeyframeID = propertyKeyframes.first?.id
            selectedKeyframeIDs = selectedKeyframeID.map { Set([$0]) } ?? []
            isMultiSelectEnabled = false
            finishKeyframeDrag()
            onSelectionChange(selectedProperty, selectedKeyframeIDs)
        }
        .onChange(of: selectedKeyframeIDs) { ids in
            onSelectionChange(selectedProperty, ids)
        }
        .onChange(of: isKeyframeGestureActive) { active in
            guard !active, keyframeGestureSnapshot != nil else { return }
            cancelKeyframeGesture()
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingVelocityEditor) {
            if let target = graphTargetKeyframe {
                TimelineKeyframeVelocityEditor(
                    keyframe: target,
                    dimension: selectedDimension,
                    incomingSpeed: temporalSpeed(for: target, incoming: true),
                    incomingInfluence: temporalInfluence(for: target, incoming: true),
                    outgoingSpeed: temporalSpeed(for: target, incoming: false),
                    outgoingInfluence: temporalInfluence(for: target, incoming: false)
                ) { incomingSpeed, incomingInfluence, outgoingSpeed, outgoingInfluence in
                    applyVelocityEditor(
                        to: target.id,
                        incomingSpeed: incomingSpeed,
                        incomingInfluence: incomingInfluence,
                        outgoingSpeed: outgoingSpeed,
                        outgoingInfluence: outgoingInfluence
                    )
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(graphMode == .curve ? "Easing curve" : "Graph Editor")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(selectedProperty.isEmpty ? "Animation curves" : propertyDisplayName(selectedProperty))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer()
            Button {
                onApply(keyframes)
                dismiss()
            } label: {
                Text("Done")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FlowTheme.background)
                    .padding(.horizontal, 18)
                    .frame(height: 32)
                    .background(FlowTheme.accent, in: Capsule())
            }
        }
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(FlowTheme.accent)
            Text("No animated properties")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
            Text("Enable keyframing on a property, then add at least two keys to shape its animation.")
                .font(.system(size: 12))
                .foregroundStyle(FlowTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var propertyToolbar: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(propertyNames, id: \.self) { property in
                    Button(propertyDisplayName(property)) { selectedProperty = property }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(FlowTheme.accent)
                    Text(propertyDisplayName(selectedProperty))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
            }
            if dimensionCount > 1 && !(isSpatialTimelineProperty(selectedProperty) && graphMode == .speed) {
                HStack(spacing: 3) {
                    ForEach(0..<dimensionCount, id: \.self) { index in
                        Button(dimensionName(index)) { selectedDimension = index }
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(selectedDimension == index ? FlowTheme.background : FlowTheme.secondaryText)
                            .frame(width: 30, height: 28)
                            .background(selectedDimension == index ? FlowTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(3)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
            }
            Spacer(minLength: 0)
            Text(graphTargetKeyframe.map { "F\(TimelineKeyframeEditing.compositionFrame(localFrame: $0.frame, layerStartFrame: layerStartFrame))" } ?? "—")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(FlowTheme.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func fitGraphToComposition() {
        let durationFrames = max(compositionDurationFrames, propertyKeyframes.last?.frame ?? 1)
        let duration = TimelineTimebase.seconds(for: durationFrames, frameRate: frameRate)
        viewport.fitComposition(duration: duration, laneWidth: viewport.laneWidth)
    }

    private var graphToolbar: some View {
        HStack(spacing: 5) {
            graphToolButton(
                "minus.magnifyingglass",
                action: { viewport.zoom(by: 1 / 1.25, anchorX: viewport.laneWidth / 2) },
                enabled: viewport.zoomScale > TimelineViewportModel.minimumZoomScale && graphMode != .curve
            )
            graphToolButton(
                "plus.magnifyingglass",
                action: { viewport.zoom(by: 1.25, anchorX: viewport.laneWidth / 2) },
                enabled: viewport.zoomScale < TimelineViewportModel.maximumZoomScale && graphMode != .curve
            )
            Button {
                fitGraphToComposition()
            } label: {
                Text("Fit to project")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .padding(.horizontal, 7)
                    .frame(height: 30)
            }
            .disabled(graphMode == .curve)
            .opacity(graphMode == .curve ? 0.4 : 1)
        }
        .padding(.vertical, 4)
    }

    private var graphUtilityRail: some View {
        VStack(spacing: 9) {
            Button { closePanel() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 31, height: 31)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            }
            .accessibilityLabel("Close Graph Editor")

            if graphMode != .curve {
                graphToolButton("diamond.fill", action: addKeyframeAtPlayhead, enabled: true)
                    .accessibilityLabel("Add keyframe at playhead")
                graphToolButton("chevron.up", action: { selectNeighbor(-1) }, enabled: !propertyKeyframes.isEmpty)
                    .accessibilityLabel("Select previous keyframe")
                graphToolButton("chevron.down", action: { selectNeighbor(1) }, enabled: !propertyKeyframes.isEmpty)
                    .accessibilityLabel("Select next keyframe")
                graphToolButton(
                    isMultiSelectEnabled ? "checkmark.circle.fill" : "square.on.square",
                    action: toggleMultiSelect,
                    enabled: !propertyKeyframes.isEmpty
                )
                .accessibilityLabel(isMultiSelectEnabled ? "Finish multi-select" : "Select multiple keyframes")
            }

            graphMoreMenu
            Spacer(minLength: 0)
        }
        .frame(width: 42)
        .padding(.top, 7)
        .padding(.bottom, 6)
        .background(FlowTheme.surface)
    }

    private var graphMoreMenu: some View {
        Menu {
            Button("Pan Earlier") { viewport.pan(horizontalPoints: viewport.laneWidth * 0.15) }
                .disabled(graphMode == .curve)
            Button("Pan Later") { viewport.pan(horizontalPoints: -viewport.laneWidth * 0.15) }
                .disabled(graphMode == .curve)
            if graphMode == .curve {
                Divider()
                Button(allowCurveOvershoot ? "Clamp Curve to 0–100%" : "Allow Overshoot") {
                    allowCurveOvershoot.toggle()
                }
            } else {
                Divider()
                Button(isMultiSelectEnabled ? "Finish Multi-Select" : "Select Multiple") { toggleMultiSelect() }
                Button("Select All Keyframes") { selectAllKeyframes() }
                    .disabled(propertyKeyframes.isEmpty)
                Divider()
                Button("Copy Selected Keyframes") { copySelectedKeyframes() }
                    .disabled(selectedKeyframeIDs.isEmpty)
                Button("Paste Selected at Playhead") { pasteSelectedKeyframesAtPlayhead() }
                    .disabled(copiedKeyframes.isEmpty)
                Divider()
                Button("Keyframe Velocity…") { showingVelocityEditor = true }
                    .disabled(graphTargetKeyframe == nil)
                Divider()
                Button("Copy Keyframe") { copiedKeyframe = selectedKeyframe }
                Button("Paste at Playhead") { pasteKeyframeAtPlayhead() }
                    .disabled(copiedKeyframe == nil)
                Button("Delete Selected Keyframes", role: .destructive) { deleteSelectedKeyframes() }
                    .disabled(selectedKeyframeIDs.isEmpty && selectedKeyframeID == nil)
            }
            Divider()
            Button("Copy Curve") { copiedCurve = graphMode == .curve ? selectedCurveSegment?.start : selectedKeyframe }
            Button("Paste Curve") { pasteCurve(toAll: false) }
            Button("Paste Curve to All") { pasteCurve(toAll: true) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(FlowTheme.primaryText)
                .frame(width: 31, height: 31)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
        }
        .accessibilityLabel("More Graph Editor actions")
    }

    private func graphModeButton(_ mode: TimelineGraphMode, symbol: String) -> some View {
        Button {
            graphMode = mode
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(mode.title)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(graphMode == mode ? FlowTheme.primaryText : FlowTheme.secondaryText)
            .padding(.horizontal, 10)
            .frame(height: 27)
            .background(graphMode == mode ? FlowTheme.background : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private func graphToolButton(_ symbol: String, action: @escaping () -> Void, enabled: Bool) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
        }
        .foregroundStyle(FlowTheme.primaryText)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private var graphFooter: some View {
        HStack(spacing: 12) {
            Button { cycleGraphMode(-1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .frame(width: 34, height: 36)
            }
            .accessibilityLabel("Previous graph mode")

            VStack(spacing: 2) {
                Text(graphMode == .curve ? "EASING CURVE" : graphMode.title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(FlowTheme.primaryText)
                Text(graphReadout)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            Button { cycleGraphMode(1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .frame(width: 34, height: 36)
            }
            .accessibilityLabel("Next graph mode")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(FlowTheme.surface)
    }

    private var graphReadout: String {
        guard let target = graphTargetKeyframe else { return "Select a keyframe" }
        let compositionFrame = TimelineKeyframeEditing.compositionFrame(
            localFrame: target.frame,
            layerStartFrame: layerStartFrame
        )
        switch graphMode {
        case .value:
            let value = target.values.indices.contains(selectedDimension) ? target.values[selectedDimension] : 0
            return "F\(compositionFrame)  ·  \(value.formatted(.number.precision(.fractionLength(0...2))))"
        case .speed:
            return "F\(compositionFrame)  ·  \(String(format: "%.3g", speedAtFrame(target.frame))) /s"
        case .curve:
            return curveBezierDescription
        }
    }

    private func cycleGraphMode(_ direction: Int) {
        let modes = TimelineGraphMode.allCases
        guard let index = modes.firstIndex(of: graphMode), !modes.isEmpty else { return }
        graphMode = modes[(index + direction + modes.count) % modes.count]
    }

    private func activePreset(for keyframe: TimelineKeyframe) -> TimelineEasingPreset {
        if keyframe.isHold { return .hold }
        if let preset = keyframe.easingPreset { return preset }
        switch keyframe.legacyInterpolation {
        case .some(.linear): return .linear
        case .some(.easeIn): return .easeIn
        case .some(.easeOut): return .easeOut
        case .some(.easeInOut): return .easeInOut
        case .some(.hold): return .hold
        case .none: return .custom
        }
    }

    private func isPresetSelected(_ preset: TimelineEasingPreset) -> Bool {
        guard let target = graphTargetKeyframe else { return false }
        return activePreset(for: target) == preset
    }

    private var curveBezierDescription: String {
        guard let segment = selectedCurveSegment else { return "Select two keyframes" }
        let preset = activePreset(for: segment.start)
        if preset != .custom { return preset.title }
        let span = Double(max(segment.end.frame - segment.start.frame, 1))
        let usesSpatialPath = isSpatialTimelineProperty(selectedProperty)
            && TimelineGraphEngine.usesSpatialPath(from: segment.start, to: segment.end)
        let bezier = usesSpatialPath
            ? TimelineGraphEngine.spatialProgressSegment(from: segment.start, to: segment.end)
            : TimelineGraphEngine.bezierSegment(from: segment.start, to: segment.end, dimension: selectedDimension, includeSpatialTangents: false)
        let startValue = segment.start.values.indices.contains(selectedDimension) ? segment.start.values[selectedDimension] : 0
        let endValue = segment.end.values.indices.contains(selectedDimension) ? segment.end.values[selectedDimension] : startValue
        let delta = endValue - startValue
        let x1 = (bezier.control1.time - Double(segment.start.frame)) / span
        let x2 = (bezier.control2.time - Double(segment.start.frame)) / span
        let y1 = usesSpatialPath
            ? bezier.control1.value
            : (abs(delta) > 0.0000001 ? (bezier.control1.value - startValue) / delta : 1.0 / 3.0)
        let y2 = usesSpatialPath
            ? bezier.control2.value
            : (abs(delta) > 0.0000001 ? (bezier.control2.value - startValue) / delta : 2.0 / 3.0)
        return String(format: "cubic-bezier(%.2f, %.2f, %.2f, %.2f)", x1, y1, x2, y2)
    }

    private func cycleCurvePreset(_ direction: Int) {
        let presets = TimelineEasingPreset.allCases
        guard !presets.isEmpty else { return }
        let current = graphTargetKeyframe.map { activePreset(for: $0) } ?? .custom
        let index = presets.firstIndex(of: current) ?? 0
        applyPreset(presets[(index + direction + presets.count) % presets.count])
    }

    private var curvePresetPanel: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.fixed(34)), GridItem(.fixed(34))], spacing: 10) {
                ForEach(TimelineEasingPreset.allCases) { preset in
                    Button { applyPreset(preset) } label: {
                        presetGlyph(preset)
                            .frame(width: 26, height: 22)
                            .frame(width: 34, height: 34)
                            .background(isPresetSelected(preset) ? FlowTheme.accent.opacity(0.18) : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isPresetSelected(preset) ? FlowTheme.accent : FlowTheme.separator, lineWidth: isPresetSelected(preset) ? 1.2 : 0.6)
                            }
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .accessibilityLabel(preset.title)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: 82)
        .padding(5)
        .background(FlowTheme.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, lineWidth: 0.7))
    }

    private func presetGlyph(_ preset: TimelineEasingPreset) -> some View {
        Canvas { context, size in
            var path = Path()
            for index in 0...32 {
                let t = Double(index) / 32
                let progress = TimelineGraphEngine.easingValue(preset, progress: t)
                let point = CGPoint(x: size.width * t, y: size.height * (1 - progress))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(FlowTheme.accent), lineWidth: 1.7)
        }
        .accessibilityHidden(true)
    }

    private func closePanel() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Property", selection: $selectedProperty) {
                ForEach(propertyNames, id: \.self) { property in
                    Text(propertyDisplayName(property)).tag(property)
                }
            }
            .pickerStyle(.menu)
            .tint(FlowTheme.accent)
            .frame(maxWidth: .infinity, alignment: .leading)

            if dimensionCount > 1 {
                Picker("Dimension", selection: $selectedDimension) {
                    ForEach(0..<dimensionCount, id: \.self) { index in
                        Text(dimensionName(index)).tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 140)
            }
        }
        .padding(.horizontal, 16)
    }

    private var graphActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
            Button { selectNeighbor(-1) } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(propertyKeyframes.isEmpty)
            Button { selectNeighbor(1) } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(propertyKeyframes.isEmpty)
            Button { addKeyframeAtPlayhead() } label: {
                Image(systemName: "plus")
            }
            Button { copiedKeyframe = selectedKeyframe } label: {
                Image(systemName: "doc.on.clipboard")
            }
            .disabled(selectedKeyframe == nil)
            Button { pasteKeyframeAtPlayhead() } label: {
                Image(systemName: "clipboard.badge.plus")
            }
            .disabled(copiedKeyframe == nil)
            Menu {
                ForEach(TimelineEasingPreset.allCases) { preset in
                    Button(preset.title) { applyPreset(preset) }
                }
            } label: {
                Label("Ease", systemImage: "waveform.path")
            }
            .disabled(selectedKeyframeID == nil)
            if isSpatialTimelineProperty(selectedProperty) {
                Menu {
                    ForEach(TimelineSpatialBezierMode.allCases) { mode in
                        Button(mode.title) { applySpatialMode(mode) }
                    }
                } label: {
                    Label("Spatial", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
            }
            Button {
                copiedCurve = selectedKeyframe
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .disabled(selectedKeyframe == nil)
            Button {
                pasteCurve(toAll: false)
            } label: {
                Image(systemName: "clipboard")
            }
            .disabled(copiedCurve == nil || selectedKeyframeID == nil)
            Button {
                pasteCurve(toAll: true)
            } label: {
                Image(systemName: "square.on.square")
            }
            .disabled(copiedCurve == nil || propertyKeyframes.isEmpty)
            if isSpatialTimelineProperty(selectedProperty) {
                Button { toggleRoving() } label: {
                    Image(systemName: selectedKeyframe?.isRoving == true ? "point.3.connected.trianglepath.dotted" : "point.3.filled.connected.trianglepath.dotted")
                }
                .disabled(selectedKeyframeID == nil)
            }
            Button(role: .destructive) {
                deleteSelectedKeyframe()
            } label: {
                Image(systemName: "trash")
            }
            .disabled(selectedKeyframeID == nil)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(FlowTheme.primaryText)
            .padding(.horizontal, 16)
        }
    }

    private var selectedKeyframe: TimelineKeyframe? {
        keyframes.first(where: { $0.id == selectedKeyframeID })
    }

    private var graphTargetKeyframe: TimelineKeyframe? {
        graphMode == .curve ? selectedCurveSegment?.start : selectedKeyframe
    }

    private func selectNeighbor(_ direction: Int) {
        let points = propertyKeyframes
        guard !points.isEmpty else { return }
        let currentIndex = points.firstIndex(where: { $0.id == selectedKeyframeID }) ?? 0
        let nextIndex = min(max(currentIndex + direction, 0), points.count - 1)
        let next = points[nextIndex]
        selectedKeyframeID = next.id
        if !isMultiSelectEnabled { selectedKeyframeIDs = [next.id] }
        onSeekFrame?(next.frame)
    }

    private func addKeyframeAtPlayhead() {
        let fallback = propertyKeyframes.first?.values ?? [0]
        let values = TimelineGraphEngine.evaluate(
            keyframes: keyframes,
            property: selectedProperty,
            at: currentGraphFrame,
            fallback: fallback
        )
        keyframes = TimelineGraphEngine.addKeyframe(
            keyframes,
            property: selectedProperty,
            frame: currentGraphFrame,
            values: values,
            interpolation: .easeInOut
        )
        selectedKeyframeID = propertyKeyframes.first(where: { $0.frame == currentGraphFrame })?.id
        selectedKeyframeIDs = selectedKeyframeID.map { Set([$0]) } ?? []
        isMultiSelectEnabled = false
    }

    private func pasteKeyframeAtPlayhead() {
        guard let copiedKeyframe else { return }
        let pasted = TimelineKeyframe(
            frame: currentGraphFrame,
            property: selectedProperty,
            values: copiedKeyframe.values,
            interpolation: copiedKeyframe.interpolation,
            easeInSpeed: copiedKeyframe.easeInSpeed,
            easeInInfluence: copiedKeyframe.easeInInfluence,
            easeOutSpeed: copiedKeyframe.easeOutSpeed,
            easeOutInfluence: copiedKeyframe.easeOutInfluence,
            isHold: copiedKeyframe.isHold,
            easingPreset: copiedKeyframe.easingPreset,
            isRoving: copiedKeyframe.isRoving == true,
            spatialInTangent: copiedKeyframe.spatialInTangent,
            spatialOutTangent: copiedKeyframe.spatialOutTangent,
            spatialBezierMode: copiedKeyframe.spatialBezierMode,
            temporalBezierMode: copiedKeyframe.temporalBezierMode,
            spatialEaseInSpeed: copiedKeyframe.spatialEaseInSpeed,
            spatialEaseInInfluence: copiedKeyframe.spatialEaseInInfluence,
            spatialEaseOutSpeed: copiedKeyframe.spatialEaseOutSpeed,
            spatialEaseOutInfluence: copiedKeyframe.spatialEaseOutInfluence
        )
        keyframes.removeAll { $0.property == selectedProperty && $0.frame == currentGraphFrame }
        keyframes.append(pasted)
        keyframes.sort { $0.frame == $1.frame ? $0.property < $1.property : $0.frame < $1.frame }
        selectedKeyframeID = pasted.id
        selectedKeyframeIDs = [pasted.id]
        isMultiSelectEnabled = false
        refreshTemporalModes(for: selectedProperty)
    }

    private func applyPreset(_ preset: TimelineEasingPreset) {
        let targetIDs = selectedInterpolationIDs
        for id in targetIDs {
            guard let index = keyframes.firstIndex(where: { $0.id == id }) else { continue }
            var updated = keyframes[index]
            updated.easingPreset = preset == .custom || preset == .hold ? nil : preset
            updated.easeInSpeed = []
            updated.easeInInfluence = []
            updated.easeOutSpeed = []
            updated.easeOutInfluence = []
            updated.spatialEaseInSpeed = nil
            updated.spatialEaseInInfluence = nil
            updated.spatialEaseOutSpeed = nil
            updated.spatialEaseOutInfluence = nil
            updated.isHold = preset == .hold
            updated.legacyInterpolation = preset == .hold ? .hold : nil
            updated.temporalBezierMode = .independent
            keyframes[index] = updated
        }
    }

    private func pasteCurve(toAll: Bool) {
        guard let copiedCurve else { return }
        let targets: [UUID]
        if toAll {
            targets = propertyKeyframes.dropLast().map(\.id)
        } else {
            targets = Array(selectedInterpolationIDs)
        }
        for id in targets {
            guard let index = keyframes.firstIndex(where: { $0.id == id }) else { continue }
            keyframes[index].easingPreset = copiedCurve.easingPreset
            keyframes[index].easeInSpeed = copiedCurve.easeInSpeed
            keyframes[index].easeInInfluence = copiedCurve.easeInInfluence
            keyframes[index].easeOutSpeed = copiedCurve.easeOutSpeed
            keyframes[index].easeOutInfluence = copiedCurve.easeOutInfluence
            keyframes[index].spatialEaseInSpeed = copiedCurve.spatialEaseInSpeed
            keyframes[index].spatialEaseInInfluence = copiedCurve.spatialEaseInInfluence
            keyframes[index].spatialEaseOutSpeed = copiedCurve.spatialEaseOutSpeed
            keyframes[index].spatialEaseOutInfluence = copiedCurve.spatialEaseOutInfluence
            keyframes[index].isHold = copiedCurve.isHold
            keyframes[index].legacyInterpolation = copiedCurve.legacyInterpolation
            keyframes[index].temporalBezierMode = copiedCurve.temporalBezierMode
        }
    }

    private func vectorMagnitude(_ values: [Double]) -> Double {
        sqrt(values.reduce(0) { $0 + $1 * $1 })
    }

    private func temporalSpeed(for keyframe: TimelineKeyframe, incoming: Bool) -> Double {
        let points = propertyKeyframes
        guard let index = points.firstIndex(where: { $0.id == keyframe.id }) else { return 0 }
        if isSpatialTimelineProperty(selectedProperty) {
            let scalarSpeed = incoming ? keyframe.spatialEaseInSpeed : keyframe.spatialEaseOutSpeed
            if let scalarSpeed { return abs(scalarSpeed) * Double(frameRate) }
            let componentSpeeds = incoming ? keyframe.easeInSpeed : keyframe.easeOutSpeed
            if !componentSpeeds.isEmpty { return vectorMagnitude(componentSpeeds) * Double(frameRate) }
            if incoming && index == 0 { return 0 }
            if !incoming && index == points.count - 1 { return 0 }
            let sampleFrame = Double(keyframe.frame) + (incoming ? -0.0001 : 0.0001)
            return speedAtTime(sampleFrame)
        }

        let stored = incoming ? keyframe.easeInSpeed : keyframe.easeOutSpeed
        if stored.indices.contains(selectedDimension) { return stored[selectedDimension] * Double(frameRate) }
        if incoming && index == 0 { return 0 }
        if !incoming && index == points.count - 1 { return 0 }
        let sampleFrame = Double(keyframe.frame) + (incoming ? 0 : 0.0001)
        return TimelineGraphEngine.velocity(
            keyframes: keyframes,
            property: selectedProperty,
            at: sampleFrame,
            dimension: selectedDimension
        ) * Double(frameRate)
    }

    private func temporalInfluence(for keyframe: TimelineKeyframe, incoming: Bool) -> Double {
        if isSpatialTimelineProperty(selectedProperty) {
            let spatialInfluence = incoming ? keyframe.spatialEaseInInfluence : keyframe.spatialEaseOutInfluence
            if let spatialInfluence { return min(max(spatialInfluence, 0.001), 1) }
            let values = incoming ? keyframe.easeInInfluence : keyframe.easeOutInfluence
            guard !values.isEmpty else { return 1.0 / 3.0 }
            return min(max(values.reduce(0, +) / Double(values.count), 0.001), 1)
        }
        let stored = incoming ? keyframe.easeInInfluence : keyframe.easeOutInfluence
        return stored.indices.contains(selectedDimension) ? min(max(stored[selectedDimension], 0.001), 1) : 1.0 / 3.0
    }

    private func applyVelocityEditor(
        to id: UUID,
        incomingSpeed: Double,
        incomingInfluence: Double,
        outgoingSpeed: Double,
        outgoingInfluence: Double
    ) {
        guard let index = keyframes.firstIndex(where: { $0.id == id }) else { return }
        var updated = keyframes[index]
        let wasContinuous = updated.temporalBezierMode == .continuous
        if isSpatialTimelineProperty(selectedProperty) {
            updated.setSpatialEase(
                incomingSpeed: max(incomingSpeed, 0) / Double(frameRate),
                incomingInfluence: incomingInfluence,
                outgoingSpeed: max(outgoingSpeed, 0) / Double(frameRate),
                outgoingInfluence: outgoingInfluence
            )
        } else {
            updated.setEase(
                dimension: selectedDimension,
                incomingSpeed: incomingSpeed / Double(frameRate),
                incomingInfluence: incomingInfluence,
                outgoingSpeed: outgoingSpeed / Double(frameRate),
                outgoingInfluence: outgoingInfluence
            )
        }
        let handlesRemainLinked = abs(incomingSpeed - outgoingSpeed) < 0.000001
            && abs(incomingInfluence - outgoingInfluence) < 0.000001
        updated.temporalBezierMode = wasContinuous && handlesRemainLinked
            ? .continuous : .independent
        keyframes[index] = updated
    }

    private var selectedInterpolationIDs: Set<UUID> {
        if graphMode == .curve {
            return selectedCurveSegment.map { Set([$0.start.id]) } ?? []
        }
        return selectedKeyframeIDs.isEmpty
            ? selectedKeyframeID.map { Set([$0]) } ?? []
            : selectedKeyframeIDs
    }

    private func applyTemporalMode(_ mode: TimelineTemporalBezierMode) {
        keyframes = TimelineGraphEngine.applyTemporalBezierMode(
            mode,
            to: keyframes,
            property: selectedProperty,
            keyframeIDs: selectedInterpolationIDs
        )
    }

    private func applySpatialMode(_ mode: TimelineSpatialBezierMode) {
        keyframes = TimelineGraphEngine.applySpatialBezierMode(
            mode,
            to: keyframes,
            property: selectedProperty,
            keyframeIDs: selectedInterpolationIDs
        )
    }

    private func toggleRoving() {
        guard !selectedInterpolationIDs.isEmpty else { return }
        for id in selectedInterpolationIDs {
            guard let index = keyframes.firstIndex(where: { $0.id == id }) else { continue }
            keyframes[index].isRoving = keyframes[index].isRoving == true ? nil : true
        }
        refreshTemporalModes(for: selectedProperty)
    }

    private func deleteSelectedKeyframe() {
        deleteSelectedKeyframes()
    }

    private func deleteSelectedKeyframes() {
        let ids = selectedKeyframeIDs.isEmpty
            ? selectedKeyframeID.map { Set([$0]) } ?? []
            : selectedKeyframeIDs
        guard !ids.isEmpty else { return }
        keyframes.removeAll { ids.contains($0.id) }
        selectedKeyframeID = propertyKeyframes.first?.id
        selectedKeyframeIDs = selectedKeyframeID.map { Set([$0]) } ?? []
        isMultiSelectEnabled = false
        refreshTemporalModes(for: selectedProperty)
    }

    private func toggleMultiSelect() {
        isMultiSelectEnabled.toggle()
        if !isMultiSelectEnabled {
            selectedKeyframeIDs = selectedKeyframeID.map { Set([$0]) } ?? []
        } else if selectedKeyframeIDs.isEmpty, let selectedKeyframeID {
            selectedKeyframeIDs = [selectedKeyframeID]
        }
    }

    private func selectAllKeyframes() {
        isMultiSelectEnabled = true
        selectedKeyframeIDs = Set(propertyKeyframes.map(\.id))
        selectedKeyframeID = propertyKeyframes.first?.id
    }

    private func selectKeyframe(_ id: UUID) {
        if isMultiSelectEnabled {
            if selectedKeyframeIDs.contains(id) {
                if selectedKeyframeIDs.count > 1 { selectedKeyframeIDs.remove(id) }
            } else {
                selectedKeyframeIDs.insert(id)
            }
            if selectedKeyframeIDs.contains(id) {
                selectedKeyframeID = id
            } else {
                selectedKeyframeID = propertyKeyframes.first(where: { selectedKeyframeIDs.contains($0.id) })?.id
            }
        } else {
            selectedKeyframeID = id
            selectedKeyframeIDs = [id]
        }
    }

    private func copySelectedKeyframes() {
        copiedKeyframes = propertyKeyframes.filter { selectedKeyframeIDs.contains($0.id) }
    }

    private func pasteSelectedKeyframesAtPlayhead() {
        guard !copiedKeyframes.isEmpty else { return }
        let origin = copiedKeyframes.map(\.frame).min() ?? 0
        let pasted = copiedKeyframes.map { source -> TimelineKeyframe in
            var copy = source
            copy.id = UUID()
            copy.frame = max(currentGraphFrame + source.frame - origin, 0)
            copy.property = selectedProperty
            return copy
        }
        let occupiedFrames = Set(pasted.map(\.frame))
        keyframes.removeAll { $0.property == selectedProperty && occupiedFrames.contains($0.frame) }
        keyframes.append(contentsOf: pasted)
        keyframes.sort { $0.frame == $1.frame ? $0.property < $1.property : $0.frame < $1.frame }
        selectedKeyframeIDs = Set(pasted.map(\.id))
        selectedKeyframeID = pasted.first?.id
        isMultiSelectEnabled = pasted.count > 1
        refreshTemporalModes(for: selectedProperty)
    }

    private func beginKeyframeGesture() -> Bool {
        if gestureArbiter.owner == nil {
            guard gestureArbiter.begin(.keyframeMove) else { return false }
            keyframeGestureSnapshot = keyframes
            viewportGestureSnapshot = viewport
            selectedKeyframeIDBeforeDrag = selectedKeyframeID
            onHistoryTransactionChanged(true)
            selectedKeyframeIDsBeforeDrag = selectedKeyframeIDs
        }
        return gestureArbiter.owner == .keyframeMove
    }

    private func finishKeyframeDrag() {
        keyframeDragBaselines.removeAll()
        keyframeDragAnchorID = nil
        if gestureArbiter.commit(.keyframeMove) {
            onPreviewChange(keyframes)
            onHistoryTransactionChanged(false)
            keyframeGestureSnapshot = nil
            viewportGestureSnapshot = nil
            selectedKeyframeIDBeforeDrag = nil
            selectedKeyframeIDsBeforeDrag.removeAll()
        }
    }

    private func cancelKeyframeGesture() {
        let hadOpenTransaction = keyframeGestureSnapshot != nil
        if let snapshot = keyframeGestureSnapshot {
            keyframes = snapshot
            onPreviewChange(snapshot)
        }
        if let viewportSnapshot = viewportGestureSnapshot {
            viewport = viewportSnapshot
        }
        selectedKeyframeID = selectedKeyframeIDBeforeDrag
        selectedKeyframeIDs = selectedKeyframeIDsBeforeDrag
        keyframeDragBaselines.removeAll()
        keyframeDragAnchorID = nil
        keyframeGestureSnapshot = nil
        viewportGestureSnapshot = nil
        selectedKeyframeIDBeforeDrag = nil
        selectedKeyframeIDsBeforeDrag.removeAll()
        _ = gestureArbiter.cancel(.keyframeMove)
        if hadOpenTransaction { onHistoryTransactionChanged(false) }
    }

    private func updateKeyframeSelection(
        anchorID: UUID,
        location: CGPoint,
        rect: CGRect,
        frames: ClosedRange<Double>,
        values: ClosedRange<Double>
    ) {
        if !isMultiSelectEnabled {
            selectedKeyframeID = anchorID
            selectedKeyframeIDs = [anchorID]
        } else if !selectedKeyframeIDs.contains(anchorID) {
            selectedKeyframeID = anchorID
            selectedKeyframeIDs = [anchorID]
        }

        let ids = isMultiSelectEnabled ? selectedKeyframeIDs : Set([anchorID])
        if keyframeDragAnchorID != anchorID || keyframeDragBaselines.isEmpty {
            keyframeDragAnchorID = anchorID
            keyframeDragBaselines = Dictionary(uniqueKeysWithValues: keyframes.filter { ids.contains($0.id) }.map { ($0.id, $0) })
        }
        guard let anchor = keyframeDragBaselines[anchorID] else { return }

        let mapped = coordinates(for: location, in: rect, frames: frames, values: values)
        let desiredFrame = safeRoundedFrame(mapped.time)
        let movedIDs = Set(keyframeDragBaselines.keys)
        var baselineKeyframes = keyframes
        for baseline in keyframeDragBaselines.values {
            if let index = baselineKeyframes.firstIndex(where: { $0.id == baseline.id }) {
                baselineKeyframes[index] = baseline
            }
        }
        let frameDelta = TimelineKeyframeEditing.resolvedFrameDelta(
            baselineKeyframes,
            ids: movedIDs,
            requestedDelta: desiredFrame - anchor.frame
        )
        let valueDelta = graphMode == .value && anchor.values.indices.contains(selectedDimension)
            ? mapped.value - anchor.values[selectedDimension] : 0
        keyframes = TimelineGraphEngine.offsetKeyframes(
            baselineKeyframes,
            ids: movedIDs,
            frameDelta: frameDelta,
            valueDelta: valueDelta,
            dimension: selectedDimension
        )
        if graphMode == .value && abs(valueDelta) > 0.0000001 {
            refreshTemporalModes(for: selectedProperty)
        } else {
            refreshRovingKeyframes(for: selectedProperty)
        }
    }

    private func refreshRovingKeyframes(for property: String) {
        keyframes = TimelineGraphEngine.reflowRovingKeyframes(keyframes, property: property)
    }

    private func refreshTemporalModes(for property: String) {
        refreshSpatialModes(for: property)
        keyframes = TimelineGraphEngine.reflowRovingKeyframes(keyframes, property: property)
        for mode in [TimelineTemporalBezierMode.continuous, .auto] {
            let affectedIDs = Set(keyframes.filter {
                $0.property == property && $0.temporalBezierMode == mode
            }.map(\.id))
            if !affectedIDs.isEmpty {
                keyframes = TimelineGraphEngine.applyTemporalBezierMode(
                    mode,
                    to: keyframes,
                    property: property,
                    keyframeIDs: affectedIDs
                )
            }
        }
    }

    private func refreshSpatialModes(for property: String) {
        for mode in [TimelineSpatialBezierMode.continuous, .auto] {
            let affectedIDs = Set(keyframes.filter {
                $0.property == property && $0.spatialBezierMode == mode
            }.map(\.id))
            if !affectedIDs.isEmpty {
                keyframes = TimelineGraphEngine.applySpatialBezierMode(
                    mode,
                    to: keyframes,
                    property: property,
                    keyframeIDs: affectedIDs
                )
            }
        }
    }

    private var graph: some View {
        GeometryReader { geometry in
            let availableWidth = max(geometry.size.width - 42, 1)
            let availableHeight = max(geometry.size.height - 30, 1)
            let curvePlotSide = min(max(geometry.size.width - 150, 1), availableHeight)
            let curveGroupWidth = curvePlotSide + 92
            let curveOriginX = max((geometry.size.width - curveGroupWidth) / 2, 22)
            let rect = graphMode == .curve
                ? CGRect(x: curveOriginX, y: 10, width: curvePlotSide, height: curvePlotSide)
                : CGRect(x: 34, y: 10, width: availableWidth, height: availableHeight)
            let curvePanelCenterX = curveOriginX + curvePlotSide + 46
            let range = graphValueRange
            let frames = frameRange
            ZStack(alignment: .topLeading) {
                graphGrid(in: rect)
                let playheadX: CGFloat = graphMode == .curve
                    ? point(time: curvePlayheadProgress, value: range.upperBound, in: rect, frames: frames, values: range).x
                    : rect.minX + CGFloat((Double(viewport.playheadFrame) - frames.lowerBound) / max(frames.upperBound - frames.lowerBound, 1)) * rect.width
                Path { path in
                    path.move(to: CGPoint(x: playheadX, y: rect.minY))
                    path.addLine(to: CGPoint(x: playheadX, y: rect.maxY))
                }
                .stroke(FlowTheme.accent.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                Circle()
                    .fill(FlowTheme.accent)
                    .frame(width: 7, height: 7)
                    .position(x: playheadX, y: rect.minY)
                if graphMode == .value {
                    ForEach(0..<max(propertyKeyframes.count - 1, 0), id: \.self) { index in
                        let start = propertyKeyframes[index]
                        let end = propertyKeyframes[index + 1]
                        let segment = TimelineGraphEngine.bezierSegment(from: start, to: end, dimension: selectedDimension, includeSpatialTangents: false)
                        let p0 = point(time: segment.start.time, value: segment.start.value, in: rect, frames: frames, values: range)
                        let p1 = point(time: segment.control1.time, value: segment.control1.value, in: rect, frames: frames, values: range)
                        let p2 = point(time: segment.control2.time, value: segment.control2.value, in: rect, frames: frames, values: range)
                        let p3 = point(time: segment.end.time, value: segment.end.value, in: rect, frames: frames, values: range)
    
                        let curvePoints = curveSamples(from: start, to: end, rect: rect, frames: frames, values: range)
                        Path { path in
                            path.move(to: p0)
                            for (pointIndex, location) in curvePoints.enumerated() where pointIndex > 0 {
                                path.addLine(to: location)
                            }
                        }
                        .stroke(FlowTheme.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
    
                        if !start.isHold && start.interpolation != .hold
                            && activePreset(for: start) == .custom
                            && !(isSpatialTimelineProperty(selectedProperty) && TimelineGraphEngine.usesSpatialPath(from: start, to: end)) {
                            Path { path in
                                path.move(to: p0)
                                path.addLine(to: p1)
                                path.move(to: p3)
                                path.addLine(to: p2)
                            }
                            .stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                            handle(at: p1, color: .white) { location in
                                updateHandle(segmentIndex: index, kind: .outgoing, location: location, rect: rect, frames: frames, values: range)
                            }
                            handle(at: p2, color: .white) { location in
                                updateHandle(segmentIndex: index, kind: .incoming, location: location, rect: rect, frames: frames, values: range)
                            }
                        }
                    }
    
    
                } else if graphMode == .speed {
                    let samples = speedSamples
                    Path { path in
                        for (index, sample) in samples.enumerated() {
                            let location = point(time: sample.frame, value: sample.speed, in: rect, frames: frames, values: range)
                            if index == 0 { path.move(to: location) } else { path.addLine(to: location) }
                        }
                    }
                    .stroke(FlowTheme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                    ForEach(propertyKeyframes.indices, id: \.self) { index in
                        let keyframe = propertyKeyframes[index]
                        if index > 0 {
                            let previous = propertyKeyframes[index - 1]
                            let span = Double(max(keyframe.frame - previous.frame, 1))
                            let influence = temporalHandleInfluence(for: keyframe, incoming: true)
                            let speed = temporalHandleSpeed(at: index, incoming: true)
                            let anchor = point(time: Double(keyframe.frame), value: speed, in: rect, frames: frames, values: range)
                            let location = point(time: Double(keyframe.frame) - span * influence, value: speed, in: rect, frames: frames, values: range)
                            Path { path in
                                path.move(to: anchor)
                                path.addLine(to: location)
                            }
                            .stroke(FlowTheme.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            handle(at: location, color: .white) { dragLocation in
                                updateHandle(segmentIndex: index - 1, kind: .incoming, location: dragLocation, rect: rect, frames: frames, values: range)
                            }
                        }
                        if index + 1 < propertyKeyframes.count {
                            let next = propertyKeyframes[index + 1]
                            let span = Double(max(next.frame - keyframe.frame, 1))
                            let influence = temporalHandleInfluence(for: keyframe, incoming: false)
                            let speed = temporalHandleSpeed(at: index, incoming: false)
                            let anchor = point(time: Double(keyframe.frame), value: speed, in: rect, frames: frames, values: range)
                            let location = point(time: Double(keyframe.frame) + span * influence, value: speed, in: rect, frames: frames, values: range)
                            Path { path in
                                path.move(to: anchor)
                                path.addLine(to: location)
                            }
                            .stroke(FlowTheme.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            handle(at: location, color: .white) { dragLocation in
                                updateHandle(segmentIndex: index, kind: .outgoing, location: dragLocation, rect: rect, frames: frames, values: range)
                            }
                        }
                    }
                } else {
                    easingCurveGraph(in: rect, values: range)
                }

                if graphMode != .curve {
                ForEach(propertyKeyframes) { keyframe in
                    let value = graphMode == .value
                        ? (keyframe.values.indices.contains(selectedDimension) ? keyframe.values[selectedDimension] : 0)
                        : speedAtFrame(keyframe.frame)
                    let position = point(time: Double(keyframe.frame), value: value, in: rect, frames: frames, values: range)
                    Circle()
                        .fill(FlowTheme.accent)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(FlowTheme.background, lineWidth: 2))
                        .position(position)
                        .contentShape(Rectangle().inset(by: -14))
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineGraph"))
                                .updating($isKeyframeGestureActive) { _, state, _ in state = true }
                                .onChanged { gesture in
                                    guard beginKeyframeGesture() else { return }
                                    viewport.autoScroll(
                                        pointerX: Double((gesture.location.x - rect.minX) / max(rect.width, 1)) * viewport.laneWidth
                                    )
                                    updateKeyframeSelection(anchorID: keyframe.id, location: gesture.location, rect: rect, frames: frames, values: range)
                                }
                                .onEnded { _ in finishKeyframeDrag() }
                        )
                        .accessibilityLabel("Keyframe at frame \(keyframe.frame)")
                        .overlay(Circle().stroke(selectedKeyframeIDs.contains(keyframe.id) ? Color.white : Color.clear, lineWidth: 2))
                        .simultaneousGesture(TapGesture().onEnded { selectKeyframe(keyframe.id) })
                }
                }

if graphMode == .curve {
                    curvePresetPanel
                        .frame(height: rect.height)
                        .position(x: curvePanelCenterX, y: rect.midY)
                }
            }
            .coordinateSpace(name: "timelineGraph")
        }
        .frame(minHeight: 180)
        .padding(.horizontal, 5)
        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private func graphGrid(in rect: CGRect) -> some View {
        Canvas { context, _ in
            for step in 0...4 {
                let y = rect.minY + rect.height * CGFloat(step) / 4
                var line = Path()
                line.move(to: CGPoint(x: rect.minX, y: y))
                line.addLine(to: CGPoint(x: rect.maxX, y: y))
                context.stroke(line, with: .color(FlowTheme.separator.opacity(0.7)), lineWidth: 0.7)
                if step == 0 || step == 4 {
                    let value = step == 0 ? graphValueRange.upperBound : graphValueRange.lowerBound
                    let suffix = graphMode == .speed ? "/s" : (graphMode == .curve ? "%" : "")
                    let displayValue = graphMode == .curve ? value * 100 : value
                    context.draw(
                        Text(String(format: "%.3g%@", displayValue, suffix))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundColor(FlowTheme.secondaryText),
                        at: CGPoint(x: 18, y: y)
                    )
                }
            }
            if graphMode == .speed, graphValueRange.contains(0) {
                let zeroY = rect.maxY - CGFloat((0 - graphValueRange.lowerBound) / max(graphValueRange.upperBound - graphValueRange.lowerBound, 0.0001)) * rect.height
                var baseline = Path()
                baseline.move(to: CGPoint(x: rect.minX, y: zeroY))
                baseline.addLine(to: CGPoint(x: rect.maxX, y: zeroY))
                context.stroke(baseline, with: .color(FlowTheme.accent.opacity(0.8)), lineWidth: 1.4)
            }
            for step in 0...4 {
                let fraction = CGFloat(step) / 4
                let x = rect.minX + rect.width * fraction
                var line = Path()
                line.move(to: CGPoint(x: x, y: rect.minY))
                line.addLine(to: CGPoint(x: x, y: rect.maxY))
                context.stroke(line, with: .color(FlowTheme.separator.opacity(0.45)), lineWidth: 0.7)
                if step == 0 || step == 4 {
                    let frame = frameRange.lowerBound + (frameRange.upperBound - frameRange.lowerBound) * Double(step) / 4
                    let label = graphMode == .curve ? (step == 0 ? "0%" : "100%") : "\(safeRoundedFrame(frame))f"
                    context.draw(
                        Text(label)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundColor(FlowTheme.secondaryText),
                        at: CGPoint(x: step == 0 ? rect.minX + 12 : rect.maxX - 12, y: rect.maxY + 12)
                    )
                }
            }
        }
    }

    private func handle(at point: CGPoint, color: Color, onDrag: @escaping (CGPoint) -> Void) -> some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(FlowTheme.background, lineWidth: 1.5))
            .position(point)
            .contentShape(Rectangle().inset(by: -12))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineGraph"))
                    .updating($isKeyframeGestureActive) { _, state, _ in state = true }
                    .onChanged {
                        guard beginKeyframeGesture() else { return }
                        onDrag($0.location)
                    }
                    .onEnded { _ in finishKeyframeDrag() }
            )
    }

    private func updateKeyframe(id: UUID, location: CGPoint, rect: CGRect, frames: ClosedRange<Double>, values: ClosedRange<Double>) {
        guard let index = keyframes.firstIndex(where: { $0.id == id }) else { return }
        let mapped = coordinates(for: location, in: rect, frames: frames, values: values)
        var keyframe = keyframes[index]
        let previousFrame = keyframe.frame
        var targetFrame = safeRoundedFrame(mapped.time)
        let occupiedFrames = Set(keyframes.enumerated().compactMap { offset, candidate in
            offset != index && candidate.property == keyframe.property ? candidate.frame : nil
        })
        if occupiedFrames.contains(targetFrame) {
            var direction = targetFrame >= previousFrame ? 1 : -1
            while occupiedFrames.contains(targetFrame) {
                let candidate = targetFrame + direction
                if candidate < 0 {
                    targetFrame = 0
                    direction = 1
                } else {
                    targetFrame = candidate
                }
            }
        }
        keyframe.frame = targetFrame
        if graphMode == .value {
            if keyframe.values.count <= selectedDimension {
                keyframe.values.append(contentsOf: repeatElement(0, count: selectedDimension + 1 - keyframe.values.count))
            }
            keyframe.values[selectedDimension] = mapped.value
        }
        keyframes[index] = keyframe
        keyframes.sort { $0.frame == $1.frame ? $0.property < $1.property : $0.frame < $1.frame }
        if let mode = keyframe.temporalBezierMode, mode != .independent {
            keyframes = TimelineGraphEngine.applyTemporalBezierMode(
                mode,
                to: keyframes,
                property: keyframe.property,
                keyframeIDs: [id]
            )
        }
    }

    private func updateHandle(segmentIndex: Int, kind: HandleKind, location: CGPoint, rect: CGRect, frames: ClosedRange<Double>, values: ClosedRange<Double>) {
        let points = propertyKeyframes
        guard points.indices.contains(segmentIndex), points.indices.contains(segmentIndex + 1) else { return }
        let start = points[segmentIndex]
        let end = points[segmentIndex + 1]
        let mapped = coordinates(for: location, in: rect, frames: frames, values: values)
        let span = Double(max(end.frame - start.frame, 1))
        switch kind {
        case .outgoing:
            guard let index = keyframes.firstIndex(where: { $0.id == start.id }) else { return }
            let dt = min(max(mapped.time - Double(start.frame), span * 0.001), span)
            var updated = keyframes[index]
            if graphMode == .speed && isSpatialTimelineProperty(selectedProperty) {
                let speed = max(mapped.value, 0) / Double(frameRate)
                let wasContinuous = updated.temporalBezierMode == .continuous
                if wasContinuous {
                    updated.setSpatialEase(
                        incomingSpeed: abs(updated.spatialEaseInSpeed ?? temporalHandleSpeed(at: segmentIndex, incoming: true) / Double(frameRate)),
                        incomingInfluence: temporalHandleInfluence(for: updated, incoming: true),
                        outgoingSpeed: speed,
                        outgoingInfluence: dt / span
                    )
                    updated.temporalBezierMode = .continuous
                } else {
                    updated.setSpatialEase(outgoingSpeed: speed, outgoingInfluence: dt / span)
                    updated.temporalBezierMode = .independent
                }
                keyframes[index] = updated
                return
            }
            let base = start.values.indices.contains(selectedDimension) ? start.values[selectedDimension] : 0
            let speed = graphMode == .speed ? mapped.value / Double(frameRate) : (mapped.value - base) / dt
            if updated.temporalBezierMode == .continuous {
                let incomingInfluence = temporalHandleInfluence(for: updated, incoming: true)
                updated.setEase(
                    dimension: selectedDimension,
                    incomingSpeed: speed,
                    incomingInfluence: incomingInfluence,
                    outgoingSpeed: speed,
                    outgoingInfluence: dt / span
                )
                updated.temporalBezierMode = .continuous
            } else {
                updated.setEase(dimension: selectedDimension, outgoingSpeed: speed, outgoingInfluence: dt / span)
            }
            keyframes[index] = updated
        case .incoming:
            guard let index = keyframes.firstIndex(where: { $0.id == end.id }) else { return }
            let dt = min(max(Double(end.frame) - mapped.time, span * 0.001), span)
            var updated = keyframes[index]
            if graphMode == .speed && isSpatialTimelineProperty(selectedProperty) {
                let speed = max(mapped.value, 0) / Double(frameRate)
                let wasContinuous = updated.temporalBezierMode == .continuous
                if wasContinuous {
                    updated.setSpatialEase(
                        incomingSpeed: speed,
                        incomingInfluence: dt / span,
                        outgoingSpeed: abs(updated.spatialEaseOutSpeed ?? temporalHandleSpeed(at: segmentIndex + 1, incoming: false) / Double(frameRate)),
                        outgoingInfluence: temporalHandleInfluence(for: updated, incoming: false)
                    )
                    updated.temporalBezierMode = .continuous
                } else {
                    updated.setSpatialEase(incomingSpeed: speed, incomingInfluence: dt / span)
                    updated.temporalBezierMode = .independent
                }
                keyframes[index] = updated
                return
            }
            let base = end.values.indices.contains(selectedDimension) ? end.values[selectedDimension] : 0
            let speed = graphMode == .speed ? mapped.value / Double(frameRate) : (base - mapped.value) / dt
            if updated.temporalBezierMode == .continuous {
                let outgoingInfluence = temporalHandleInfluence(for: updated, incoming: false)
                updated.setEase(
                    dimension: selectedDimension,
                    incomingSpeed: speed,
                    incomingInfluence: dt / span,
                    outgoingSpeed: speed,
                    outgoingInfluence: outgoingInfluence
                )
                updated.temporalBezierMode = .continuous
            } else {
                updated.setEase(dimension: selectedDimension, incomingSpeed: speed, incomingInfluence: dt / span)
            }
            keyframes[index] = updated
        }
    }

    private var selectedCurveSegment: (index: Int, start: TimelineKeyframe, end: TimelineKeyframe)? {
        let points = propertyKeyframes
        guard points.count > 1 else { return nil }
        let playheadIndex = (0..<(points.count - 1)).first {
            currentGraphFrame > points[$0].frame && currentGraphFrame < points[$0 + 1].frame
        }
        let selectedIndex = points.firstIndex(where: { $0.id == selectedKeyframeID })
        let selectedSegmentIndex = selectedIndex.map { $0 < points.count - 1 ? $0 : $0 - 1 }
        guard let index = playheadIndex ?? selectedSegmentIndex,
              points.indices.contains(index), points.indices.contains(index + 1) else { return nil }
        return (index, points[index], points[index + 1])
    }

    private var curvePlayheadProgress: Double {
        guard let segment = selectedCurveSegment else { return 0 }
        let span = Double(max(segment.end.frame - segment.start.frame, 1))
        return min(max((Double(currentGraphFrame - segment.start.frame)) / span, 0), 1)
    }

    @ViewBuilder
    private func easingCurveGraph(in rect: CGRect, values: ClosedRange<Double>) -> some View {
        if let segment = selectedCurveSegment {
            let startValue = segment.start.values.indices.contains(selectedDimension) ? segment.start.values[selectedDimension] : 0
            let endValue = segment.end.values.indices.contains(selectedDimension) ? segment.end.values[selectedDimension] : startValue
            let delta = endValue - startValue
            let samples = easingCurveSamples(from: segment.start, to: segment.end, startValue: startValue, endValue: endValue, rect: rect, values: values)
            let origin = point(time: 0, value: 0, in: rect, frames: 0...1, values: values)
            let finish = point(time: 1, value: 1, in: rect, frames: 0...1, values: values)
            Path { path in
                path.move(to: origin)
                path.addLine(to: finish)
            }
            .stroke(FlowTheme.separator.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            Path { path in
                path.move(to: origin)
                for (index, location) in samples.enumerated() where index > 0 {
                    path.addLine(to: location)
                }
            }
            .stroke(FlowTheme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

            if !segment.start.isHold && segment.start.interpolation != .hold && activePreset(for: segment.start) == .custom {
                let usesSpatialPath = isSpatialTimelineProperty(selectedProperty)
                    && TimelineGraphEngine.usesSpatialPath(from: segment.start, to: segment.end)
                let bezier = usesSpatialPath
                    ? TimelineGraphEngine.spatialProgressSegment(from: segment.start, to: segment.end)
                    : TimelineGraphEngine.bezierSegment(from: segment.start, to: segment.end, dimension: selectedDimension, includeSpatialTangents: false)
                let span = Double(max(segment.end.frame - segment.start.frame, 1))
                let p1 = point(
                    time: (bezier.control1.time - Double(segment.start.frame)) / span,
                    value: usesSpatialPath ? bezier.control1.value : (abs(delta) > 0.0000001 ? (bezier.control1.value - startValue) / delta : 1.0 / 3.0),
                    in: rect, frames: 0...1, values: values
                )
                let p2 = point(
                    time: (bezier.control2.time - Double(segment.start.frame)) / span,
                    value: usesSpatialPath ? bezier.control2.value : (abs(delta) > 0.0000001 ? (bezier.control2.value - startValue) / delta : 2.0 / 3.0),
                    in: rect, frames: 0...1, values: values
                )
                Path { path in
                    path.move(to: origin)
                    path.addLine(to: p1)
                    path.move(to: finish)
                    path.addLine(to: p2)
                }
                .stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                handle(at: p1, color: .white) { location in
                    updateEasingHandle(segmentIndex: segment.index, kind: .outgoing, location: location, rect: rect, values: values)
                }
                handle(at: p2, color: .white) { location in
                    updateEasingHandle(segmentIndex: segment.index, kind: .incoming, location: location, rect: rect, values: values)
                }
            } else {
                Text("Preset curve · choose Custom to edit handles")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .position(x: rect.midX, y: rect.maxY - 12)
            }

            Circle().fill(FlowTheme.primaryText).frame(width: 10, height: 10).position(origin)
            Circle().fill(FlowTheme.primaryText).frame(width: 10, height: 10).position(finish)
            Text("\(segment.start.frame)F → \(segment.end.frame)F")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(FlowTheme.secondaryText)
                .position(x: rect.midX, y: rect.minY + 10)
        } else {
            Text("Add at least two keyframes to edit an easing curve.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FlowTheme.secondaryText)
                .position(x: rect.midX, y: rect.midY)
        }
    }

    private func easingCurveSamples(
        from start: TimelineKeyframe,
        to end: TimelineKeyframe,
        startValue: Double,
        endValue: Double,
        rect: CGRect,
        values: ClosedRange<Double>
    ) -> [CGPoint] {
        let span = Double(max(end.frame - start.frame, 1))
        let delta = endValue - startValue
        let usesSpatialPath = isSpatialTimelineProperty(selectedProperty)
            && TimelineGraphEngine.usesSpatialPath(from: start, to: end)
        return (0...96).map { sampleIndex in
            let timeProgress = Double(sampleIndex) / 96
            let frame = Double(start.frame) + span * timeProgress
            if usesSpatialPath {
                let rawProgress = TimelineGraphEngine.spatialProgress(from: start, to: end, at: frame)
                let progress = TimelineGraphEngine.curveProgress(rawProgress, allowsOvershoot: curveCanOvershoot)
                return point(time: timeProgress, value: progress, in: rect, frames: 0...1, values: values)
            }
            let evaluated = TimelineGraphEngine.evaluate(
                keyframes: keyframes,
                property: selectedProperty,
                at: frame,
                fallback: start.values
            )
            let value = evaluated.indices.contains(selectedDimension) ? evaluated[selectedDimension] : startValue
            let rawProgress = abs(delta) > 0.0000001 ? (value - startValue) / delta : timeProgress
            let progress = TimelineGraphEngine.curveProgress(rawProgress, allowsOvershoot: curveCanOvershoot)
            return point(time: timeProgress, value: progress, in: rect, frames: 0...1, values: values)
        }
    }

    private func curveCoordinates(
        for location: CGPoint,
        in rect: CGRect,
        values: ClosedRange<Double>
    ) -> (time: Double, value: Double) {
        let rawTime = Double((location.x - rect.minX) / max(rect.width, 1))
        let time = min(max(rawTime, 0.001), 0.999)
        let rawProgress = Double((rect.maxY - location.y) / max(rect.height, 1))
        let mappedProgress = values.lowerBound + rawProgress * (values.upperBound - values.lowerBound)
        let progress = TimelineGraphEngine.curveProgress(mappedProgress, allowsOvershoot: curveCanOvershoot)
        return (time, min(max(progress, values.lowerBound), values.upperBound))
    }

    private func updateEasingHandle(segmentIndex: Int, kind: HandleKind, location: CGPoint, rect: CGRect, values: ClosedRange<Double>) {
        let points = propertyKeyframes
        guard points.indices.contains(segmentIndex), points.indices.contains(segmentIndex + 1) else { return }
        let start = points[segmentIndex]
        let end = points[segmentIndex + 1]
        let mapped = curveCoordinates(for: location, in: rect, values: values)
        let span = Double(max(end.frame - start.frame, 1))
        let usesSpatialPath = isSpatialTimelineProperty(selectedProperty)
            && TimelineGraphEngine.usesSpatialPath(from: start, to: end)
        let startValue = start.values.indices.contains(selectedDimension) ? start.values[selectedDimension] : 0
        let endValue = end.values.indices.contains(selectedDimension) ? end.values[selectedDimension] : startValue
        let delta = endValue - startValue
        let controlValue = startValue + delta * mapped.value

        switch kind {
        case .outgoing:
            guard let index = keyframes.firstIndex(where: { $0.id == start.id }) else { return }
            let dt = min(max(mapped.time * span, span * 0.001), span)
            var updated = keyframes[index]
            if usesSpatialPath {
                let pathDerivative = TimelineGraphEngine.spatialPathEndpointDerivativeMagnitude(from: start, to: end, outgoing: true)
                let speed = mapped.value * max(pathDerivative, 0.000000001) / dt
                let wasContinuous = updated.temporalBezierMode == .continuous
                if wasContinuous {
                    updated.setSpatialEase(
                        incomingSpeed: updated.spatialEaseInSpeed ?? abs(temporalSpeed(for: updated, incoming: true)) / Double(frameRate),
                        incomingInfluence: temporalHandleInfluence(for: updated, incoming: true),
                        outgoingSpeed: speed,
                        outgoingInfluence: dt / span
                    )
                    updated.temporalBezierMode = .continuous
                } else {
                    updated.setSpatialEase(outgoingSpeed: speed, outgoingInfluence: dt / span)
                    updated.temporalBezierMode = .independent
                }
                keyframes[index] = updated
                return
            }
            let speed = (controlValue - startValue) / dt
            if updated.temporalBezierMode == .continuous {
                updated.setEase(
                    dimension: selectedDimension,
                    incomingSpeed: speed,
                    incomingInfluence: temporalHandleInfluence(for: updated, incoming: true),
                    outgoingSpeed: speed,
                    outgoingInfluence: dt / span
                )
                updated.temporalBezierMode = .continuous
            } else {
                updated.setEase(dimension: selectedDimension, outgoingSpeed: speed, outgoingInfluence: dt / span)
            }
            keyframes[index] = updated
        case .incoming:
            guard let index = keyframes.firstIndex(where: { $0.id == end.id }) else { return }
            let dt = min(max((1 - mapped.time) * span, span * 0.001), span)
            var updated = keyframes[index]
            if usesSpatialPath {
                let pathDerivative = TimelineGraphEngine.spatialPathEndpointDerivativeMagnitude(from: start, to: end, outgoing: false)
                let speed = (1 - mapped.value) * max(pathDerivative, 0.000000001) / dt
                let wasContinuous = updated.temporalBezierMode == .continuous
                if wasContinuous {
                    updated.setSpatialEase(
                        incomingSpeed: speed,
                        incomingInfluence: dt / span,
                        outgoingSpeed: updated.spatialEaseOutSpeed ?? abs(temporalSpeed(for: updated, incoming: false)) / Double(frameRate),
                        outgoingInfluence: temporalHandleInfluence(for: updated, incoming: false)
                    )
                    updated.temporalBezierMode = .continuous
                } else {
                    updated.setSpatialEase(incomingSpeed: speed, incomingInfluence: dt / span)
                    updated.temporalBezierMode = .independent
                }
                keyframes[index] = updated
                return
            }
            let speed = (endValue - controlValue) / dt
            if updated.temporalBezierMode == .continuous {
                updated.setEase(
                    dimension: selectedDimension,
                    incomingSpeed: speed,
                    incomingInfluence: dt / span,
                    outgoingSpeed: speed,
                    outgoingInfluence: temporalHandleInfluence(for: updated, incoming: false)
                )
                updated.temporalBezierMode = .continuous
            } else {
                updated.setEase(dimension: selectedDimension, incomingSpeed: speed, incomingInfluence: dt / span)
            }
            keyframes[index] = updated
        }
    }

    private func curveSamples(
        from start: TimelineKeyframe,
        to end: TimelineKeyframe,
        rect: CGRect,
        frames: ClosedRange<Double>,
        values: ClosedRange<Double>
    ) -> [CGPoint] {
        TimelineGraphEngine.valueGraphSamples(
            keyframes: keyframes,
            property: selectedProperty,
            dimension: selectedDimension,
            frameRange: Double(start.frame)...Double(end.frame),
            sampleCount: 64
        ).map { sample in
            point(time: sample.frame, value: sample.value, in: rect, frames: frames, values: values)
        }
    }

    private func point(time: Double, value: Double, in rect: CGRect, frames: ClosedRange<Double>, values: ClosedRange<Double>) -> CGPoint {
        let frameSpan = max(frames.upperBound - frames.lowerBound, 1)
        let valueSpan = max(values.upperBound - values.lowerBound, 0.0001)
        let displayTime = graphMode == .curve ? time : time + Double(layerStartFrame)
        return CGPoint(
            x: rect.minX + CGFloat((displayTime - frames.lowerBound) / frameSpan) * rect.width,
            y: rect.maxY - CGFloat((value - values.lowerBound) / valueSpan) * rect.height
        )
    }

    private func coordinates(for point: CGPoint, in rect: CGRect, frames: ClosedRange<Double>, values: ClosedRange<Double>) -> (time: Double, value: Double) {
        let x = min(max((point.x - rect.minX) / max(rect.width, 1), 0), 1)
        let y = min(max((rect.maxY - point.y) / max(rect.height, 1), 0), 1)
        let displayFrame = frames.lowerBound + Double(x) * (frames.upperBound - frames.lowerBound)
        let localFrame = graphMode == .curve ? displayFrame : displayFrame - Double(layerStartFrame)
        return (
            localFrame,
            values.lowerBound + Double(y) * (values.upperBound - values.lowerBound)
        )
    }

    private func safeRoundedFrame(_ value: Double) -> Int {
        guard value.isFinite else { return value == .infinity ? Int.max : 0 }
        let rounded = value.rounded()
        if rounded >= Double(Int.max) { return Int.max }
        if rounded <= 0 { return 0 }
        return Int(rounded)
    }

    private var localFrameRange: ClosedRange<Double> {
        viewport.makeTransform(frameRate: frameRate).localFrameRange(relativeTo: layerStartFrame)
    }

    private var frameRange: ClosedRange<Double> {
        guard graphMode != .curve else { return 0...1 }
        let transform = viewport.makeTransform(frameRate: frameRate)
        let lower = TimelineTimebase.frame(for: transform.visibleTimeRange.lowerBound, frameRate: frameRate)
        let upper = TimelineTimebase.frame(for: transform.visibleTimeRange.upperBound, frameRate: frameRate)
        return Double(lower)...Double(max(upper, lower + 1))
    }

    private var speedSamples: [(frame: Double, speed: Double)] {
        TimelineGraphEngine.speedGraphSamples(
            keyframes: keyframes,
            property: selectedProperty,
            dimension: selectedDimension,
            frameRange: localFrameRange,
            frameRate: frameRate,
            sampleCount: 320
        ).map { (frame: $0.frame, speed: $0.value) }
    }

    private func speedAtFrame(_ frame: Int) -> Double {
        speedAtTime(Double(frame))
    }

    private func speedAtTime(_ frame: Double) -> Double {
        if isSpatialTimelineProperty(selectedProperty) {
            return TimelineGraphEngine.spatialSpeedMagnitude(
                keyframes: keyframes,
                property: selectedProperty,
                at: frame
            ) * Double(frameRate)
        }
        return TimelineGraphEngine.velocity(
            keyframes: keyframes,
            property: selectedProperty,
            at: frame,
            dimension: selectedDimension
        ) * Double(frameRate)
    }

    private func temporalHandleSpeed(at index: Int, incoming: Bool) -> Double {
        let points = propertyKeyframes
        guard points.indices.contains(index) else { return 0 }
        let keyframe = points[index]
        if isSpatialTimelineProperty(selectedProperty) {
            let scalarSpeed = incoming ? keyframe.spatialEaseInSpeed : keyframe.spatialEaseOutSpeed
            if let scalarSpeed { return abs(scalarSpeed) * Double(frameRate) }
            let components = incoming ? keyframe.easeInSpeed : keyframe.easeOutSpeed
            if !components.isEmpty { return vectorMagnitude(components) * Double(frameRate) }
            let neighborIndex = incoming ? index - 1 : index + 1
            guard points.indices.contains(neighborIndex) else { return speedAtFrame(keyframe.frame) }
            let sampleFrame = Double(keyframe.frame) + (incoming ? -0.0001 : 0.0001)
            return speedAtTime(sampleFrame)
        }

        let stored = incoming ? keyframe.easeInSpeed : keyframe.easeOutSpeed
        if stored.indices.contains(selectedDimension) { return stored[selectedDimension] * Double(frameRate) }
        let neighborIndex = incoming ? index - 1 : index + 1
        guard points.indices.contains(neighborIndex) else { return speedAtFrame(keyframe.frame) }
        let neighbor = points[neighborIndex]
        let duration = Double(max(abs(keyframe.frame - neighbor.frame), 1))
        let current = keyframe.values.indices.contains(selectedDimension) ? keyframe.values[selectedDimension] : 0
        let adjacent = neighbor.values.indices.contains(selectedDimension) ? neighbor.values[selectedDimension] : current
        let perFrame = incoming ? (current - adjacent) / duration : (adjacent - current) / duration
        return perFrame * Double(frameRate)
    }

    private func temporalHandleInfluence(for keyframe: TimelineKeyframe, incoming: Bool) -> Double {
        if isSpatialTimelineProperty(selectedProperty) {
            let spatialInfluence = incoming ? keyframe.spatialEaseInInfluence : keyframe.spatialEaseOutInfluence
            if let spatialInfluence { return min(max(spatialInfluence, 0.001), 1) }
            let values = incoming ? keyframe.easeInInfluence : keyframe.easeOutInfluence
            guard !values.isEmpty else { return 1.0 / 3.0 }
            return min(max(values.reduce(0, +) / Double(values.count), 0.001), 1)
        }
        let stored = incoming ? keyframe.easeInInfluence : keyframe.easeOutInfluence
        return stored.indices.contains(selectedDimension) ? min(max(stored[selectedDimension], 0.001), 1) : 1.0 / 3.0
    }

    private var speedRange: ClosedRange<Double> {
        let handleSpeeds = propertyKeyframes.indices.flatMap { index in
            [temporalHandleSpeed(at: index, incoming: true), temporalHandleSpeed(at: index, incoming: false)]
        }
        let values = speedSamples.map(\.speed) + handleSpeeds
        let minimum = values.min() ?? -1
        let maximum = values.max() ?? 1
        let padding = max((maximum - minimum) * 0.15, 0.1)
        return min(minimum - padding, -padding * 0.25)...max(maximum + padding, padding * 0.25)
    }

    private var curveCanOvershoot: Bool {
        allowCurveOvershoot
    }

    private var graphValueRange: ClosedRange<Double> {
        switch graphMode {
        case .value: return valueRange
        case .speed: return speedRange
        case .curve: return curveCanOvershoot ? -0.5...1.5 : 0...1
        }
    }

    private var valueRange: ClosedRange<Double> {
        var plottedValues = propertyKeyframes.compactMap {
            $0.values.indices.contains(selectedDimension) ? $0.values[selectedDimension] : nil
        }
        for pair in zip(propertyKeyframes, propertyKeyframes.dropFirst()) {
            let segment = TimelineGraphEngine.bezierSegment(
                from: pair.0,
                to: pair.1,
                dimension: selectedDimension,
                includeSpatialTangents: false
            )
            plottedValues.append(segment.control1.value)
            plottedValues.append(segment.control2.value)
        }
        let minimum = plottedValues.min() ?? 0
        let maximum = plottedValues.max() ?? 1
        let padding = max((maximum - minimum) * 0.15, 1)
        return (minimum - padding)...(maximum + padding)
    }

    private func propertyDisplayName(_ property: String) -> String {
        let parts = property.split(separator: ":", omittingEmptySubsequences: false)
        let value = parts.last.map(String.init)?.replacingOccurrences(of: "_", with: " ").capitalized ?? property.capitalized
        switch parts.first {
        case "audio": return "Audio Volume"
        case "timeRemap": return "Time Remap"
        case "effect": return "\(value) Effect"
        case "textAnimator": return "Text Animator · \(value)"
        case "shapeOperator": return "Shape · \(value)"
        default: return value
        }
    }

    private func dimensionName(_ index: Int) -> String {
        ["X", "Y", "Z", "W"][min(index, 3)]
    }

    private func legend(color: Color, title: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(FlowTheme.secondaryText)
        }
    }
}

private struct TimelineKeyframeVelocityEditor: View {
    let keyframe: TimelineKeyframe
    let dimension: Int
    let onSave: (Double, Double, Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var incomingSpeedText: String
    @State private var incomingInfluenceText: String
    @State private var outgoingSpeedText: String
    @State private var outgoingInfluenceText: String

    private var isSpatialSpeed: Bool { isSpatialTimelineProperty(keyframe.property) }

    init(
        keyframe: TimelineKeyframe,
        dimension: Int,
        incomingSpeed: Double,
        incomingInfluence: Double,
        outgoingSpeed: Double,
        outgoingInfluence: Double,
        onSave: @escaping (Double, Double, Double, Double) -> Void
    ) {
        self.keyframe = keyframe
        self.dimension = dimension
        self.onSave = onSave
        _incomingSpeedText = State(initialValue: String(incomingSpeed))
        _incomingInfluenceText = State(initialValue: String(incomingInfluence * 100))
        _outgoingSpeedText = State(initialValue: String(outgoingSpeed))
        _outgoingInfluenceText = State(initialValue: String(outgoingInfluence * 100))
    }

    private var parsedValues: (Double, Double, Double, Double)? {
        guard let incomingSpeed = Double(incomingSpeedText),
              let incomingInfluence = Double(incomingInfluenceText),
              let outgoingSpeed = Double(outgoingSpeedText),
              let outgoingInfluence = Double(outgoingInfluenceText),
              incomingSpeed.isFinite, outgoingSpeed.isFinite,
              incomingInfluence.isFinite, outgoingInfluence.isFinite,
              (!isSpatialSpeed || (incomingSpeed >= 0 && outgoingSpeed >= 0)),
              (0...100).contains(incomingInfluence),
              (0...100).contains(outgoingInfluence) else { return nil }
        return (incomingSpeed, incomingInfluence / 100, outgoingSpeed, outgoingInfluence / 100)
    }

    private var canApply: Bool {
        guard let incomingSpeed = Double(incomingSpeedText),
              let incomingInfluence = Double(incomingInfluenceText),
              let outgoingSpeed = Double(outgoingSpeedText),
              let outgoingInfluence = Double(outgoingInfluenceText) else { return false }
        return incomingSpeed.isFinite && outgoingSpeed.isFinite
            && incomingInfluence.isFinite && outgoingInfluence.isFinite
            && (!isSpatialSpeed || (incomingSpeed >= 0 && outgoingSpeed >= 0))
            && (0...100).contains(incomingInfluence)
            && (0...100).contains(outgoingInfluence)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Incoming") {
                    velocityField("Speed", text: $incomingSpeedText, suffix: isSpatialSpeed ? "units/s" : "value/s")
                    velocityField("Influence", text: $incomingInfluenceText, suffix: "%")
                }
                Section("Outgoing") {
                    velocityField("Speed", text: $outgoingSpeedText, suffix: isSpatialSpeed ? "units/s" : "value/s")
                    velocityField("Influence", text: $outgoingInfluenceText, suffix: "%")
                }
                Section {
                    Text(isSpatialSpeed
                        ? "Keyframe at frame \(keyframe.frame) · Spatial Speed"
                        : "Keyframe at frame \(keyframe.frame) · \(["X", "Y", "Z", "W"][min(dimension, 3)])")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Keyframe Velocity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard let values = parsedValues else { return }
                        onSave(values.0, values.1, values.2, values.3)
                        dismiss()
                    }
                    .disabled(!canApply)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func velocityField(_ title: String, text: Binding<String>, suffix: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            Text(suffix)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
