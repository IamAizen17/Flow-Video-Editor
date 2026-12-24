import SwiftUI

struct EditorTransformOverlayState: Equatable {
    let transform: TimelineTransform
    let sourceSize: CGSize
    let compositionSize: CGSize
}

enum EditorTransformOverlayHandle: Hashable {
    case move
    case scale(Int)
    case rotate
}

enum EditorTransformOverlayGeometry {
    static func corners(for state: EditorTransformOverlayState) -> [CGPoint] {
        let sourceWidth = max(state.sourceSize.width.isFinite ? state.sourceSize.width : 0, 1)
        let sourceHeight = max(state.sourceSize.height.isFinite ? state.sourceSize.height : 0, 1)
        let compositionWidth = max(state.compositionSize.width.isFinite ? state.compositionSize.width : 0, 1)
        let compositionHeight = max(state.compositionSize.height.isFinite ? state.compositionSize.height : 0, 1)
        let transform = state.transform
        let radians = CGFloat(transform.rotation * .pi / 180)
        let skewX = tan(CGFloat(transform.skewX * .pi / 180))
        let skewY = tan(CGFloat(transform.skewY * .pi / 180))
        let scaleX = CGFloat(transform.scaleX / 100)
        let scaleY = CGFloat(transform.scaleY / 100)
        let cosine = cos(radians)
        let sine = sin(radians)
        let a = scaleX * (cosine - sine * skewY)
        let b = scaleX * (sine + cosine * skewY)
        let c = scaleY * (cosine * skewX - sine)
        let d = scaleY * (sine * skewX + cosine)
        let centerX = sourceWidth / 2
        let centerY = sourceHeight / 2
        let positionX = compositionWidth * CGFloat(transform.anchorX) + CGFloat(transform.positionX)
        let positionY = compositionHeight * CGFloat(transform.anchorY) + CGFloat(transform.positionY)

        return [
            CGPoint(x: 0, y: 0),
            CGPoint(x: sourceWidth, y: 0),
            CGPoint(x: sourceWidth, y: sourceHeight),
            CGPoint(x: 0, y: sourceHeight)
        ].map { point in
            let dx = point.x - centerX
            let dy = point.y - centerY
            let x = positionX + a * dx + c * dy
            let y = positionY + b * dx + d * dy
            return CGPoint(
                x: x / compositionWidth,
                y: 1 - y / compositionHeight
            )
        }
    }

    static func center(for state: EditorTransformOverlayState) -> CGPoint {
        let width = max(state.compositionSize.width, 1)
        let height = max(state.compositionSize.height, 1)
        return CGPoint(
            x: (width * CGFloat(state.transform.anchorX) + CGFloat(state.transform.positionX)) / width,
            y: 1 - (height * CGFloat(state.transform.anchorY) + CGFloat(state.transform.positionY)) / height
        )
    }

    static func compositionDelta(from translation: CGSize, previewSize: CGSize, compositionSize: CGSize) -> CGPoint {
        let width = max(previewSize.width.isFinite ? previewSize.width : 0, 1)
        let height = max(previewSize.height.isFinite ? previewSize.height : 0, 1)
        return CGPoint(
            x: translation.width * compositionSize.width / width,
            y: -translation.height * compositionSize.height / height
        )
    }
}

struct EditorTransformOverlay: View {
    let state: EditorTransformOverlayState
    let onChange: (TimelineTransform, Bool) -> Void

    @State private var gestureStart: TimelineTransform?
    @State private var verticalSnapGuide: CGFloat?
    @State private var horizontalSnapGuide: CGFloat?

    var body: some View {
        GeometryReader { geometry in
            let corners = EditorTransformOverlayGeometry.corners(for: state)
            let center = EditorTransformOverlayGeometry.center(for: state)
            let handlePoints = corners.map { point in
                CGPoint(x: point.x * geometry.size.width, y: point.y * geometry.size.height)
            }
            let centerPoint = CGPoint(x: center.x * geometry.size.width, y: center.y * geometry.size.height)
            let topMidpoint = CGPoint(
                x: (handlePoints[2].x + handlePoints[3].x) / 2,
                y: (handlePoints[2].y + handlePoints[3].y) / 2
            )
            let rotationPoint = CGPoint(x: topMidpoint.x, y: topMidpoint.y - 30)

            ZStack {
                Path { path in
                    guard let first = handlePoints.first else { return }
                    path.move(to: first)
                    for point in handlePoints.dropFirst() { path.addLine(to: point) }
                    path.closeSubpath()
                }
                .stroke(FlowTheme.accent, style: StrokeStyle(lineWidth: 1.25, dash: [5, 3]))
                .allowsHitTesting(false)

                if let x = verticalSnapGuide {
                    Path { path in
                        path.move(to: CGPoint(x: x * geometry.size.width, y: 0))
                        path.addLine(to: CGPoint(x: x * geometry.size.width, y: geometry.size.height))
                    }
                    .stroke(Color.cyan.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }
                if let y = horizontalSnapGuide {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y * geometry.size.height))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y * geometry.size.height))
                    }
                    .stroke(Color.cyan.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }

                Path { path in
                    path.move(to: topMidpoint)
                    path.addLine(to: rotationPoint)
                }
                .stroke(FlowTheme.accent, lineWidth: 1)
                .allowsHitTesting(false)

