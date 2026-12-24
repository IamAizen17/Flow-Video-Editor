import AVKit
import CoreImage
import CoreVideo
import MetalKit
import QuartzCore
import os
import SwiftUI
import UIKit

enum EditorPreviewContentMode: Equatable {
    case composite
    case isolatedSource
    case rendering
    case empty

    static func resolve(
        hasComposite: Bool,
        isIsolatedLayerMode: Bool,
        hasIsolatedSource: Bool,
        isCompositionRendering: Bool
    ) -> EditorPreviewContentMode {
        if hasComposite { return .composite }
        if isIsolatedLayerMode && hasIsolatedSource { return .isolatedSource }
        if isCompositionRendering { return .rendering }
        return .empty
    }
}

enum EditorPreviewScaleMode: String, CaseIterable, Identifiable {
    case fit
    case fill
    case actual

    var id: String { rawValue }
}

struct EditorPreviewPanMetrics {
    static func clampedOffset(
        _ proposedOffset: CGSize,
        containerSize: CGSize,
        canvasSize: CGSize
    ) -> CGSize {
        let containerWidth = containerSize.width.isFinite ? max(containerSize.width, 0) : 0
        let containerHeight = containerSize.height.isFinite ? max(containerSize.height, 0) : 0
        let canvasWidth = canvasSize.width.isFinite ? max(canvasSize.width, 0) : 0
        let canvasHeight = canvasSize.height.isFinite ? max(canvasSize.height, 0) : 0
        let maximumX = max((canvasWidth - containerWidth) / 2, 0)
        let maximumY = max((canvasHeight - containerHeight) / 2, 0)
        let x = proposedOffset.width.isFinite ? proposedOffset.width : 0
        let y = proposedOffset.height.isFinite ? proposedOffset.height : 0

        return CGSize(
            width: min(max(x, -maximumX), maximumX),
            height: min(max(y, -maximumY), maximumY)
        )
    }
}

struct EditorPreviewCanvasMetrics: Equatable {
    static let horizontalInset: CGFloat = 12
    static let verticalInset: CGFloat = 8

    static func contentSize(for outerSize: CGSize) -> CGSize {
        let width = outerSize.width.isFinite ? max(outerSize.width, 0) : 0
        let height = outerSize.height.isFinite ? max(outerSize.height, 0) : 0
        return CGSize(
            width: max(width - horizontalInset * 2, 0),
            height: max(height - verticalInset * 2, 0)
        )
    }

    let size: CGSize

    init(
        containerSize: CGSize,
        compositionWidth: Int,
        compositionHeight: Int,
        scaleMode: EditorPreviewScaleMode = .fit,
        displayScale: CGFloat = 1,
        fitScale: CGFloat = 1,
        zoomScale: Double = 1
    ) {
        let containerWidth = containerSize.width.isFinite ? max(containerSize.width, 0) : 0
        let containerHeight = containerSize.height.isFinite ? max(containerSize.height, 0) : 0
        let sourceWidth = max(CGFloat(compositionWidth), 1)
        let sourceHeight = max(CGFloat(compositionHeight), 1)
        let aspect = sourceWidth / sourceHeight
        let fitWidth = min(containerWidth, containerHeight * aspect)
        let fitHeight = min(containerHeight, containerWidth / max(aspect, 0.01))
        let fillWidth = max(containerWidth, containerHeight * aspect)
        let fillHeight = max(containerHeight, containerWidth / max(aspect, 0.01))
        let safeDisplayScale = displayScale.isFinite && displayScale >= 0.5 ? displayScale : 1
        let safeFitScale = fitScale.isFinite ? min(max(fitScale, 0.01), 4) : 1
        let safeZoomScale = zoomScale.isFinite ? CGFloat(min(max(zoomScale, 0.25), 2)) : 1
        let baseSize: CGSize

        switch scaleMode {
        case .fit:
            baseSize = CGSize(width: fitWidth, height: fitHeight)
        case .fill:
            baseSize = CGSize(width: fillWidth, height: fillHeight)
        case .actual:
            baseSize = CGSize(
                width: sourceWidth / safeDisplayScale,
                height: sourceHeight / safeDisplayScale
            )
        }

        let resolvedWidth = baseSize.width * safeFitScale * safeZoomScale
        let resolvedHeight = baseSize.height * safeFitScale * safeZoomScale
        size = CGSize(
            width: resolvedWidth.isFinite ? max(resolvedWidth, 0) : .greatestFiniteMagnitude,
            height: resolvedHeight.isFinite ? max(resolvedHeight, 0) : .greatestFiniteMagnitude
        )
    }
}

