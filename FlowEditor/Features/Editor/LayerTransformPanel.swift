import SwiftUI
import UIKit

@MainActor
private enum TimelineTransformClipboard {
    static var transform: TimelineTransform?
    static var properties: [String: [Double]] = [:]
}

struct LayerTransformPanel: View {
    @State private var initialTransform: TimelineTransform
    private let externalTransform: TimelineTransform
    private let externalKeyframes: [TimelineKeyframe]
    let layerName: String
    let compositionSize: CGSize
    let sourceSize: CGSize
    let currentFrame: Int
    let frameRate: Int
    let layerStartFrame: Int
    @Binding private var viewport: TimelineViewportModel
    let onSeekFrame: (Int) -> Void
    let onPreviewChange: (TimelineTransform, [TimelineKeyframe]) -> Void
    let onAnchorPointChange: (CGPoint?) -> Void
    let anchorPointResolver: ((TimelineTransform, [TimelineKeyframe]) -> CGPoint?)?
    let onClose: (() -> Void)?
    let onApply: (TimelineTransform, [TimelineKeyframe]) -> Void
    let onHistoryTransactionChanged: (Bool) -> Void

    @AppStorage("flow.animation.autoKeyframe") private var autoKeyframeEnabled = false
    @AppStorage("flow.editing.trackpadSnapping") private var trackpadSnappingEnabled = true
    @FocusState private var isReadoutFocused: Bool
    @State private var editingReadoutID: String?
    @State private var readoutInput = ""
    @State private var committedTransform: TimelineTransform
    @State private var keyframes: [TimelineKeyframe]
    @State private var transform: TimelineTransform
    @State private var lastPreviewedTransform: TimelineTransform
    @State private var suppressNextTransformPreview = false
    @State private var hasUserEdits = false
    @State private var selectedTab = "move"
    @State private var scaleLinked = true
    @State private var skewLinked = false
    @State private var showingGraphEditor = false
    @Binding private var graphViewportState: TimelineGraphViewportState
    @State private var useRotationDial = false
    @State private var lastMoveTapTime: TimeInterval?
    @State private var moveTapStartedInAnchor = false
    @State private var didCommit = false
    @State private var isHistoryTransactionOpen = false
    @Environment(\.dismiss) private var dismiss

    init(
        transform: TimelineTransform,
        keyframes: [TimelineKeyframe],
        currentFrame: Int,
        frameRate: Int = 30,
        layerStartFrame: Int = 0,
        viewport: Binding<TimelineViewportModel>,
        graphViewportState: Binding<TimelineGraphViewportState>,
        onSeekFrame: @escaping (Int) -> Void = { _ in },
        compositionSize: CGSize,
        layerName: String = "Layer",
        sourceSize: CGSize? = nil,
        onPreviewChange: @escaping (TimelineTransform, [TimelineKeyframe]) -> Void = { _, _ in },
        onAnchorPointChange: @escaping (CGPoint?) -> Void = { _ in },
        anchorPointResolver: ((TimelineTransform, [TimelineKeyframe]) -> CGPoint?)? = nil,
        onClose: (() -> Void)? = nil,
        onHistoryTransactionChanged: @escaping (Bool) -> Void = { _ in },
        onApply: @escaping (TimelineTransform, [TimelineKeyframe]) -> Void
    ) {
        _initialTransform = State(initialValue: transform)
        self.externalTransform = transform
        self.externalKeyframes = keyframes
        self.layerName = layerName
        self.compositionSize = compositionSize
        self.sourceSize = sourceSize ?? compositionSize
        self.currentFrame = max(currentFrame, 0)
        self.frameRate = min(max(frameRate, 1), 240)
        self.layerStartFrame = max(layerStartFrame, 0)
        self._viewport = viewport
        self._graphViewportState = graphViewportState
        self.onSeekFrame = onSeekFrame
        self.onPreviewChange = onPreviewChange
        self.onAnchorPointChange = onAnchorPointChange
        self.anchorPointResolver = anchorPointResolver
        self.onClose = onClose
        self.onApply = onApply
        self.onHistoryTransactionChanged = onHistoryTransactionChanged
        _committedTransform = State(initialValue: transform)
        _transform = State(initialValue: transform)
        _keyframes = State(initialValue: keyframes)
        _lastPreviewedTransform = State(initialValue: transform)
        _scaleLinked = State(initialValue: abs(transform.scaleX - transform.scaleY) < 0.0001)
    }

