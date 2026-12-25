import SwiftUI

struct ShapeSettingsPanel: View {
    let initialShape: TimelineShape
    let onPreviewChange: (TimelineShape) -> Void
    let onCancel: () -> Void
    let onClose: (() -> Void)?
    let onApply: (TimelineShape) -> Void
    let currentFrame: Int
    let frameRate: Int
    let layerStartFrame: Int
    @Binding private var viewport: TimelineViewportModel
    let onSeekFrame: (Int) -> Void

    @State private var shape: TimelineShape
    @State private var strokeEnabled: Bool
    @State private var strokeColor: String
    @State private var trimEnabled: Bool
    @State private var trimStart: Double
    @State private var trimEnd: Double
    @State private var trimOffset: Double
    @State private var showingTrimGraph = false
    @State private var trimKeyframes: [TimelineKeyframe]
    @State private var trimGraphViewportState = TimelineGraphViewportState()
    @State private var selectedTab = "geometry"
    @Environment(\.dismiss) private var dismiss

    init(
        shape: TimelineShape,
        currentFrame: Int = 0,
        frameRate: Int = 30,
        layerStartFrame: Int = 0,
        viewport: Binding<TimelineViewportModel>,
        onSeekFrame: @escaping (Int) -> Void = { _ in },
        onPreviewChange: @escaping (TimelineShape) -> Void = { _ in },
        onCancel: @escaping () -> Void = {},
        onClose: (() -> Void)? = nil,
        onApply: @escaping (TimelineShape) -> Void
    ) {
        self.initialShape = shape
        self.currentFrame = max(currentFrame, 0)
        self.frameRate = TimelineTimebase.normalizedFrameRate(frameRate)
        self.layerStartFrame = max(layerStartFrame, 0)
        self._viewport = viewport
        self.onSeekFrame = onSeekFrame
        self.onPreviewChange = onPreviewChange
        self.onCancel = onCancel
        self.onClose = onClose
        self.onApply = onApply
        let trim = shape.operators?.first(where: { $0.kind == .trimPaths })
        _shape = State(initialValue: shape)
        _strokeEnabled = State(initialValue: shape.strokeHex != nil && shape.strokeWidth > 0)
        _strokeColor = State(initialValue: shape.strokeHex ?? "#FFFFFF")
        _trimEnabled = State(initialValue: trim?.isEnabled ?? false)
        _trimStart = State(initialValue: trim?.startPercent ?? 0)
        _trimEnd = State(initialValue: trim?.endPercent ?? 100)
        _trimOffset = State(initialValue: trim?.offsetPercent ?? 0)
        _trimKeyframes = State(initialValue: trim?.keyframes ?? [])
    }

    private var tabs: [FlowPropertyPanelTab] {
        [
            FlowPropertyPanelTab(id: "geometry", title: "Size", symbol: "aspectratio"),
            FlowPropertyPanelTab(id: "fill", title: "Fill", symbol: "paintpalette"),
            FlowPropertyPanelTab(id: "stroke", title: "Stroke", symbol: "pencil.tip.crop.circle"),
            FlowPropertyPanelTab(id: "trim", title: "Trim", symbol: "scissors")
        ]
    }

    private var actions: [FlowPropertyPanelAction] {
        [
            FlowPropertyPanelAction(id: "stroke", title: strokeEnabled ? "Stroke On" : "Stroke Off",
                symbol: "pencil.tip.crop.circle", isActive: strokeEnabled, action: { strokeEnabled.toggle() }),
            FlowPropertyPanelAction(id: "trim", title: trimEnabled ? "Trim On" : "Trim Off",
                symbol: "scissors", isActive: trimEnabled, action: { trimEnabled.toggle() }),
            FlowPropertyPanelAction(id: "reset", title: "Reset", symbol: "arrow.counterclockwise",
                action: { shape = initialShape })
        ]
    }