struct EditorPreviewGesturePolicy {
    static func allowsCanvasNavigation(
        isNavigationEnabled: Bool,
        isScaleLocked: Bool,
        hasEditingOverlay: Bool
    ) -> Bool {
        isNavigationEnabled && !isScaleLocked && !hasEditingOverlay
    }
}

enum EditorMotionPathHandle: Equatable {
    case incoming
    case outgoing
}

struct EditorMotionPathPoint: Identifiable, Equatable {
    let id: UUID
    let frame: Int
    let position: CGPoint
    var incomingHandle: CGPoint? = nil
    var outgoingHandle: CGPoint? = nil
}

struct EditorPreviewCanvas: View {
    @Environment(\.displayScale) private var displayScale
    let project: EditorProject
    let selectedAsset: MediaAsset?
    let mediaURL: URL?
    let player: AVPlayer?
    let previewFrameStore: CompositionPreviewFrameStore
    var compositionPreviewIdentityKey: String
    var frameRate: Int = 30
    var jitterScenario: String = "preview"
    var cachedFrame: CVPixelBuffer? = nil
    var cachedImage: UIImage? = nil
    var textStyle: TimelineTextStyle? = nil
    var isIsolatedLayerMode: Bool = false
    var isolatedLayerName: String? = nil
    var isCompositionRendering: Bool = false
    var compositionWidth: Int? = nil
    var compositionHeight: Int? = nil
    var fitScale: CGFloat = 1
    @Binding var scale: Double
    @Binding var scaleMode: EditorPreviewScaleMode
    @Binding var panOffset: CGSize
    var isNavigationEnabled: Bool = false
    var isScaleLocked: Bool = false
    var showGrid: Bool = false
    var anchorPointCrosshair: CGPoint? = nil
    var transformOverlay: EditorTransformOverlayState? = nil
    var onTransformOverlayChange: ((TimelineTransform, Bool) -> Void)? = nil
    var motionPathPoints: [EditorMotionPathPoint] = []
    var motionPathCurve: [CGPoint] = []
    var motionPathCurrentPosition: CGPoint? = nil
    var onMoveMotionPathPoint: ((UUID, CGPoint) -> Void)? = nil
    var onMoveMotionPathHandle: ((UUID, EditorMotionPathHandle, CGPoint) -> Void)? = nil
    @State private var selectedMotionPathPointID: UUID?
    @State private var pinchStartScale: Double?
    @State private var panStartOffset: CGSize?

    private var canNavigateCanvas: Bool {
        EditorPreviewGesturePolicy.allowsCanvasNavigation(
            isNavigationEnabled: isNavigationEnabled,
            isScaleLocked: isScaleLocked,
            hasEditingOverlay: anchorPointCrosshair != nil || transformOverlay != nil || !motionPathPoints.isEmpty
        )
    }