    private let tabs = [
        FlowPropertyPanelTab(id: "move", title: "Move", symbol: "move.3d"),
        FlowPropertyPanelTab(id: "rotate", title: "Rotate", symbol: "rotate.3d"),
        FlowPropertyPanelTab(id: "scale", title: "Scale", symbol: "arrow.up.left.and.arrow.down.right"),
        FlowPropertyPanelTab(id: "skew", title: "Skew", symbol: "skew")
    ]

    private var activeProperty: String? {
        switch selectedTab {
        case "move": return "position"
        case "rotate": return "rotation"
        case "scale": return "scale"
        case "skew": return "skew"
        case "anchor": return "anchor"
        default: return nil
        }
    }

    private var activeValues: [Double] {
        switch selectedTab {
        case "move": return [transform.positionX, transform.positionY]
        case "rotate": return [transform.rotation]
        case "scale": return [transform.scaleX, transform.scaleY]
        case "skew": return [transform.skewX, transform.skewY]
        case "anchor": return [transform.anchorX, transform.anchorY]
        default: return []
        }
    }

    private var activeTitle: String {
        selectedTab == "anchor" ? "Anchor" : (tabs.first(where: { $0.id == selectedTab })?.title ?? "Transform")
    }

    private var readouts: [FlowPropertyPanelReadout] {
        switch selectedTab {
        case "move": return [readout("X", transform.positionX, " px"), readout("Y", transform.positionY, " px"), FlowPropertyPanelReadout(id: "z", title: "Z", value: "NO 3D")]
        case "rotate": return [readout("ROTATION", transform.rotation, "°")]
        case "scale":
            return scaleLinked
                ? [readout("UNIFORM SCALE", transform.scaleX, "%")]
                : [readout("X SCALE", transform.scaleX, "%"), readout("Y SCALE", transform.scaleY, "%")]
        case "skew": return [readout("X SKEW", transform.skewX, "°"), readout("Y SKEW", transform.skewY, "°")]
        case "anchor": return [readout("ANCHOR X", transform.anchorX, ""), readout("ANCHOR Y", transform.anchorY, "")]
        default: return []
        }
    }