                handleCircle(size: 12, fill: FlowTheme.background, stroke: FlowTheme.accent)
                    .position(rotationPoint)
                    .gesture(dragGesture(.rotate, previewSize: geometry.size))
                    .accessibilityLabel("Rotate selected layer")

                ForEach(Array(handlePoints.enumerated()), id: \.offset) { index, point in
                    handleCircle(size: 10, fill: FlowTheme.primaryText, stroke: FlowTheme.accent)
                        .position(point)
                        .gesture(dragGesture(.scale(index), previewSize: geometry.size))
                        .accessibilityLabel("Scale selected layer")
                }

                Circle()
                    .fill(FlowTheme.accent)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(FlowTheme.background, lineWidth: 2))
                    .position(centerPoint)
                    .gesture(dragGesture(.move, previewSize: geometry.size))
                    .accessibilityLabel("Move selected layer")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.preview.transformHandles")
    }

    private func handleCircle(size: CGFloat, fill: Color, stroke: Color) -> some View {
        Circle()
            .fill(fill)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(stroke, lineWidth: 1.5))
            .contentShape(Rectangle().inset(by: -11))
    }

    private func dragGesture(_ handle: EditorTransformOverlayHandle, previewSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard previewSize.width > 0, previewSize.height > 0 else { return }
                if gestureStart == nil { gestureStart = state.transform }
                guard let start = gestureStart else { return }
                var updated = start
                let delta = EditorTransformOverlayGeometry.compositionDelta(
                    from: value.translation,
                    previewSize: previewSize,
                    compositionSize: state.compositionSize
                )

                switch handle {
                case .move:
                    let width = max(state.compositionSize.width, 1)
                    let height = max(state.compositionSize.height, 1)
                    let proposedX = width * CGFloat(start.anchorX) + CGFloat(start.positionX) + delta.x
                    let proposedY = height * CGFloat(start.anchorY) + CGFloat(start.positionY) + delta.y
                    let snapX = nearestSnap(proposedX, candidates: [0, width / 2, width], threshold: width * 8 / previewSize.width)
                    let snapY = nearestSnap(proposedY, candidates: [0, height / 2, height], threshold: height * 8 / previewSize.height)
                    updated.positionX = Double((snapX ?? proposedX) - width * CGFloat(start.anchorX))
                    updated.positionY = Double((snapY ?? proposedY) - height * CGFloat(start.anchorY))
                    verticalSnapGuide = snapX.map { $0 / width }
                    horizontalSnapGuide = snapY.map { 1 - $0 / height }
                case .scale(let index):
                    let startState = EditorTransformOverlayState(transform: start, sourceSize: state.sourceSize, compositionSize: state.compositionSize)
                    let points = EditorTransformOverlayGeometry.corners(for: startState)
                    guard points.indices.contains(index) else { return }
                    let center = EditorTransformOverlayGeometry.center(for: startState)
                    let startVector = CGPoint(
                        x: (points[index].x - center.x) * state.compositionSize.width,
                        y: -(points[index].y - center.y) * state.compositionSize.height
                    )
                    let currentVector = CGPoint(x: startVector.x + delta.x, y: startVector.y + delta.y)
                    let startDistance = hypot(startVector.x, startVector.y)
                    guard startDistance > 0.001 else { return }
                    let factor = min(max(hypot(currentVector.x, currentVector.y) / startDistance, 0.01), 20)
                    let scaleFactor = Double(factor)
                    updated.scaleX = min(max(start.scaleX * scaleFactor, 0), 2_000)
                    updated.scaleY = min(max(start.scaleY * scaleFactor, 0), 2_000)
                case .rotate:
                    let center = EditorTransformOverlayGeometry.center(for: EditorTransformOverlayState(transform: start, sourceSize: state.sourceSize, compositionSize: state.compositionSize))
                    let centerPoint = CGPoint(x: center.x * previewSize.width, y: center.y * previewSize.height)
                    let corners = EditorTransformOverlayGeometry.corners(for: EditorTransformOverlayState(transform: start, sourceSize: state.sourceSize, compositionSize: state.compositionSize)).map { CGPoint(x: $0.x * previewSize.width, y: $0.y * previewSize.height) }
                    let topMidpoint = CGPoint(x: (corners[2].x + corners[3].x) / 2, y: (corners[2].y + corners[3].y) / 2)
                    let startTop = CGPoint(x: topMidpoint.x, y: topMidpoint.y - 30)
                    let currentPoint = CGPoint(x: startTop.x + value.translation.width, y: startTop.y + value.translation.height)
                    let startVector = CGPoint(x: startTop.x - centerPoint.x, y: centerPoint.y - startTop.y)
                    let currentVector = CGPoint(x: currentPoint.x - centerPoint.x, y: centerPoint.y - currentPoint.y)
                    let startAngle = atan2(startVector.y, startVector.x)
                    let currentAngle = atan2(currentVector.y, currentVector.x)
                    updated.rotation = start.rotation + Double((currentAngle - startAngle) * 180 / .pi)
                }
                onChange(updated, false)
            }
            .onEnded { _ in
                if let gestureStart {
                    onChange(state.transform, true)
                    self.gestureStart = nil
                }
                verticalSnapGuide = nil
                horizontalSnapGuide = nil
            }
    }

    private func nearestSnap(_ value: CGFloat, candidates: [CGFloat], threshold: CGFloat) -> CGFloat? {
        guard let candidate = candidates.min(by: { abs($0 - value) < abs($1 - value) }),
              abs(candidate - value) <= threshold else { return nil }
        return candidate
    }
}