    private var contentMode: EditorPreviewContentMode {
        EditorPreviewContentMode.resolve(
            hasComposite: isCompositionRendering || previewFrameStore.frame?.identityKey == compositionPreviewIdentityKey,
            isIsolatedLayerMode: isIsolatedLayerMode,
            hasIsolatedSource: selectedAsset != nil && (mediaURL != nil || cachedImage != nil),
            isCompositionRendering: isCompositionRendering
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let canvasContainerSize = EditorPreviewCanvasMetrics.contentSize(for: proxy.size)
            let canvasMetrics = EditorPreviewCanvasMetrics(
                containerSize: canvasContainerSize,
                compositionWidth: contentMode == .composite ? (compositionWidth ?? project.width) : project.width,
                compositionHeight: contentMode == .composite ? (compositionHeight ?? project.height) : project.height,
                scaleMode: scaleMode,
                displayScale: displayScale,
                fitScale: fitScale,
                zoomScale: scale
            )
            let boundedPanOffset = EditorPreviewPanMetrics.clampedOffset(
                panOffset,
                containerSize: canvasContainerSize,
                canvasSize: canvasMetrics.size
            )
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(FlowTheme.surface)
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: project.backgroundHex))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.13), lineWidth: 1))
                    switch contentMode {
                    case .composite:
                        MetalCompositionPreviewSurface(
                            store: previewFrameStore,
                            identityKey: compositionPreviewIdentityKey,
                            frameRate: frameRate,
                            jitterScenario: jitterScenario
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .isolatedSource:
                        if let asset = selectedAsset, let mediaURL {
                            mediaContent(for: asset, at: mediaURL, cachedFrame: cachedFrame)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else if let cachedImage {
                            Image(uiImage: cachedImage).resizable().scaledToFit()
                        } else {
                            renderingPreview
                        }
                    case .rendering:
                        renderingPreview
                    case .empty:
                        emptyPreview
                    }
                    if let anchorPointCrosshair {
                        GeometryReader { markerGeometry in
                            AnchorPointCrosshair()
                                .position(
                                    x: min(max(anchorPointCrosshair.x, 0), 1) * markerGeometry.size.width,
                                    y: min(max(anchorPointCrosshair.y, 0), 1) * markerGeometry.size.height
                                )
                        }
                        .allowsHitTesting(false)
                    }
                    if let transformOverlay {
                        EditorTransformOverlayView(state: transformOverlay) { updated, editing in
                            onTransformOverlayChange?(updated, editing)
                        }
                        .id(transformOverlay.layerID)
                        .allowsHitTesting(onTransformOverlayChange != nil)
                    }
                    if !motionPathPoints.isEmpty {
                        motionPathOverlay
                    }
                    if showGrid { CompositionGridOverlay() }
                    if isIsolatedLayerMode && !isCompositionRendering {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.orange.opacity(0.95), lineWidth: 1.5)
                            .allowsHitTesting(false)
                        VStack {
                            HStack {
                                Text("EDITING \(isolatedLayerName ?? "LAYER") IN ISOLATION")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .tracking(0.6)
                                    .lineLimit(1)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Color.orange.opacity(0.9), in: Capsule())
                                Spacer(minLength: 0)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(9)
                        .allowsHitTesting(false)
                    }
                }
                .frame(width: canvasMetrics.size.width, height: canvasMetrics.size.height)
                .offset(x: boundedPanOffset.width, y: boundedPanOffset.height)
                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Composition canvas")
                .accessibilityIdentifier("editor.preview.composition")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { amount in
                            guard canNavigateCanvas else { return }
                            if pinchStartScale == nil { pinchStartScale = scale }
                            scale = min(max((pinchStartScale ?? scale) * Double(amount), 0.25), 2.0)
                        }
                        .onEnded { _ in pinchStartScale = nil }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            guard canNavigateCanvas else { return }
                            if panStartOffset == nil { panStartOffset = panOffset }
                            let start = panStartOffset ?? panOffset
                            panOffset = EditorPreviewPanMetrics.clampedOffset(
                                CGSize(
                                    width: start.width + value.translation.width,
                                    height: start.height + value.translation.height
                                ),
                                containerSize: canvasContainerSize,
                                canvasSize: canvasMetrics.size
                            )
                        }
                        .onEnded { _ in panStartOffset = nil }
                )
                .onChange(of: canvasMetrics.size) { size in
                    panOffset = EditorPreviewPanMetrics.clampedOffset(
                        panOffset,
                        containerSize: canvasContainerSize,
                        canvasSize: size
                    )
                }
                .onChange(of: scaleMode) { mode in
                    if mode == .fit { panOffset = .zero }
                }
                .onTapGesture(count: 2) {
                    guard canNavigateCanvas else { return }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        scaleMode = .actual
                        scale = 1.0
                        panOffset = .zero
                    }
                }
            }
            .padding(.horizontal, EditorPreviewCanvasMetrics.horizontalInset)
            .padding(.vertical, EditorPreviewCanvasMetrics.verticalInset)
            .background(FlowTheme.background)
            .clipped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.preview.canvas")
    }

    private var motionPathOverlay: some View {
        GeometryReader { geometry in
            ZStack {
                Path { path in
                    let curve = motionPathCurve.isEmpty
                        ? motionPathPoints.map(\.position)
                        : motionPathCurve
                    for (index, point) in curve.enumerated() {
                        let location = CGPoint(
                            x: point.x * geometry.size.width,
                            y: point.y * geometry.size.height
                        )
                        if index == 0 { path.move(to: location) } else { path.addLine(to: location) }
                    }
                }
                .stroke(FlowTheme.accent.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3]))
                ForEach(motionPathPoints) { point in
                    if selectedMotionPathPointID == point.id {
                        if let incoming = point.incomingHandle {
                            spatialHandleLine(from: point.position, to: incoming, in: geometry.size)
                            spatialHandle(point: point, kind: .incoming, position: incoming, in: geometry.size)
                        }
                        if let outgoing = point.outgoingHandle {
                            spatialHandleLine(from: point.position, to: outgoing, in: geometry.size)
                            spatialHandle(point: point, kind: .outgoing, position: outgoing, in: geometry.size)
                        }
                    }
                    Circle()
                        .fill(FlowTheme.accent)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(FlowTheme.background, lineWidth: 1.5))
                        .position(
                            x: point.position.x * geometry.size.width,
                            y: point.position.y * geometry.size.height
                        )
                        .contentShape(Rectangle().inset(by: -12))
                        .simultaneousGesture(TapGesture().onEnded { selectedMotionPathPointID = point.id })
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("flowMotionPath"))
                                .onEnded { gesture in
                                    let normalized = CGPoint(
                                        x: gesture.location.x / max(geometry.size.width, 1),
                                        y: gesture.location.y / max(geometry.size.height, 1)
                                    )
                                    selectedMotionPathPointID = point.id
                                    onMoveMotionPathPoint?(point.id, normalized)
                                }
                        )
                        .accessibilityLabel("Position keyframe at frame \(point.frame)")
                }
                if let current = motionPathCurrentPosition {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(FlowTheme.accent, lineWidth: 2))
                        .position(
                            x: current.x * geometry.size.width,
                            y: current.y * geometry.size.height
                        )
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "flowMotionPath")
        }
    }

    private func spatialHandleLine(from start: CGPoint, to end: CGPoint, in size: CGSize) -> some View {
        Path { path in
            path.move(to: CGPoint(x: start.x * size.width, y: start.y * size.height))
            path.addLine(to: CGPoint(x: end.x * size.width, y: end.y * size.height))
        }
        .stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        .allowsHitTesting(false)
    }

    private func spatialHandle(
        point: EditorMotionPathPoint,
        kind: EditorMotionPathHandle,
        position: CGPoint,
        in size: CGSize
    ) -> some View {
        Circle()
            .fill(kind == .incoming ? Color.cyan : Color.orange)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(FlowTheme.background, lineWidth: 1))
            .position(x: position.x * size.width, y: position.y * size.height)
            .contentShape(Rectangle().inset(by: -12))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("flowMotionPath"))
                    .onEnded { gesture in
                        let normalized = CGPoint(
                            x: gesture.location.x / max(size.width, 1),
                            y: gesture.location.y / max(size.height, 1)
                        )
                        onMoveMotionPathHandle?(point.id, kind, normalized)
                    }
            )
            .accessibilityLabel(kind == .incoming ? "Incoming spatial handle" : "Outgoing spatial handle")
    }

    @ViewBuilder
    private func mediaContent(for asset: MediaAsset, at url: URL, cachedFrame: CVPixelBuffer?) -> some View {
        switch asset.kind {
        case .video:
            if let cachedFrame {
                Image(uiImage: UIImage(ciImage: CIImage(cvPixelBuffer: cachedFrame)))
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Cached video frame: \(asset.originalName)")
            } else if let player {
                PlayerSurface(player: player).accessibilityLabel("Video preview: \(asset.originalName)")
            } else {
                mediaUnavailable
            }
        case .image:
            if let cachedImage {
                Image(uiImage: cachedImage).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: project.backgroundHex))
                    .accessibilityLabel("Image preview: \(asset.originalName)")
            } else {
                renderingPreview
            }
        case .precomposition:
            if let cachedImage {
                Image(uiImage: cachedImage).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 30, weight: .light)).foregroundStyle(FlowTheme.accent)
                    Text("PRECOMPOSITION").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1.2).foregroundStyle(FlowTheme.secondaryText)
                    Text("Pre-rendering frames").font(.system(size: 10)).foregroundStyle(FlowTheme.subtleText)
                }
            }
        case .shape:
            if let shape = asset.shape { TimelineShapePreview(shape: shape) }
            else { mediaUnavailable }
        case .text:
            let style = textStyle ?? TimelineTextStyle()
            Text(asset.textContent ?? asset.originalName)
                .font(.system(size: CGFloat(style.fontSize), weight: style.isBold ? .bold : .regular, design: .rounded))
                .italic(style.isItalic)
                .foregroundStyle(Color(hex: style.colorHex))
                .multilineTextAlignment(style.alignment == .left ? .leading : style.alignment == .right ? .trailing : .center)
                .padding(24)
        case .audio:
            VStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 44, weight: .ultraLight)).foregroundStyle(FlowTheme.accent)
                Text(asset.originalName).font(.system(size: 12, weight: .medium)).foregroundStyle(FlowTheme.primaryText).lineLimit(2).multilineTextAlignment(.center)
                Text("AUDIO PREVIEW").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.8).foregroundStyle(FlowTheme.secondaryText)
            }
            .padding(24)
        case .null:
            elementPlaceholder("NULL OBJECT", symbol: "scope")
        case .adjustment:
            elementPlaceholder("ADJUSTMENT LAYER", symbol: "slider.horizontal.3")
        case .group:
            elementPlaceholder("LAYER GROUP", symbol: "square.stack.3d.up")
        case .camera:
            elementPlaceholder("CAMERA", symbol: "camera")
        case .unknown:
            VStack(spacing: 10) {
                Image(systemName: "doc").font(.system(size: 34, weight: .ultraLight)).foregroundStyle(FlowTheme.secondaryText)
                Text(asset.originalName).font(.system(size: 11)).foregroundStyle(FlowTheme.primaryText).lineLimit(2).multilineTextAlignment(.center)
            }
            .padding(24)
        }
    }


    private func elementPlaceholder(_ title: String, symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(FlowTheme.accent)
            Text(title).font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1.2).foregroundStyle(FlowTheme.secondaryText)
        }
    }

    private var renderingPreview: some View {
        VStack(spacing: 9) {
            ProgressView().tint(FlowTheme.accent)
            Text("RENDERING…")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(FlowTheme.secondaryText)
            Text("Waiting for the composited frame")
                .font(.system(size: 10))
                .foregroundStyle(FlowTheme.subtleText)
        }
    }

    private var emptyPreview: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.rectangle").font(.system(size: 34, weight: .ultraLight)).foregroundStyle(.white.opacity(0.22))
            Text("PREVIEW").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(2).foregroundStyle(.white.opacity(0.35))
            Text("Import media to see it here").font(.system(size: 10)).foregroundStyle(.white.opacity(0.25))
        }
    }

    private var mediaUnavailable: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 25)).foregroundStyle(FlowTheme.secondaryText)
            Text("Preview unavailable").font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
        }
    }
}