    var body: some View {
        ZStack {
            transformPanel
                .opacity(showingGraphEditor ? 0 : 1)
                .allowsHitTesting(!showingGraphEditor)
                .accessibilityHidden(showingGraphEditor)
            graphEditor
                .id(activeProperty ?? "none")
                .opacity(showingGraphEditor ? 1 : 0)
                .allowsHitTesting(showingGraphEditor)
                .accessibilityHidden(!showingGraphEditor)
        }
        .background(FlowTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(showingGraphEditor ? "editor.graphEditor.panelHost" : "editor.layerTransform.panel")
        .onChange(of: externalTransform, perform: { updated in
            guard updated != transform else { return }
            suppressNextTransformPreview = true
            transform = updated
            committedTransform = updated
            lastPreviewedTransform = updated
            scaleLinked = abs(updated.scaleX - updated.scaleY) < 0.0001
            hasUserEdits = true
            didCommit = false
        })
        .onChange(of: externalKeyframes, perform: { updated in
            guard updated != keyframes else { return }
            keyframes = updated
            refreshTransformFromKeyframes()
            updateAnchorPointOverlay(for: transform, keyframes: updated)
            hasUserEdits = true
            didCommit = false
        })
        .onChange(of: transform, perform: { updated in
            if suppressNextTransformPreview {
                suppressNextTransformPreview = false
                updateAnchorPointOverlay(for: updated)
                return
            }
            applyTransformChange(updated)
        })
        .onChange(of: selectedTab, perform: { _ in
            if editingReadoutID != nil { commitReadoutInput() }
            if !showingGraphEditor {
                graphSelectedProperty = activeProperty
                graphSelectedKeyframeIDs = []
            }
            updateAnchorPointOverlay(for: transform)
        })
        .onChange(of: isReadoutFocused, perform: { focused in
            if !focused, editingReadoutID != nil { commitReadoutInput() }
        })
        .onChange(of: currentFrame, perform: { _ in
            refreshTransformFromKeyframes()
            updateAnchorPointOverlay(for: transform)
        })
        .onAppear {
            refreshTransformFromKeyframes()
            updateAnchorPointOverlay(for: transform)
        }
        .onDisappear {
            commitChanges()
            onAnchorPointChange(nil)
        }
        .preferredColorScheme(.dark)
    }

    private var transformPanel: some View {
        VStack(spacing: 0) {
            header
            modeTabs
            valueDisplay
            Rectangle().fill(FlowTheme.separator).frame(height: 1)
            HStack(spacing: 8) {
                utilityRail
                ZStack(alignment: .topTrailing) {
                    controlSurface
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                    transformOptionsMenu
                        .padding(6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var graphEditor: some View {
        TimelineGraphEditorPanel(
            keyframes: $keyframes,
            currentFrame: TimelineKeyframeEditing.compositionFrame(localFrame: currentFrame, layerStartFrame: layerStartFrame),
            frameRate: frameRate,
            initialProperty: activeProperty,
            viewport: $viewport,
            curveViewportState: $graphViewportState,
            onSeekFrame: { compositionFrame in
                onSeekFrame(TimelineKeyframeEditing.localFrame(
                    compositionFrame: compositionFrame,
                    layerStartFrame: layerStartFrame
                ))
            },
            onPreviewChange: { updated in
                keyframes = updated
                refreshTransformFromKeyframes()
                hasUserEdits = true
                didCommit = false
                onPreviewChange(committedTransform, keyframes)
                updateAnchorPointOverlay(for: transform)
            },
            onSelectionChange: { property, ids in
                graphSelectedProperty = property
                graphSelectedKeyframeIDs = ids
                switch property {
                case "position": selectedTab = "move"
                case "rotation": selectedTab = "rotate"
                case "scale": selectedTab = "scale"
                case "skew": selectedTab = "skew"
                case "anchor": selectedTab = "anchor"
                default: break
                }
            },
            onClose: { showingGraphEditor = false },
            onHistoryTransactionChanged: { editing in
                if editing {
                    beginHistoryTransactionIfNeeded()
                } else {
                    endHistoryTransaction()
                }
            },
            onApply: { updated in
                keyframes = updated
                refreshTransformFromKeyframes()
                hasUserEdits = true
                didCommit = false
                onPreviewChange(committedTransform, keyframes)
                onApply(committedTransform, keyframes)
                updateAnchorPointOverlay(for: transform)
            }
        )
    }

    private var header: some View {
        ZStack {
            VStack(spacing: 1) {
                Text(layerName.uppercased())
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(0.7)
                    .foregroundStyle(FlowTheme.accent)
                    .lineLimit(1)
                Text("MOVE & TRANSFORM")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.9)
                    .foregroundStyle(FlowTheme.primaryText)
            }
            HStack {
                Button(action: closePanel) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .frame(width: 36, height: 34)
                }
                .accessibilityLabel("Close transform panel")
                Spacer()
                Button(action: closePanel) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(FlowTheme.accent)
                        .frame(width: 36, height: 34)
                }
                .accessibilityLabel("Finish transform editing")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(FlowTheme.background)
    }

    private var valueDisplay: some View {
        HStack(spacing: 0) {
            ForEach(readouts) { item in
                VStack(spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .tracking(0.7)
                        .foregroundStyle(FlowTheme.subtleText)
                    if editingReadoutID == item.id {
                        HStack(spacing: 3) {
                            TextField("Value", text: $readoutInput)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                                .keyboardType(.numbersAndPunctuation)
                                .textFieldStyle(.plain)
                                .focused($isReadoutFocused)
                                .submitLabel(.done)
                                .onSubmit(commitReadoutInput)
                                .accessibilityLabel("\(item.title) value")
                            Button(action: commitReadoutInput) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(FlowTheme.accent)
                            }
                            .buttonStyle(FlowEditorControlButtonStyle())
                            .accessibilityLabel("Apply \(item.title)")
                        }
                    } else if item.id == "z" {
                        HStack(spacing: 3) {
                            Text(item.value)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(FlowTheme.subtleText)
                            Image(systemName: "lock.fill")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(FlowTheme.subtleText)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Z position unavailable. Flow currently supports 2D transforms only.")
                    } else {
                        Button { beginEditingReadout(item.id) } label: {
                            Text(item.value)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FlowTheme.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .accessibilityLabel("Edit \(item.title), \(item.value)")
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(FlowTheme.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 0.7) }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onEnded { gesture in
                    if isReadoutFocused && gesture.translation.height > 12 {
                        commitReadoutInput()
                    }
                }
        )
    }

    private var utilityRail: some View {
        VStack(spacing: 13) {
            railAction(keyframeActionTitle, symbol: keyframeActionSymbol, active: keyframeState != .staticValue) { toggleCurrentAnimation() }
                .accessibilityLabel("Keyframe state: \(keyframeActionTitle)")
                .accessibilityHint(keyframeState == .keyed ? "Remove the keyframe at the current frame." : "Add a keyframe for the selected transform property.")
            railAction("Graph", symbol: "chart.xyaxis.line", active: false) { openGraphEditor() }
                .accessibilityIdentifier("editor.layerTransform.graph")
            Spacer(minLength: 0)
        }
        .frame(width: 58)
        .padding(.top, 4)
    }

    private var transformOptionsMenu: some View {
        Menu {
            Button("Copy \(activeTitle)") { copyCurrentProperty() }
            Button("Paste \(activeTitle)") { pasteCurrentProperty() }
                .disabled(TimelineTransformClipboard.properties[activeProperty ?? ""] == nil)
            Button(trackpadSnappingEnabled ? "Disable Trackpad Snapping" : "Enable Trackpad Snapping") {
                trackpadSnappingEnabled.toggle()
            }
            Button("Copy All Transform") { TimelineTransformClipboard.transform = transform }
            Button("Paste All Transform") {
                if let copied = TimelineTransformClipboard.transform {
                    transform = copied
                    scaleLinked = abs(copied.scaleX - copied.scaleY) < 0.0001
                }
            }
            .disabled(TimelineTransformClipboard.transform == nil)
            if selectedTab == "scale" {
                Button("Fit to Comp") { setScaleMode(.fit) }
                Button("Stretch to Comp") { setScaleMode(.stretch) }
                Button("Fill to Comp") { setScaleMode(.fill) }
            }
            Button("Reset Current Property", role: .destructive) { resetCurrentProperty() }
            Button("Reset All Transform", role: .destructive) {
                transform = .identity
                scaleLinked = true
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(FlowTheme.secondaryText)
                .frame(width: 34, height: 34)
                .background(FlowTheme.elevated, in: Circle())
                .overlay(Circle().stroke(FlowTheme.separator, lineWidth: 0.8))
                .contentShape(Circle())
        }
        .accessibilityLabel("More transform settings")
    }

    private var keyframeState: TimelineKeyframeAnimationState {
        guard let property = activeProperty else { return .staticValue }
        return TimelineKeyframeAnimationState.resolve(
            keyframes: keyframes,
            property: property,
            frame: currentFrame
        )
    }

    private var keyframeActionTitle: String {
        switch keyframeState {
        case .staticValue: return "Add Key"
        case .interpolated: return "Animated"
        case .keyed: return "Keyed"
        }
    }

    private var keyframeActionSymbol: String {
        keyframeState == .keyed ? "diamond.fill" : "diamond"
    }

    private func railAction(_ title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                Text(title.uppercased())
                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(active ? FlowTheme.accent : FlowTheme.secondaryText)
            .frame(width: 40, height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }

    private var modeTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs) { tab in
                    Button {
                        if tab.id == "move" {
                            let now = ProcessInfo.processInfo.systemUptime
                            if let lastMoveTapTime, now - lastMoveTapTime < 0.32 {
                                selectedTab = moveTapStartedInAnchor ? "move" : "anchor"
                                self.lastMoveTapTime = nil
                            } else {
                                moveTapStartedInAnchor = selectedTab == "anchor"
                                selectedTab = "move"
                                lastMoveTapTime = now
                            }
                        } else {
                            selectedTab = tab.id
                            lastMoveTapTime = nil
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.symbol).font(.system(size: 11, weight: .semibold))
                            Text(tab.title.uppercased())
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .foregroundStyle(selectedTab == tab.id || (tab.id == "move" && selectedTab == "anchor") ? FlowTheme.accent : FlowTheme.secondaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 31)
                        .background(
                            selectedTab == tab.id || (tab.id == "move" && selectedTab == "anchor")
                                ? FlowTheme.accent.opacity(0.12) : FlowTheme.surface,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(selectedTab == tab.id || (tab.id == "move" && selectedTab == "anchor") ? FlowTheme.accent.opacity(0.55) : FlowTheme.separator, lineWidth: 0.7)
                        }
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(FlowTheme.background)
    }

    @ViewBuilder
    private var controlSurface: some View {
        switch selectedTab {
        case "move":
            FlowTrackpad(
                x: $transform.positionX,
                y: $transform.positionY,
                xRange: -Double(compositionSize.width)...Double(compositionSize.width),
                yRange: -Double(compositionSize.height)...Double(compositionSize.height),
                snappingEnabled: trackpadSnappingEnabled,
                snapStep: 5,
                onEditingChanged: { editing in
                    handleControlEditing(editing, property: "position", values: [transform.positionX, transform.positionY])
                }
            )
        case "anchor":
            FlowTrackpad(
                x: $transform.anchorX,
                y: $transform.anchorY,
                xRange: 0...1,
                yRange: 0...1,
                snappingEnabled: false,
                onEditingChanged: { editing in
                    handleControlEditing(editing, property: "anchor", values: [transform.anchorX, transform.anchorY])
                }
            )
        case "rotate":
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    controlStyleButton("SLIDER", active: !useRotationDial) { useRotationDial = false }
                    controlStyleButton("DIAL", active: useRotationDial) { useRotationDial = true }
                }
                if useRotationDial {
                    FlowRotationDial(value: $transform.rotation, range: -360...360) { editing in
                        handleControlEditing(editing, property: "rotation", values: [transform.rotation])
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    FlowRulerSlider(
                        title: "Rotation",
                        value: $transform.rotation,
                        range: -360...360,
                        step: 0.1,
                        suffix: "°",
                        onEditingChanged: { editing in
                            handleControlEditing(editing, property: "rotation", values: [transform.rotation])
                        }
                    )
                }
            }
        case "scale":
            FlowPairedRulerSlider(
                title: "Scale",
                firstTitle: "X Scale",
                secondTitle: "Y Scale",
                firstValue: $transform.scaleX,
                secondValue: $transform.scaleY,
                range: 0...800,
                step: 0.1,
                suffix: "%",
                isLinked: $scaleLinked,
                onEditingChanged: { editing in
                    handleControlEditing(editing, property: "scale", values: [transform.scaleX, transform.scaleY])
                }
            )
        case "skew":
            FlowPairedRulerSlider(
                title: "Skew",
                firstTitle: "Horizontal",
                secondTitle: "Vertical",
                firstValue: $transform.skewX,
                secondValue: $transform.skewY,
                range: -80...80,
                step: 0.1,
                suffix: "°",
                isLinked: $skewLinked,
                onEditingChanged: { editing in
                    handleControlEditing(editing, property: "skew", values: [transform.skewX, transform.skewY])
                }
            )
        default:
            EmptyView()
        }
    }

    private func controlStyleButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(active ? FlowTheme.accent : FlowTheme.secondaryText)
                .padding(.horizontal, 10)
                .frame(height: 25)
                .background(active ? FlowTheme.accent.opacity(0.13) : FlowTheme.elevated, in: Capsule())
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }

    private func updateAnchorPointOverlay(for value: TimelineTransform, keyframes overlayKeyframes: [TimelineKeyframe]? = nil) {
        guard selectedTab == "anchor" else { onAnchorPointChange(nil); return }
        let point = anchorPointResolver?(value, overlayKeyframes ?? keyframes)
            ?? TimelineTransformOverlayGeometry.normalizedAnchorPoint(for: value, compositionSize: compositionSize)
        onAnchorPointChange(point)
    }


    private func closePanel() {
        if editingReadoutID != nil { commitReadoutInput() }
        isReadoutFocused = false
        commitChanges()
        onAnchorPointChange(nil)
        if let onClose { onClose() } else { dismiss() }
    }

    private func applyTransformChange(_ updated: TimelineTransform) {
        guard updated != lastPreviewedTransform else { return }
        beginHistoryTransactionIfNeeded()
        let mutation = TimelineTransformMutation.applying(
            updated: updated,
            baseline: lastPreviewedTransform,
            baseTransform: committedTransform,
            keyframes: keyframes,
            frame: currentFrame,
            autoKeyframeEnabled: autoKeyframeEnabled
        )
        lastPreviewedTransform = updated
        committedTransform = mutation.baseTransform
        keyframes = mutation.keyframes
        hasUserEdits = true
        didCommit = false
        onPreviewChange(committedTransform, mutation.keyframes)
        updateAnchorPointOverlay(for: updated, keyframes: mutation.keyframes)
    }

    private func commitChanges() {
        if hasUserEdits, !didCommit {
            onApply(committedTransform, keyframes)
            didCommit = true
        }
        endHistoryTransaction()
    }

    private func beginHistoryTransactionIfNeeded() {
        guard !isHistoryTransactionOpen else { return }
        isHistoryTransactionOpen = true
        onHistoryTransactionChanged(true)
    }

    private func endHistoryTransaction() {
        guard isHistoryTransactionOpen else { return }
        isHistoryTransactionOpen = false
        onHistoryTransactionChanged(false)
    }

    private func readout(_ title: String, _ value: Double, _ suffix: String) -> FlowPropertyPanelReadout {
        FlowPropertyPanelReadout(id: title, title: title, value: "\(value.formatted(.number.precision(.fractionLength(0...2))))\(suffix)")
    }

    private func beginEditingReadout(_ identifier: String) {
        if editingReadoutID != nil, editingReadoutID != identifier {
            commitReadoutInput()
        }
        guard let value = numericValue(for: identifier) else { return }
        editingReadoutID = identifier
        readoutInput = value.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(0...2)))
        isReadoutFocused = true
    }

    private func numericValue(for identifier: String) -> Double? {
        switch identifier {
        case "X": return transform.positionX
        case "Y": return transform.positionY
        case "ROTATION": return transform.rotation
        case "UNIFORM SCALE", "X SCALE": return transform.scaleX
        case "Y SCALE": return transform.scaleY
        case "X SKEW": return transform.skewX
        case "Y SKEW": return transform.skewY
        case "ANCHOR X": return transform.anchorX
        case "ANCHOR Y": return transform.anchorY
        default: return nil
        }
    }

    private func commitReadoutInput() {
        guard let identifier = editingReadoutID else {
            isReadoutFocused = false
            return
        }
        let normalized = readoutInput.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite else {
            editingReadoutID = nil
            isReadoutFocused = false
            return
        }
        switch identifier {
        case "X":
            transform.positionX = min(max(value, -Double(compositionSize.width)), Double(compositionSize.width))
        case "Y":
            transform.positionY = min(max(value, -Double(compositionSize.height)), Double(compositionSize.height))
        case "ROTATION":
            transform.rotation = min(max(value, -360), 360)
        case "UNIFORM SCALE":
            let bounded = min(max(value, 0), 800)
            transform.scaleX = bounded
            transform.scaleY = bounded
            scaleLinked = true
        case "X SCALE":
            transform.scaleX = min(max(value, 0), 800)
            if scaleLinked { transform.scaleY = transform.scaleX }
        case "Y SCALE":
            transform.scaleY = min(max(value, 0), 800)
            if scaleLinked { transform.scaleX = transform.scaleY }
        case "X SKEW":
            transform.skewX = min(max(value, -80), 80)
        case "Y SKEW":
            transform.skewY = min(max(value, -80), 80)
        case "ANCHOR X":
            transform.anchorX = min(max(value, 0), 1)
        case "ANCHOR Y":
            transform.anchorY = min(max(value, 0), 1)
        default:
            editingReadoutID = nil
            isReadoutFocused = false
            return
        }
        applyTransformChange(transform)
        endHistoryTransaction()
        editingReadoutID = nil
        isReadoutFocused = false
    }

    private func copyCurrentProperty() {
        guard let property = activeProperty else { return }
        TimelineTransformClipboard.properties[property] = activeValues
    }

    private func pasteCurrentProperty() {
        guard let property = activeProperty, let values = TimelineTransformClipboard.properties[property] else { return }
        switch property {
        case "position": if values.count > 1 { transform.positionX = values[0]; transform.positionY = values[1] }
        case "rotation": if let value = values.first { transform.rotation = value }
        case "scale":
            if values.count > 1 {
                transform.scaleX = values[0]
                transform.scaleY = values[1]
                scaleLinked = abs(values[0] - values[1]) < 0.0001
            }
        case "skew": if values.count > 1 { transform.skewX = values[0]; transform.skewY = values[1] }
        case "anchor": if values.count > 1 { transform.anchorX = values[0]; transform.anchorY = values[1] }
        default: break
        }
        applyTransformChange(transform)
        endHistoryTransaction()
    }

    private enum CompScaleMode { case fit, stretch, fill }

    private func setScaleMode(_ mode: CompScaleMode) {
        let sourceWidth = max(sourceSize.width, 1)
        let sourceHeight = max(sourceSize.height, 1)
        let widthScale = compositionSize.width / sourceWidth * 100
        let heightScale = compositionSize.height / sourceHeight * 100
        switch mode {
        case .fit:
            let scale = min(widthScale, heightScale)
            transform.scaleX = scale
            transform.scaleY = scale
            scaleLinked = true
        case .fill:
            let scale = max(widthScale, heightScale)
            transform.scaleX = scale
            transform.scaleY = scale
            scaleLinked = true
        case .stretch:
            transform.scaleX = widthScale
            transform.scaleY = heightScale
            scaleLinked = false
        }
        applyTransformChange(transform)
        endHistoryTransaction()
    }

    private func initialValues(for property: String) -> [Double] {
        switch property {
        case "position": return [initialTransform.positionX, initialTransform.positionY]
        case "rotation": return [initialTransform.rotation]
        case "scale": return [initialTransform.scaleX, initialTransform.scaleY]
        case "anchor": return [initialTransform.anchorX, initialTransform.anchorY]
        case "skew": return [initialTransform.skewX, initialTransform.skewY]
        default: return activeValues
        }
    }

    private func baselineValues(for property: String) -> [Double] {
        switch property {
        case "position": return [committedTransform.positionX, committedTransform.positionY]
        case "rotation": return [committedTransform.rotation]
        case "scale": return [committedTransform.scaleX, committedTransform.scaleY]
        case "anchor": return [committedTransform.anchorX, committedTransform.anchorY]
        case "skew": return [committedTransform.skewX, committedTransform.skewY]
        default: return activeValues
        }
    }

    private func toggleCurrentAnimation() {
        guard let property = activeProperty else { return }
        beginHistoryTransactionIfNeeded()
        if let existing = keyframes.first(where: { $0.property == property && $0.frame == currentFrame }) {
            keyframes.removeAll { $0.id == existing.id }
        } else {
            keyframes = TimelineKeyframeEditing.addingKeyframe(
                keyframes,
                property: property,
                frame: currentFrame,
                values: activeValues,
                baselineValues: baselineValues(for: property),
                interpolation: .easeInOut
            )
        }
        hasUserEdits = true
        didCommit = false
        onPreviewChange(committedTransform, keyframes)
        updateAnchorPointOverlay(for: transform)
        endHistoryTransaction()
    }

    private func openGraphEditor() {
        guard let property = activeProperty else { return }
        beginHistoryTransactionIfNeeded()
        if !keyframes.contains(where: { $0.property == property }) {
            keyframes = TimelineKeyframeEditing.addingKeyframe(
                keyframes,
                property: property,
                frame: currentFrame,
                values: activeValues,
                baselineValues: baselineValues(for: property),
                interpolation: .easeInOut
            )
        }
        hasUserEdits = true
        didCommit = false
        onPreviewChange(committedTransform, keyframes)
        updateAnchorPointOverlay(for: transform)
        endHistoryTransaction()
        showingGraphEditor = true
    }

    private func refreshTransformFromKeyframes() {
        let previous = transform
        let position = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "position", at: currentFrame, fallback: [committedTransform.positionX, committedTransform.positionY])
        let rotation = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "rotation", at: currentFrame, fallback: [committedTransform.rotation])
        let scale = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "scale", at: currentFrame, fallback: [committedTransform.scaleX, committedTransform.scaleY])
        let anchor = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "anchor", at: currentFrame, fallback: [committedTransform.anchorX, committedTransform.anchorY])
        let skew = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "skew", at: currentFrame, fallback: [committedTransform.skewX, committedTransform.skewY])
        let opacity = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "opacity", at: currentFrame, fallback: [committedTransform.opacity])
        if position.count > 1 { transform.positionX = position[0]; transform.positionY = position[1] }
        if let value = rotation.first { transform.rotation = value }
        if scale.count > 1 { transform.scaleX = scale[0]; transform.scaleY = scale[1] }
        if anchor.count > 1 { transform.anchorX = anchor[0]; transform.anchorY = anchor[1] }
        if skew.count > 1 { transform.skewX = skew[0]; transform.skewY = skew[1] }
        if let value = opacity.first { transform.opacity = value }
        if previous != transform { suppressNextTransformPreview = true }
        lastPreviewedTransform = transform
    }

