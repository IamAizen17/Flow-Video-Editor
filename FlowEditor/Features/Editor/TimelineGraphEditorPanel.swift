import SwiftUI

struct TimelineGraphViewportState: Equatable {
    var zoom = 1.0
    var panX = 0.0
    var panY = 0.0
    var allowsOvershoot = false
    var selectedDimension = 0
}

struct TimelineGraphEditorPanel: View {
    private struct CurveSegment: Identifiable {
        let start: TimelineKeyframe
        let end: TimelineKeyframe
        var id: UUID { start.id }
    }

    private enum Handle: Equatable {
        case outgoing
        case incoming
    }

    private let onApply: ([TimelineKeyframe]) -> Void
    private let onPreviewChange: ([TimelineKeyframe]) -> Void
    private let onSelectionChange: (String, Set<UUID>) -> Void
    private let onClose: (() -> Void)?
    private let onHistoryTransactionChanged: (Bool) -> Void
    private let onSeekFrame: ((Int) -> Void)?
    private let backButtonTitle: String
    private let currentFrame: Int
    private let layerStartFrame: Int
    private let initialProperty: String?

    @Binding private var keyframes: [TimelineKeyframe]
    @Binding private var viewport: TimelineViewportModel
    @Binding private var curveViewportState: TimelineGraphViewportState
    @State private var selectedProperty: String
    @State private var selectedSegmentID: UUID?
    @State private var copiedCurve: (start: TimelineKeyframe, end: TimelineKeyframe)?
    @State private var handleTransaction = TimelineGestureTransaction<[TimelineKeyframe]>()
    @State private var activeHandle: Handle?
    @State private var handleDragOrigin: CGPoint?
    @State private var gestureArbiter = TimelineInteractionController()
    @State private var pinchStartZoom = 1.0
    @State private var isPinching = false
    @State private var dragTranslationX: CGFloat?
    @State private var dragTranslationY: CGFloat?

    init(
        keyframes: Binding<[TimelineKeyframe]>,
        currentFrame: Int = 0,
        frameRate: Int = 30,
        compositionDurationFrames: Int = 0,
        initialProperty: String? = nil,
        initialSelectedKeyframeIDs: Set<UUID> = [],
        layerStartFrame: Int = 0,
        viewport: Binding<TimelineViewportModel>,
        curveViewportState: Binding<TimelineGraphViewportState>,
        backButtonTitle: String = "Back to Move and Transform",
        onSeekFrame: ((Int) -> Void)? = nil,
        onPreviewChange: @escaping ([TimelineKeyframe]) -> Void = { _ in },
        onSelectionChange: @escaping (String, Set<UUID>) -> Void = { _, _ in },
        onClose: (() -> Void)? = nil,
        onHistoryTransactionChanged: @escaping (Bool) -> Void = { _ in },
        onApply: @escaping ([TimelineKeyframe]) -> Void
    ) {
        let sorted = TimelineKeyframeEditing.canonicalized(keyframes.wrappedValue)
        let property = initialProperty.flatMap { requested in
            sorted.contains(where: { $0.property == requested }) ? requested : nil
        } ?? sorted.first?.property ?? ""
        self.onApply = onApply
        self.onPreviewChange = onPreviewChange
        self.onSelectionChange = onSelectionChange
        self.onClose = onClose
        self.onHistoryTransactionChanged = onHistoryTransactionChanged
        self.onSeekFrame = onSeekFrame
        self.backButtonTitle = backButtonTitle
        self.currentFrame = max(currentFrame, 0)
        self.layerStartFrame = max(layerStartFrame, 0)
        self.initialProperty = initialProperty
        self._keyframes = keyframes
        self._viewport = viewport
        self._curveViewportState = curveViewportState
        self._selectedProperty = State(initialValue: property)
        let points = sorted.filter { $0.property == property }
        let selectedKey = points.first(where: { initialSelectedKeyframeIDs.contains($0.id) })
        let localFrame = viewport.wrappedValue.isConfigured
            ? TimelineKeyframeEditing.localFrame(
                compositionFrame: viewport.wrappedValue.playheadFrame,
                layerStartFrame: max(layerStartFrame, 0)
            )
            : TimelineKeyframeEditing.localFrame(
                compositionFrame: currentFrame,
                layerStartFrame: max(layerStartFrame, 0)
            )
        let containingIndex = points.lastIndex(where: { $0.frame <= localFrame }) ?? 0
        let currentSegmentIndex = min(containingIndex, max(points.count - 2, 0))
        let currentSegmentID = points.indices.contains(currentSegmentIndex) ? points[currentSegmentIndex].id : nil
        let selectedSegmentIndex = selectedKey.flatMap { key in
            points.firstIndex(where: { $0.id == key.id })
        }.map { min($0, max(points.count - 2, 0)) }
        let selectedSegment = selectedSegmentIndex.flatMap { points.indices.contains($0) ? points[$0].id : nil }
        self._selectedSegmentID = State(initialValue: selectedSegment ?? currentSegmentID)
    }