    private var readouts: [FlowPropertyPanelReadout] {
        [
            FlowPropertyPanelReadout(id: "width", title: "Width", value: "\(shape.width.formatted()) px"),
            FlowPropertyPanelReadout(id: "height", title: "Height", value: "\(shape.height.formatted()) px")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                FlowActionButton(title: "Cancel", appearance: .secondary, height: 34) {
                    onCancel()
                    closePanel()
                }
                Spacer()
                Text("Edit Shape")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FlowTheme.primaryText)
                Spacer()
                FlowActionButton(title: "Apply", appearance: .primary, height: 34) {
                    let result = makeEditedShape()
                    onPreviewChange(result)
                    onApply(result)
                    dismiss()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Rectangle().fill(FlowTheme.separator).frame(height: 1)

            FlowPropertyPanel(
                title: shape.kind.title,
                readouts: readouts,
                tabs: tabs,
                selectedTab: $selectedTab,
                actions: actions
            ) {
                panelContent
            }
        }
        .background(FlowTheme.background.ignoresSafeArea())
        .onChange(of: shape) { _ in emitPreview() }
        .onChange(of: strokeEnabled) { _ in emitPreview() }
        .onChange(of: strokeColor) { _ in emitPreview() }
        .onChange(of: trimEnabled) { _ in emitPreview() }
        .onChange(of: trimStart) { _ in emitPreview() }
        .onChange(of: trimEnd) { _ in emitPreview() }
        .onChange(of: trimOffset) { _ in emitPreview() }
        .onChange(of: trimKeyframes) { _ in emitPreview() }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingTrimGraph) {
            TimelineGraphEditorPanel(
                keyframes: $trimKeyframes,
                currentFrame: currentFrame,
                frameRate: frameRate,
                initialProperty: "trimStart",
                layerStartFrame: layerStartFrame,
                viewport: $viewport,
                curveViewportState: $trimGraphViewportState,
                onSeekFrame: onSeekFrame,
                onPreviewChange: { updated in trimKeyframes = updated },
                onApply: { updated in trimKeyframes = updated }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var panelContent: some View {
        switch selectedTab {
        case "geometry":
            ScrollView {
                VStack(spacing: 14) {
                    FlowRulerSlider(title: "Width", value: $shape.width, range: 20...2_000, step: 1, suffix: " px")
                    FlowRulerSlider(title: "Height", value: $shape.height, range: 20...2_000, step: 1, suffix: " px")
                    if shape.kind == .roundedRectangle {
                        FlowRulerSlider(title: "Corner Radius", value: $shape.cornerRadius, range: 0...500, step: 1, suffix: " px")
                    }
                }
            }
        case "fill":
            FlowColorPicker(title: "Fill", hex: $shape.fillHex)
        case "stroke":
            if strokeEnabled {
                ScrollView {
                    VStack(spacing: 14) {
                        FlowColorPicker(title: "Stroke Colour", hex: $strokeColor)
                        FlowRulerSlider(title: "Stroke Width", value: $shape.strokeWidth, range: 0...80, step: 0.5, suffix: " px")
                    }
                }
            } else {
                emptyState("Stroke is disabled")
            }
        default:
            if trimEnabled {
                ScrollView {
                    VStack(spacing: 12) {
                        FlowRulerSlider(title: "Start", value: $trimStart, range: 0...100, step: 0.1, suffix: "%")
                        FlowRulerSlider(title: "End", value: $trimEnd, range: 0...100, step: 0.1, suffix: "%")
                        FlowRulerSlider(title: "Offset", value: $trimOffset, range: -100...100, step: 0.1, suffix: "%")
                        HStack(spacing: 10) {
                            Button {
                                if trimKeyframes.isEmpty, currentFrame > 0 {
                                    trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimStart", frame: 0, values: [trimStart])
                                    trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimEnd", frame: 0, values: [trimEnd])
                                    trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimOffset", frame: 0, values: [trimOffset])
                                }
                                trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimStart", frame: currentFrame, values: [trimStart])
                                trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimEnd", frame: currentFrame, values: [trimEnd])
                                trimKeyframes = TimelineGraphEngine.addKeyframe(trimKeyframes, property: "trimOffset", frame: currentFrame, values: [trimOffset])
                                showingTrimGraph = true
                            } label: {
                                Label("Add Operator Keyframe", systemImage: "plus.diamond")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(FlowTheme.accent)
                            if !trimKeyframes.isEmpty {
                                Button("Graph") { showingTrimGraph = true }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            } else {
                emptyState("Trim Paths is disabled")
            }
        }
    }

    private func closePanel() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func makeEditedShape() -> TimelineShape {
        var updated = shape
        updated.strokeHex = strokeEnabled ? strokeColor : nil
        if !strokeEnabled { updated.strokeWidth = 0 }
        var operators = updated.operators ?? []
        if trimEnabled {
            var trim = operators.first(where: { $0.kind == .trimPaths }) ?? TimelineShapeOperator(kind: .trimPaths)
            trim.isEnabled = true
            trim.startPercent = min(max(trimStart, 0), 100)
            trim.endPercent = min(max(trimEnd, 0), 100)
            trim.offsetPercent = trimOffset.isFinite ? trimOffset : 0
            trim.keyframes = trimKeyframes.isEmpty ? nil : trimKeyframes
            if let index = operators.firstIndex(where: { $0.kind == .trimPaths }) {
                operators[index] = trim
            } else {
                operators.append(trim)
            }
        } else {
            operators.removeAll { $0.kind == .trimPaths }
        }
        updated.operators = operators.isEmpty ? nil : operators
        return updated
    }

    private func emitPreview() {
        onPreviewChange(makeEditedShape())
    }

    private func emptyState(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "circle.slash")
                .font(.system(size: 22))
                .foregroundStyle(FlowTheme.secondaryText)
            Text(message)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