    private func resetCurrentProperty() {
        guard let property = activeProperty else { return }
        let values = initialValues(for: property)
        switch property {
        case "position": if values.count > 1 { transform.positionX = values[0]; transform.positionY = values[1] }
        case "rotation": if let value = values.first { transform.rotation = value }
        case "scale":
            if values.count > 1 {
                transform.scaleX = values[0]
                transform.scaleY = values[1]
                scaleLinked = abs(values[0] - values[1]) < 0.0001
            }
        case "anchor": if values.count > 1 { transform.anchorX = values[0]; transform.anchorY = values[1] }
        case "skew": if values.count > 1 { transform.skewX = values[0]; transform.skewY = values[1] }
        default: break
        }
        applyTransformChange(transform)
        endHistoryTransaction()
    }

    private func handleControlEditing(_ editing: Bool, property: String, values: [Double]) {
        if editing {
            beginHistoryTransactionIfNeeded()
        } else {
            commitKeyframe(property: property, values: values)
        }
    }

    private func commitKeyframe(property: String, values: [Double]) {
        let propertyHasTrack = keyframes.contains(where: { $0.property == property })
        if autoKeyframeEnabled, !propertyHasTrack {
            keyframes = TimelineKeyframeEditing.addingKeyframe(
                keyframes,
                property: property,
                frame: currentFrame,
                values: values,
                baselineValues: baselineValues(for: property),
                interpolation: .easeInOut
            )
        } else if autoKeyframeEnabled || propertyHasTrack {
            keyframes = TimelineGraphEngine.addKeyframe(
                keyframes,
                property: property,
                frame: currentFrame,
                values: values,
                interpolation: .easeInOut
            )
        }
        if autoKeyframeEnabled || propertyHasTrack {
            hasUserEdits = true
            didCommit = false
            onPreviewChange(committedTransform, keyframes)
            updateAnchorPointOverlay(for: transform)
        }
        endHistoryTransaction()
    }
}