    private var propertyKeyframes: [TimelineKeyframe] {
        TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == selectedProperty })
    }

    private var segments: [CurveSegment] {
        let points = propertyKeyframes
        guard points.count > 1 else { return [] }
        return zip(points, points.dropFirst()).map { CurveSegment(start: $0.0, end: $0.1) }
    }

    private var selectedSegment: CurveSegment? {
        if let selectedSegmentID, let exact = segments.first(where: { $0.id == selectedSegmentID }) {
            return exact
        }
        if let index = segments.firstIndex(where: {
            Double(currentLocalFrame) >= Double($0.start.frame) && Double(currentLocalFrame) <= Double($0.end.frame)
        }) {
            return segments[index]
        }
        return segments.first
    }

    private var selectedSegmentIndex: Int {
        guard let selectedSegment else { return 0 }
        return segments.firstIndex(where: { $0.id == selectedSegment.id }) ?? 0
    }

    private func segmentStartID(for property: String) -> UUID? {
        let points = TimelineKeyframeEditing.canonicalized(keyframes.filter { $0.property == property })
        guard !points.isEmpty else { return nil }
        let containingIndex = points.lastIndex(where: { $0.frame <= currentLocalFrame }) ?? 0
        return points[min(containingIndex, max(points.count - 2, 0))].id
    }

    private var currentLocalFrame: Int {
        viewport.isConfigured
            ? TimelineKeyframeEditing.localFrame(compositionFrame: viewport.playheadFrame, layerStartFrame: layerStartFrame)
            : TimelineKeyframeEditing.localFrame(
                compositionFrame: currentFrame,
                layerStartFrame: layerStartFrame
            )
    }

    private var propertyNames: [String] {
        Array(Set(keyframes.map(\.property))).sorted()
    }

    private var dimensionCount: Int {
        max(propertyKeyframes.map { $0.values.count }.max() ?? 1, 1)
    }

    private var selectedPreset: TimelineEasingPreset {
        guard let segment = selectedSegment else { return .custom }
        if segment.start.isHold || segment.start.interpolation == .hold { return .hold }
        if let preset = segment.start.easingPreset { return preset }
        switch segment.start.legacyInterpolation {
        case .some(.linear): return .linear
        case .some(.easeIn): return .easeIn
        case .some(.easeOut): return .easeOut
        case .some(.easeInOut): return .easeInOut
        case .some(.hold): return .hold
        case .none: return .custom
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(FlowTheme.separator).frame(height: 1)
            if propertyKeyframes.count < 2 {
                emptyState
            } else {
                segmentBar
                curveWorkspace
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                presetBar
                footer
            }
        }
        .background(FlowTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.graphEditor.panel")
        .onAppear {
            curveViewportState.selectedDimension = min(
                max(curveViewportState.selectedDimension, 0),
                max(dimensionCount - 1, 0)
            )
            publishSelection()
        }
        .onChange(of: keyframes) { updated in
            guard selectedProperty.isEmpty,
                  let requested = initialProperty,
                  updated.contains(where: { $0.property == requested }) else { return }
            selectedProperty = requested
            selectedSegmentID = segmentStartID(for: requested)
        }
        .onChange(of: selectedProperty) { _ in
            curveViewportState.selectedDimension = 0
            selectedSegmentID = segmentStartID(for: selectedProperty)
            curveViewportState.zoom = 1
            curveViewportState.panX = 0
            curveViewportState.panY = 0
            publishSelection()
        }
        .onChange(of: selectedSegmentID) { _ in publishSelection() }
        .onDisappear { cancelActiveDrag() }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button(action: closePanel) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel(backButtonTitle)
            VStack(alignment: .leading, spacing: 2) {
                Text("Easing Curve")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(propertyDisplayName(selectedProperty))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: closePanel) {
                Text("Done")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FlowTheme.background)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(FlowTheme.accent, in: Capsule())
            }
            .accessibilityIdentifier("editor.graphEditor.done")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(FlowTheme.accent)
            Text("Add a second keyframe")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
            Text("An easing curve controls the transition between two adjacent keyframes.")
                .font(.system(size: 11))
                .foregroundStyle(FlowTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 230)
            Button(action: addKeyframeAtPlayhead) {
                Label("Add Keyframe", systemImage: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(FlowTheme.elevated, in: Capsule())
            }
            .disabled(selectedProperty.isEmpty)
            .accessibilityIdentifier("editor.graphEditor.addKeyframe")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(18)
    }

    private var segmentBar: some View {
        HStack(spacing: 7) {
            Menu {
                ForEach(propertyNames, id: \.self) { property in
                    Button(propertyDisplayName(property)) { selectedProperty = property }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(propertyDisplayName(selectedProperty))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
                .padding(.horizontal, 9)
                .frame(height: 29)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            }
            if dimensionCount > 1 && selectedSegment.map({ !isSpatialSegment($0) }) == true {
                HStack(spacing: 2) {
                    ForEach(0..<dimensionCount, id: \.self) { index in
                        Button(dimensionName(index)) { curveViewportState.selectedDimension = index }
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(curveViewportState.selectedDimension == index ? FlowTheme.background : FlowTheme.secondaryText)
                            .frame(width: 25, height: 25)
                            .background(curveViewportState.selectedDimension == index ? FlowTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .padding(2)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            }
            Button { selectSegment(offset: -1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 23, height: 25)
            }
            .disabled(selectedSegmentIndex == 0)
            Button { selectSegment(offset: 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 23, height: 25)
            }
            .disabled(selectedSegmentIndex >= segments.count - 1)
            Spacer(minLength: 0)
            if let segment = selectedSegment {
                Text("\(segment.start.frame) → \(segment.end.frame)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var curveWorkspace: some View {
        GeometryReader { geometry in
            let side = min(max(min(geometry.size.width - 74, geometry.size.height - 12), 110), 320)
            let plot = CGRect(
                x: max((geometry.size.width - side) / 2, 38),
                y: max((geometry.size.height - side) / 2, 4),
                width: side,
                height: side
            )
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 11)
                    .fill(FlowTheme.elevated)
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.8))
                    .frame(width: plot.width, height: plot.height)
                    .position(x: plot.midX, y: plot.midY)
                curveGrid(in: plot)
                if let segment = selectedSegment {
                    let controls = controlPoints(for: segment)
                    let p0 = plotPoint(x: 0, y: 0, in: plot)
                    let p3 = plotPoint(x: 1, y: 1, in: plot)
                    let p1 = plotPoint(x: controls.x1, y: controls.y1, in: plot)
                    let p2 = plotPoint(x: controls.x2, y: controls.y2, in: plot)
                    if canEditHandles(segment) {
                        Path { path in
                            path.move(to: p0)
                            path.addLine(to: p1)
                            path.move(to: p3)
                            path.addLine(to: p2)
                        }
                        .stroke(FlowTheme.secondaryText.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    curvePath(for: segment, in: plot)
                        .stroke(FlowTheme.accent, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                    if canEditHandles(segment) {
                        handle(p1, label: "OUT") { location in
                            updateHandle(.outgoing, location: location, in: plot)
                        }
                        handle(p2, label: "IN") { location in
                            updateHandle(.incoming, location: location, in: plot)
                        }
                    }
                    endpoint(p0, label: "0")
                    endpoint(p3, label: "1")
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if gestureArbiter.owner == nil {
                            _ = gestureArbiter.begin(.viewportPan)
                        }
                        guard gestureArbiter.owner == .viewportPan else { return }
                        let deltaX = value.translation.width - (dragTranslationX ?? value.translation.width)
                        let deltaY = value.translation.height - (dragTranslationY ?? value.translation.height)
                        curveViewportState.panX = min(max(curveViewportState.panX + Double(deltaX) / max(Double(plot.width), 1), -0.8), 0.8)
                        curveViewportState.panY = min(max(curveViewportState.panY - Double(deltaY) / max(Double(plot.height), 1), -0.8), 0.8)
                        dragTranslationX = value.translation.width
                        dragTranslationY = value.translation.height
                    }
                    .onEnded { _ in
                        _ = gestureArbiter.commit(.viewportPan)
                        dragTranslationX = nil
                        dragTranslationY = nil
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        if gestureArbiter.owner == nil {
                            _ = gestureArbiter.begin(.pinchZoom)
                        }
                        guard gestureArbiter.owner == .pinchZoom else { return }
                        if !isPinching {
                            pinchStartZoom = curveViewportState.zoom
                            isPinching = true
                        }
                        curveViewportState.zoom = min(max(pinchStartZoom * value, 1), 3.5)
                    }
                    .onEnded { _ in
                        if gestureArbiter.owner == .pinchZoom {
                            _ = gestureArbiter.commit(.pinchZoom)
                        }
                        isPinching = false
                        curveViewportState.panX = min(max(curveViewportState.panX, -0.5), 0.5)
                    }
            )
            .clipped()
            .coordinateSpace(name: "easingCurve")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var presetBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TimelineEasingPreset.allCases) { preset in
                    Button { applyPreset(preset) } label: {
                        Text(preset.title)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(selectedPreset == preset ? FlowTheme.background : FlowTheme.secondaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 27)
                            .background(selectedPreset == preset ? FlowTheme.accent : FlowTheme.elevated, in: Capsule())
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .accessibilityIdentifier("editor.graphEditor.preset.\(preset.rawValue)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                if let segment = selectedSegment {
                    copiedCurve = (start: segment.start, end: segment.end)
                }
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
            }
            .disabled(selectedSegment == nil)
            Button {
                pasteCurve(toAll: false)
            } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
                    .font(.system(size: 10, weight: .semibold))
            }
            .disabled(copiedCurve == nil || selectedSegment == nil)
            Button {
                pasteCurve(toAll: true)
            } label: {
                Label("Paste All", systemImage: "square.on.square")
                    .font(.system(size: 10, weight: .semibold))
            }
            .disabled(copiedCurve == nil || segments.isEmpty)
            Spacer(minLength: 2)
            Button {
                curveViewportState.zoom = 1
                curveViewportState.panX = 0
                curveViewportState.panY = 0
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("Fit easing curve")
            Menu {
                Toggle("Allow overshoot handles", isOn: $curveViewportState.allowsOvershoot)
                Divider()
                Button("Previous segment") { selectSegment(offset: -1) }
                Button("Next segment") { selectSegment(offset: 1) }
                Button("Add keyframe at playhead", action: addKeyframeAtPlayhead)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(FlowTheme.surface)
    }

    private func curveGrid(in rect: CGRect) -> some View {
        Canvas { context, size in
            for step in 0...4 {
                let fraction = CGFloat(step) / 4
                var vertical = Path()
                vertical.move(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.minY))
                vertical.addLine(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.maxY))
                context.stroke(vertical, with: .color(FlowTheme.separator.opacity(0.65)), lineWidth: 0.7)
                var horizontal = Path()
                horizontal.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * fraction))
                horizontal.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * fraction))
                context.stroke(horizontal, with: .color(FlowTheme.separator.opacity(0.65)), lineWidth: 0.7)
            }
            var diagonal = Path()
            diagonal.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            diagonal.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            context.stroke(diagonal, with: .color(FlowTheme.secondaryText.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .allowsHitTesting(false)
    }

    private func curvePath(for segment: CurveSegment, in rect: CGRect) -> Path {
        var path = Path()
        let start = plotPoint(x: 0, y: 0, in: rect)
        let end = plotPoint(x: 1, y: 1, in: rect)
        if let preset = segment.start.easingPreset, preset != .custom {
            for index in 0...96 {
                let t = Double(index) / 96
                let value = TimelineGraphEngine.easingValue(preset, progress: t)
                let point = plotPoint(x: t, y: value, in: rect)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        } else if segment.start.legacyInterpolation != nil || segment.start.isHold {
            for index in 0...96 {
                let t = Double(index) / 96
                let frame = Double(segment.start.frame) + Double(segment.end.frame - segment.start.frame) * t
                let progress: Double
                if isSpatialSegment(segment) {
                    progress = TimelineGraphEngine.spatialProgress(from: segment.start, to: segment.end, at: frame)
                } else {
                    let values = TimelineGraphEngine.evaluate(
                        keyframes: keyframes,
                        property: selectedProperty,
                        at: frame,
                        fallback: segment.start.values
                    )
                    let startValue = segment.start.values.indices.contains(curveViewportState.selectedDimension) ? segment.start.values[curveViewportState.selectedDimension] : 0
                    let endValue = segment.end.values.indices.contains(curveViewportState.selectedDimension) ? segment.end.values[curveViewportState.selectedDimension] : startValue
                    let currentValue = values.indices.contains(curveViewportState.selectedDimension) ? values[curveViewportState.selectedDimension] : startValue
                    progress = abs(endValue - startValue) > 0.0000001
                        ? (currentValue - startValue) / (endValue - startValue)
                        : t
                }
                let point = plotPoint(x: t, y: progress, in: rect)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        } else {
            let controls = controlPoints(for: segment)
            path.move(to: start)
            path.addCurve(
                to: end,
                control1: plotPoint(x: controls.x1, y: controls.y1, in: rect),
                control2: plotPoint(x: controls.x2, y: controls.y2, in: rect)
            )
        }
        return path
    }

    private func plotPoint(x: Double, y: Double, in rect: CGRect) -> CGPoint {
        let zoom = curveViewportState.zoom
        let displayX = (x - 0.5) * zoom + 0.5 + curveViewportState.panX
        let lowY = curveViewportState.allowsOvershoot ? -0.5 : 0.0
        let highY = curveViewportState.allowsOvershoot ? 1.5 : 1.0
        let normalizedY = (y - lowY) / (highY - lowY)
        let displayY = (normalizedY - 0.5) * zoom + 0.5 + curveViewportState.panY
        return CGPoint(
            x: rect.minX + CGFloat(displayX) * rect.width,
            y: rect.maxY - CGFloat(displayY) * rect.height
        )
    }

    private func curveCoordinates(_ point: CGPoint, in rect: CGRect) -> (x: Double, y: Double) {
        let displayX = Double((point.x - rect.minX) / max(rect.width, 1))
        let x = (displayX - 0.5 - curveViewportState.panX) / curveViewportState.zoom + 0.5
        let displayY = 1 - Double((point.y - rect.minY) / max(rect.height, 1))
        let normalizedY = (displayY - 0.5 - curveViewportState.panY) / curveViewportState.zoom + 0.5
        let lowY = curveViewportState.allowsOvershoot ? -0.5 : 0.0
        let highY = curveViewportState.allowsOvershoot ? 1.5 : 1.0
        let y = lowY + normalizedY * (highY - lowY)
        return (
            min(max(x, 0.001), 0.999),
            min(max(y, lowY), highY)
        )
    }

    private func endpoint(_ point: CGPoint, label: String) -> some View {
        Circle()
            .fill(FlowTheme.secondaryText)
            .frame(width: 7, height: 7)
            .overlay(alignment: .top) {
                Text(label)
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .offset(y: -11)
            }
            .position(point)
            .allowsHitTesting(false)
    }

    private func handle(_ point: CGPoint, label: String, onChange: @escaping (CGPoint) -> Void) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.001))
                .frame(width: 44, height: 44)
            Circle()
                .fill(.white)
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(FlowTheme.accent, lineWidth: 2))
                .overlay(alignment: .bottom) {
                    Text(label)
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .offset(y: 12)
                }
                .allowsHitTesting(false)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .position(point)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if activeHandle == nil {
                        beginHandleDrag(label == "OUT" ? .outgoing : .incoming)
                        guard activeHandle != nil else { return }
                        handleDragOrigin = CGPoint(
                            x: point.x + value.startLocation.x - 22,
                            y: point.y + value.startLocation.y - 22
                        )
                    }
                    guard let origin = handleDragOrigin else { return }
                    onChange(CGPoint(
                        x: origin.x + value.translation.width,
                        y: origin.y + value.translation.height
                    ))
                }
                .onEnded { _ in finishHandleDrag() }
        )
        .accessibilityLabel(label == "OUT" ? "Outgoing Bézier handle" : "Incoming Bézier handle")
        .accessibilityIdentifier(label == "OUT" ? "editor.graphEditor.handle.outgoing" : "editor.graphEditor.handle.incoming")
    }

    private func isSpatialSegment(_ segment: CurveSegment) -> Bool {
        TimelineGraphEngine.isSpatialProperty(segment.start.property)
            && TimelineGraphEngine.usesSpatialPath(from: segment.start, to: segment.end)
    }

    private func canEditHandles(_ segment: CurveSegment) -> Bool {
        if let preset = segment.start.easingPreset {
            switch preset {
            case .linear, .easeIn, .easeOut, .easeInOut, .custom:
                break
            default:
                return false
            }
        }
        guard !segment.start.isHold, segment.start.interpolation != .hold else { return false }
        return !isSpatialSegment(segment) || segment.start.legacyInterpolation == nil
    }

    private func controlPoints(for segment: CurveSegment) -> (x1: Double, y1: Double, x2: Double, y2: Double) {
        let span = Double(max(segment.end.frame - segment.start.frame, 1))
        if let preset = segment.start.easingPreset {
            switch preset {
            case .linear:
                return (1.0 / 3.0, 1.0 / 3.0, 2.0 / 3.0, 2.0 / 3.0)
            case .easeIn:
                return (0.42, 0.0, 1.0, 1.0)
            case .easeOut:
                return (0.0, 0.0, 0.58, 1.0)
            case .easeInOut:
                return (0.42, 0.0, 0.58, 1.0)
            default:
                break
            }
        }
        if isSpatialSegment(segment) {
            let bezier = TimelineGraphEngine.spatialProgressSegment(from: segment.start, to: segment.end)
            return (
                min(max((bezier.control1.time - Double(segment.start.frame)) / span, 0.001), 0.999),
                bezier.control1.value,
                min(max((bezier.control2.time - Double(segment.start.frame)) / span, 0.001), 0.999),
                bezier.control2.value
            )
        }
        let bezier = TimelineGraphEngine.bezierSegment(
            from: segment.start,
            to: segment.end,
            dimension: curveViewportState.selectedDimension,
            includeSpatialTangents: false
        )
        let startValue = segment.start.values.indices.contains(curveViewportState.selectedDimension) ? segment.start.values[curveViewportState.selectedDimension] : 0
        let endValue = segment.end.values.indices.contains(curveViewportState.selectedDimension) ? segment.end.values[curveViewportState.selectedDimension] : startValue
        let delta = endValue - startValue
        let y1 = abs(delta) > 0.0000001 ? (bezier.control1.value - startValue) / delta : 1.0 / 3.0
        let y2 = abs(delta) > 0.0000001 ? (bezier.control2.value - startValue) / delta : 2.0 / 3.0
        return (
            min(max((bezier.control1.time - Double(segment.start.frame)) / span, 0.001), 0.999),
            y1,
            min(max((bezier.control2.time - Double(segment.start.frame)) / span, 0.001), 0.999),
            y2
        )
    }

    private func updateHandle(_ handle: Handle, location: CGPoint, in rect: CGRect) {
        guard let segment = selectedSegment,
              let startIndex = keyframes.firstIndex(where: { $0.id == segment.start.id }),
              let endIndex = keyframes.firstIndex(where: { $0.id == segment.end.id }) else { return }
        let coordinates = curveCoordinates(location, in: rect)
        let span = Double(max(segment.end.frame - segment.start.frame, 1))
        let x1 = controlPoints(for: segment).x1
        let x2 = controlPoints(for: segment).x2
        let minDelta = 0.001
        let startValue = segment.start.values.indices.contains(curveViewportState.selectedDimension) ? segment.start.values[curveViewportState.selectedDimension] : 0
        let endValue = segment.end.values.indices.contains(curveViewportState.selectedDimension) ? segment.end.values[curveViewportState.selectedDimension] : startValue
        let delta = endValue - startValue
        let spatialDistance = sqrt(zip(segment.start.values, segment.end.values).reduce(0.0) { total, pair in
            let difference = pair.1 - pair.0
            return total + difference * difference
        })
        switch handle {
        case .outgoing:
            let nextX = min(coordinates.x, max(x2 - minDelta, minDelta))
            let dt = max(nextX * span, span * 0.001)
            if isSpatialSegment(segment) {
                keyframes[startIndex].setSpatialEase(
                    outgoingSpeed: coordinates.y * spatialDistance / dt,
                    outgoingInfluence: nextX
                )
            } else {
                keyframes[startIndex].setEase(
                    dimension: curveViewportState.selectedDimension,
                    outgoingSpeed: delta * coordinates.y / dt,
                    outgoingInfluence: nextX
                )
            }
        case .incoming:
            let nextX = max(coordinates.x, min(x1 + minDelta, 1 - minDelta))
            let dt = max((1 - nextX) * span, span * 0.001)
            if isSpatialSegment(segment) {
                keyframes[endIndex].setSpatialEase(
                    incomingSpeed: (1 - coordinates.y) * spatialDistance / dt,
                    incomingInfluence: 1 - nextX
                )
            } else {
                keyframes[endIndex].setEase(
                    dimension: curveViewportState.selectedDimension,
                    incomingSpeed: delta * (1 - coordinates.y) / dt,
                    incomingInfluence: 1 - nextX
                )
            }
        }
        keyframes[startIndex].easingPreset = nil
        keyframes[startIndex].isHold = false
        keyframes[startIndex].legacyInterpolation = nil
        selectedSegmentID = segment.start.id
        handleTransaction.updatePreview(keyframes)
        onPreviewChange(keyframes)
    }

    private func beginHandleDrag(_ handle: Handle) {
        guard activeHandle == nil, gestureArbiter.begin(.keyframeMove) else { return }
        guard handleTransaction.begin(with: keyframes) else {
            _ = gestureArbiter.cancel(.keyframeMove)
            return
        }
        activeHandle = handle
        onHistoryTransactionChanged(true)
    }

    private func finishHandleDrag() {
        guard activeHandle != nil, gestureArbiter.commit(.keyframeMove) else { return }
        let committed = handleTransaction.commit() ?? keyframes
        keyframes = committed
        activeHandle = nil
        handleDragOrigin = nil
        onHistoryTransactionChanged(false)
        onPreviewChange(committed)
    }

    private func cancelActiveDrag() {
        guard activeHandle != nil else { return }
        if let original = handleTransaction.cancel() {
            keyframes = original
            onPreviewChange(original)
        }
        activeHandle = nil
        handleDragOrigin = nil
        _ = gestureArbiter.cancel(.keyframeMove)
        onHistoryTransactionChanged(false)
    }

    private func applyPreset(_ preset: TimelineEasingPreset) {
        guard let segment = selectedSegment,
              let index = keyframes.firstIndex(where: { $0.id == segment.start.id }) else { return }
        onHistoryTransactionChanged(true)
        var updated = keyframes[index]
        updated.easeInSpeed = []
        updated.easeInInfluence = []
        updated.easeOutSpeed = []
        updated.easeOutInfluence = []
        updated.spatialEaseInSpeed = nil
        updated.spatialEaseInInfluence = nil
        updated.spatialEaseOutSpeed = nil
        updated.spatialEaseOutInfluence = nil
        updated.easingPreset = preset == .custom ? nil : preset
        updated.isHold = preset == .hold
        updated.legacyInterpolation = preset == .hold ? .hold : nil
        keyframes[index] = updated
        if preset == .custom,
           let endIndex = keyframes.firstIndex(where: { $0.id == segment.end.id }) {
            keyframes[endIndex].easeInSpeed = []
            keyframes[endIndex].easeInInfluence = []
            keyframes[endIndex].spatialEaseInSpeed = nil
            keyframes[endIndex].spatialEaseInInfluence = nil
        }
        onPreviewChange(keyframes)
        onHistoryTransactionChanged(false)
    }

    private func pasteCurve(toAll: Bool) {
        guard let copiedCurve else { return }
        let targetSegments = toAll ? segments : selectedSegment.map { [$0] } ?? []
        guard !targetSegments.isEmpty else { return }
        onHistoryTransactionChanged(true)
        for segment in targetSegments {
            keyframes = TimelineKeyframeEditing.applyingEasingCurve(
                from: copiedCurve.start,
                to: copiedCurve.end,
                in: keyframes,
                targetStartID: segment.start.id,
                targetEndID: segment.end.id
            )
        }
        onPreviewChange(keyframes)
        onHistoryTransactionChanged(false)
    }

    private func addKeyframeAtPlayhead() {
        guard !selectedProperty.isEmpty else { return }
        let fallback = propertyKeyframes.first?.values ?? [0]
        let targetFrame = propertyKeyframes.count == 1 && propertyKeyframes.first?.frame == currentLocalFrame
            ? (currentLocalFrame == Int.max ? Int.max : currentLocalFrame + 1)
            : currentLocalFrame
        onHistoryTransactionChanged(true)
        keyframes = TimelineGraphEngine.addKeyframe(
            keyframes,
            property: selectedProperty,
            frame: targetFrame,
            value: TimelineKeyframeValue(property: selectedProperty, components: TimelineGraphEngine.evaluate(
                keyframes: keyframes,
                property: selectedProperty,
                at: Double(targetFrame),
                fallback: fallback
            )),
            interpolation: .easeInOut
        )
        let points = propertyKeyframes
        if let index = points.firstIndex(where: { $0.frame == targetFrame }), index > 0 {
            selectedSegmentID = points[index - 1].id
        } else {
            selectedSegmentID = segments.first?.id
        }
        onSeekFrame?(TimelineKeyframeEditing.compositionFrame(localFrame: targetFrame, layerStartFrame: layerStartFrame))
        onPreviewChange(keyframes)
        onHistoryTransactionChanged(false)
    }

    private func selectSegment(offset: Int) {
        guard !segments.isEmpty else { return }
        let index = selectedSegmentIndex
        let next = min(max(index + offset, 0), segments.count - 1)
        selectedSegmentID = segments[next].id
        onSeekFrame?(TimelineKeyframeEditing.compositionFrame(localFrame: segments[next].start.frame, layerStartFrame: layerStartFrame))
    }

    private func publishSelection() {
        guard let segment = selectedSegment else {
            onSelectionChange(selectedProperty, [])
            return
        }
        onSelectionChange(selectedProperty, [segment.start.id, segment.end.id])
    }

    private func closePanel() {
        cancelActiveDrag()
        onApply(keyframes)
        if let onClose { onClose() }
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
}