private final class PreviewDisplayJitterRecorder {
    static let shared = PreviewDisplayJitterRecorder()
    private let lock = NSLock()
    private struct Window { var previous: CFTimeInterval? = nil; var intervals: [Double] = []; var sampleCount = 0 }
    private var windows: [String: Window] = [:]
    private let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor", category: "PreviewPerformance")

    func record(_ timestamp: CFTimeInterval, scenario: String, phase: String) {
        lock.lock()
        defer { lock.unlock() }
        let windowKey = scenario + ":" + phase
        var window = windows[windowKey] ?? Window()
        defer {
            window.previous = timestamp
            windows[windowKey] = window
        }
        guard let previous = window.previous else { return }
        let interval = max((timestamp - previous) * 1_000, 0)
        guard interval.isFinite, interval >= 0 else { return }
        window.sampleCount += 1
        window.intervals.append(interval)
        if window.intervals.count > 240 { window.intervals.removeFirst(window.intervals.count - 240) }
        guard window.intervals.count >= 60, window.sampleCount.isMultiple(of: 60) else { return }
        let mean = window.intervals.reduce(0, +) / Double(window.intervals.count)
        let variance = window.intervals.reduce(0) { $0 + pow($1 - mean, 2) } / Double(window.intervals.count)
        let sorted = window.intervals.sorted()
        let p95 = sorted[min(Int(Double(sorted.count - 1) * 0.95), sorted.count - 1)]
        let signpostID = OSSignpostID(log: log)
        os_signpost(.event, log: log, name: "PreviewPresentationJitter", signpostID: signpostID,
                    "scenario=%{public}@ phase=%{public}@ samples=%d mean_ms=%.3f variance_ms2=%.3f p95_ms=%.3f",
                    scenario as NSString, phase as NSString, window.intervals.count, mean, variance, p95)
    }
}