private struct FlowRotationDial: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var onEditingChanged: ((Bool) -> Void)? = nil
    @State private var startAngle: Double?
    @State private var startValue = 0.0

    var body: some View {
        GeometryReader { geometry in
            let diameter = min(min(geometry.size.width, geometry.size.height), 170)
            let angle = value * .pi / 180
            ZStack {
                Circle().fill(FlowTheme.surface)
                Circle().stroke(FlowTheme.separator, lineWidth: 1).padding(8)
                ForEach(0..<36, id: \.self) { tick in
                    Capsule()
                        .fill(tick.isMultiple(of: 3) ? FlowTheme.secondaryText : FlowTheme.separator)
                        .frame(width: 1.5, height: tick.isMultiple(of: 3) ? 8 : 4)
                        .offset(y: -diameter / 2 + 8)
                        .rotationEffect(.degrees(Double(tick) * 10))
                }
                Capsule().fill(FlowTheme.accent)
                    .frame(width: 3, height: diameter * 0.28)
                    .offset(y: -diameter * 0.16)
                    .rotationEffect(.radians(angle))
                Circle().fill(FlowTheme.elevated).frame(width: diameter * 0.48)
                    .overlay {
                        VStack(spacing: 2) {
                            Text(value.formatted(.number.precision(.fractionLength(1))))
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("DEGREES")
                                .font(.system(size: 7, weight: .bold, design: .monospaced))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
            }
            .frame(width: diameter, height: diameter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                        let currentAngle = atan2(gesture.location.y - center.y, gesture.location.x - center.x)
                        if startAngle == nil {
                            startAngle = currentAngle
                            startValue = value
                            onEditingChanged?(true)
                        }
                        guard let startAngle else { return }
                        var delta = currentAngle - startAngle
                        if delta > .pi { delta -= 2 * .pi }
                        if delta < -.pi { delta += 2 * .pi }
                        value = min(max(startValue + delta * 180 / .pi, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        startAngle = nil
                        onEditingChanged?(false)
                    }
            )
        }
    }
}