private struct MetalCompositionPreviewSurface: UIViewRepresentable {
    let store: CompositionPreviewFrameStore
    let identityKey: String
    let frameRate: Int
    let jitterScenario: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.delegate = context.coordinator
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = max(1, min(frameRate, 120))
        context.coordinator.attach(store: store, identityKey: identityKey, jitterScenario: jitterScenario, frameRate: frameRate, to: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        view.preferredFramesPerSecond = max(1, min(frameRate, 120))
        context.coordinator.attach(store: store, identityKey: identityKey, jitterScenario: jitterScenario, frameRate: frameRate, to: view)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        coordinator.detach()
        view.delegate = nil
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var store: CompositionPreviewFrameStore?
        private var observerID: UUID?
        private var identityKey = ""
        private var jitterScenario = "preview"
        private var ciContext: CIContext?
        private var commandQueue: MTLCommandQueue?
        private var displayLink: CADisplayLink?
        private let presentationLock = NSLock()
        private var hasCompletedFrame = false
        private var completedSequence: UInt64 = 0
        private var completedFrameIndex = 0
        private var completedScenario = "preview"
        private var lastPresentedSequence: UInt64?
        private let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor", category: "PreviewPerformance")

        func attach(store: CompositionPreviewFrameStore, identityKey: String, jitterScenario: String, frameRate: Int, to view: MTKView) {
            self.jitterScenario = jitterScenario
            let bindingChanged = self.store !== store || self.identityKey != identityKey
            if bindingChanged {
                detach()
                self.store = store
                self.identityKey = identityKey
                observerID = store.observe { [weak view] in view?.setNeedsDisplay() }
            }
            if ciContext == nil, let device = view.device {
                ciContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
                commandQueue = device.makeCommandQueue()
            }
            let preferredFPS = Float(min(max(frameRate, 1), 120))
            let range = CAFrameRateRange(minimum: 1, maximum: 120, preferred: preferredFPS)
            if let displayLink {
                displayLink.preferredFrameRateRange = range
            } else {
                let link = CADisplayLink(target: self, selector: #selector(displayLinkTick(_:)))
                link.preferredFrameRateRange = range
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            if bindingChanged { view.setNeedsDisplay() }
        }

        func detach() {
            if let observerID { store?.removeObserver(observerID) }
            observerID = nil
            store = nil
            displayLink?.invalidate()
            displayLink = nil
            presentationLock.lock()
            hasCompletedFrame = false
            lastPresentedSequence = nil
            presentationLock.unlock()
        }

        @objc private func displayLinkTick(_ link: CADisplayLink) {
            presentationLock.lock()
            let shouldRecord = hasCompletedFrame && completedSequence != lastPresentedSequence
            let sequence = completedSequence
            let frameIndex = completedFrameIndex
            let scenario = completedScenario
            if shouldRecord { lastPresentedSequence = sequence }
            presentationLock.unlock()
            guard shouldRecord else { return }
            PreviewDisplayJitterRecorder.shared.record(link.targetTimestamp, scenario: scenario, phase: "presented")
            os_signpost(.event, log: log, name: "PreviewFramePresented",
                        "frame=%d sequence=%llu", frameIndex, sequence)
        }

        private func markFrameCompleted(_ snapshot: CompositionPreviewFrameStore.Snapshot, scenario: String) {
            presentationLock.lock()
            completedSequence = snapshot.sequence
            completedFrameIndex = snapshot.frameIndex
            completedScenario = scenario
            hasCompletedFrame = true
            presentationLock.unlock()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let store,
                  let snapshot = store.frame,
                  snapshot.identityKey == identityKey,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer(),
                  let ciContext else { return }
            let scenario = jitterScenario
            PreviewDisplayJitterRecorder.shared.record(CACurrentMediaTime(), scenario: scenario, phase: "draw-submission")

            let image = CIImage(cvPixelBuffer: snapshot.pixelBuffer)
            let bounds = CGRect(origin: .zero, size: CGSize(width: drawable.texture.width, height: drawable.texture.height))
            let sourceExtent = image.extent
            let scale = min(bounds.width / sourceExtent.width, bounds.height / sourceExtent.height)
            let scaledImage = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let scaledExtent = scaledImage.extent
            let centeredImage = scaledImage.transformed(by: CGAffineTransform(
                translationX: (bounds.width - scaledExtent.width) * 0.5 - scaledExtent.minX,
                y: (bounds.height - scaledExtent.height) * 0.5 - scaledExtent.minY
            )).cropped(to: bounds)
            let clearBackground = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: bounds)
            let outputImage = centeredImage.composited(over: clearBackground)
            let signpostID = OSSignpostID(log: log)
            os_signpost(.begin, log: log, name: "PreviewMetalDraw", signpostID: signpostID, "frame=%d", snapshot.frameIndex)
            ciContext.render(
                outputImage,
                to: drawable.texture,
                commandBuffer: commandBuffer,
                bounds: bounds,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
            commandBuffer.present(drawable)
            commandBuffer.addCompletedHandler { [weak self, log] _ in
                PreviewDisplayJitterRecorder.shared.record(CACurrentMediaTime(), scenario: scenario, phase: "gpu-completion")
                self?.markFrameCompleted(snapshot, scenario: scenario)
                os_signpost(.end, log: log, name: "PreviewMetalDraw", signpostID: signpostID)
            }
            commandBuffer.commit()
        }
    }
}

struct TimelineShapePreview: View {
    let shape: TimelineShape

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width * 0.72, CGFloat(shape.width))
            let height = min(geometry.size.height * 0.72, CGFloat(shape.height))
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            let path = shapePath(in: rect)
            ZStack {
                if shape.kind == .line || shape.kind == .path || shape.kind == .ring {
                    path.stroke(
                        Color(hex: shape.strokeHex ?? shape.fillHex),
                        style: StrokeStyle(lineWidth: max(CGFloat(shape.strokeWidth), 3), lineCap: .round, lineJoin: .round)
                    )
                } else {
                    path.fill(Color(hex: shape.fillHex))
                    if let stroke = shape.strokeHex, shape.strokeWidth > 0 {
                        path.stroke(Color(hex: stroke), lineWidth: CGFloat(shape.strokeWidth))
                    }
                }
            }
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func shapePath(in rect: CGRect) -> Path {
        switch shape.kind {
        case .rectangle:
            return Rectangle().path(in: rect)
        case .roundedRectangle:
            return RoundedRectangle(cornerRadius: CGFloat(shape.cornerRadius)).path(in: rect)
        case .ellipse, .ring:
            return Ellipse().path(in: rect)
        case .line:
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        default:
            return TimelineCustomShape(kind: shape.kind, points: shape.points).path(in: rect)
        }
    }
}

private struct TimelineCustomShape: Shape {
    let kind: TimelineShapeKind
    let points: [[Double]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let minimumPointCount = kind == .path ? 2 : 3
        let coordinates = points.count >= minimumPointCount ? points : kind.defaultPoints
        guard let first = coordinates.first else { return path }
        path.move(to: CGPoint(x: rect.minX + CGFloat(first[0]) * rect.width, y: rect.minY + CGFloat(first[1]) * rect.height))
        for point in coordinates.dropFirst() {
            path.addLine(to: CGPoint(x: rect.minX + CGFloat(point[0]) * rect.width, y: rect.minY + CGFloat(point[1]) * rect.height))
        }
        if kind != .path { path.closeSubpath() }
        return path
    }
}

private struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspect
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

private struct CompositionGridOverlay: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                for index in 1...2 {
                    let x = geometry.size.width * CGFloat(index) / 3
                    let y = geometry.size.height * CGFloat(index) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 0.6, dash: [4, 4]))
        }
        .allowsHitTesting(false)
    }
}


private struct AnchorPointCrosshair: View {
    private let armLength: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white, lineWidth: 1.25)
                .frame(width: 17, height: 17)
            Circle()
                .fill(FlowTheme.accent)
                .frame(width: 4, height: 4)
            Capsule().fill(FlowTheme.accent).frame(width: armLength, height: 1.5).offset(x: -7)
            Capsule().fill(FlowTheme.accent).frame(width: armLength, height: 1.5).offset(x: 7)
            Capsule().fill(FlowTheme.accent).frame(width: 1.5, height: armLength).offset(y: -7)
            Capsule().fill(FlowTheme.accent).frame(width: 1.5, height: armLength).offset(y: 7)
        }
        .frame(width: 22, height: 22)
        .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)
    }
}
