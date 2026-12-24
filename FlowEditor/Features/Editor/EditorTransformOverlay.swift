import SwiftUI

struct EditorTransformOverlayState: Equatable {
    let layerID: UUID
    let transform: TimelineTransform
    let sourceSize: CGSize
    let compositionSize: CGSize
}

enum TimelineTransformOverlayGeometry {
    static func normalizedAnchorPoint(for transform: TimelineTransform, compositionSize: CGSize) -> CGPoint {
        normalizedCenter(for: transform, compositionSize: compositionSize)
    }

    static func normalizedCenter(for transform: TimelineTransform, compositionSize: CGSize) -> CGPoint {
        let width = max(compositionSize.width, 1)
        let height = max(compositionSize.height, 1)
        return CGPoint(
            x: (width * CGFloat(transform.anchorX) + CGFloat(transform.positionX)) / width,
            y: (height * (1 - CGFloat(transform.anchorY)) - CGFloat(transform.positionY)) / height
        )
    }

    static func transformedCorners(
        for transform: TimelineTransform,
        sourceSize: CGSize,
        compositionSize: CGSize
    ) -> [CGPoint] {
        let width = max(compositionSize.width, 1)
        let height = max(compositionSize.height, 1)
        let sourceWidth = max(sourceSize.width.isFinite ? sourceSize.width : 1, 1)
        let sourceHeight = max(sourceSize.height.isFinite ? sourceSize.height : 1, 1)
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
        let centerX = width * CGFloat(transform.anchorX) + CGFloat(transform.positionX)
        let centerY = height * (1 - CGFloat(transform.anchorY)) - CGFloat(transform.positionY)
        let halfWidth = sourceWidth / 2
        let halfHeight = sourceHeight / 2
        let localCorners = [
            CGPoint(x: -halfWidth, y: -halfHeight),
            CGPoint(x: halfWidth, y: -halfHeight),
            CGPoint(x: halfWidth, y: halfHeight),
            CGPoint(x: -halfWidth, y: halfHeight)
        ]

        return localCorners.map { point in
            let x = a * point.x - c * point.y
            let y = -b * point.x + d * point.y
            return CGPoint(x: (centerX + x) / width, y: (centerY + y) / height)
        }
    }

    static func moved(
        _ transform: TimelineTransform,
        by translation: CGSize,
        compositionSize: CGSize,
        snapThreshold: CGFloat
    ) -> (transform: TimelineTransform, snappedX: Bool, snappedY: Bool) {
        var updated = transform
        let width = max(compositionSize.width.isFinite ? compositionSize.width : 0, 1)
        let height = max(compositionSize.height.isFinite ? compositionSize.height : 0, 1)
        let dx = translation.width.isFinite ? Double(translation.width) : 0
        let dy = translation.height.isFinite ? Double(translation.height) : 0
        updated.positionX += dx
        updated.positionY -= dy
        let threshold = Double(max(snapThreshold.isFinite ? snapThreshold : 0, 0))
        let centerX = Double(width) * updated.anchorX + updated.positionX
        let centerY = Double(height) * (1 - updated.anchorY) - updated.positionY
        let snappedX = abs(centerX - Double(width) / 2) <= threshold
        let snappedY = abs(centerY - Double(height) / 2) <= threshold
        if snappedX { updated.positionX = Double(width) * (0.5 - updated.anchorX) }
        if snappedY { updated.positionY = Double(height) * (0.5 - updated.anchorY) }
        return (updated, snappedX, snappedY)
    }

    static func scaled(_ transform: TimelineTransform, by factor: Double) -> TimelineTransform {
        guard factor.isFinite else { return transform }
        var updated = transform
        updated.scaleX = min(max(transform.scaleX * factor, 0), 800)
        updated.scaleY = min(max(transform.scaleY * factor, 0), 800)
        return updated
    }

    static func rotated(_ transform: TimelineTransform, from startVector: CGPoint, to currentVector: CGPoint) -> TimelineTransform {
        guard startVector.x.isFinite, startVector.y.isFinite,
              currentVector.x.isFinite, currentVector.y.isFinite else { return transform }
        let startAngle = atan2(startVector.y, startVector.x)
        let currentAngle = atan2(currentVector.y, currentVector.x)
        var delta = (currentAngle - startAngle) * 180 / .pi
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        var updated = transform
        updated.rotation = min(max(transform.rotation - Double(delta), -360), 360)
        return updated
    }
}

struct EditorTransformOverlayView: View {
    let state: EditorTransformOverlayState
    let onChange: (TimelineTransform, Bool) -> Void

    @State private var dragBaseline: TimelineTransform?
    @State private var dragStartPoint: CGPoint?
    @State private var dragStartCenter: CGPoint?
    @State private var snapX = false
    @State private var snapY = false

    var body: some View {
        GeometryReader { geometry in
            let safeWidth = max(geometry.size.width, 1)
            let safeHeight = max(geometry.size.height, 1)
            let compositionWidth = max(state.compositionSize.width, 1)
            let compositionHeight = max(state.compositionSize.height, 1)
            let points = TimelineTransformOverlayGeometry.transformedCorners(
                for: state.transform,
                sourceSize: state.sourceSize,
                compositionSize: state.compositionSize
            ).map { CGPoint(x: $0.x * safeWidth, y: $0.y * safeHeight) }
            let center = TimelineTransformOverlayGeometry.normalizedCenter(
                for: state.transform,
                compositionSize: state.compositionSize
            )
            let centerPoint = CGPoint(x: center.x * safeWidth, y: center.y * safeHeight)
            let guideX = center.x * safeWidth
            let guideY = center.y * safeHeight
            let topMid = midpoint(points[0], points[1])
            let outward = CGPoint(x: topMid.x - centerPoint.x, y: topMid.y - centerPoint.y)
            let outwardLength = max(hypot(outward.x, outward.y), 1)
            let rotationHandle = CGPoint(
                x: topMid.x + outward.x / outwardLength * 26,
                y: topMid.y + outward.y / outwardLength * 26
            )
            let outline = polygon(points)

            ZStack {
                if snapX {
                    Path { path in
                        path.move(to: CGPoint(x: guideX, y: 0))
                        path.addLine(to: CGPoint(x: guideX, y: safeHeight))
                    }
                    .stroke(FlowTheme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                if snapY {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: guideY))
                        path.addLine(to: CGPoint(x: safeWidth, y: guideY))
                    }
                    .stroke(FlowTheme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }

                outline
                    .stroke(FlowTheme.accent, lineWidth: 1.25)
                    .allowsHitTesting(false)

                outline
                    .fill(Color.white.opacity(0.001))
                    .contentShape(outline)
                    .gesture(moveGesture(
                        scaleX: safeWidth / compositionWidth,
                        scaleY: safeHeight / compositionHeight
                    ))

                Path { path in
                    path.move(to: topMid)
                    path.addLine(to: rotationHandle)
                }
                .stroke(FlowTheme.accent, lineWidth: 1)
                .allowsHitTesting(false)

                ForEach(points.indices, id: \.self) { index in
                    let point = points[index]
                    Circle()
                        .fill(FlowTheme.primaryText)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(FlowTheme.accent, lineWidth: 1.5))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                        .position(point)
                        .gesture(scaleGesture(at: point, center: centerPoint))
                        .accessibilityLabel("Scale layer bounds")
                        .accessibilityIdentifier("editor.preview.transform.scaleHandle")
                }

                Circle()
                    .fill(FlowTheme.accent)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(FlowTheme.primaryText, lineWidth: 1.5))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
                    .position(rotationHandle)
                    .gesture(rotationGesture(at: rotationHandle, center: centerPoint))
                    .accessibilityLabel("Rotate layer")
                    .accessibilityIdentifier("editor.preview.transform.rotationHandle")
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("editor.preview.transformOverlay")
        }
        .allowsHitTesting(true)
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
        }
    }

    private func midpoint(_ first: CGPoint, _ second: CGPoint) -> CGPoint {
        CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2)
    }

    private func moveGesture(scaleX: CGFloat, scaleY: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let baseline = dragBaseline ?? state.transform
                if dragBaseline == nil { dragBaseline = baseline }
                let translation = CGSize(
                    width: value.translation.width / max(scaleX, 0.0001),
                    height: value.translation.height / max(scaleY, 0.0001)
                )
                let result = TimelineTransformOverlayGeometry.moved(
                    baseline,
                    by: translation,
                    compositionSize: state.compositionSize,
                    snapThreshold: 8 / max(min(scaleX, scaleY), 0.0001)
                )
                snapX = result.snappedX
                snapY = result.snappedY
                onChange(result.transform, true)
            }
            .onEnded { value in
                let baseline = dragBaseline ?? state.transform
                let translation = CGSize(
                    width: value.translation.width / max(scaleX, 0.0001),
                    height: value.translation.height / max(scaleY, 0.0001)
                )
                let result = TimelineTransformOverlayGeometry.moved(
                    baseline,
                    by: translation,
                    compositionSize: state.compositionSize,
                    snapThreshold: 8 / max(min(scaleX, scaleY), 0.0001)
                )
                onChange(result.transform, false)
                dragBaseline = nil
                snapX = false
                snapY = false
            }
    }

    private func scaleGesture(at point: CGPoint, center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let baseline = dragBaseline ?? state.transform
                if dragBaseline == nil {
                    dragBaseline = baseline
                    dragStartPoint = point
                    dragStartCenter = center
                }
                let origin = dragStartPoint ?? point
                let pivot = dragStartCenter ?? center
                let startVector = CGPoint(x: origin.x - pivot.x, y: origin.y - pivot.y)
                let currentVector = CGPoint(
                    x: startVector.x + value.translation.width,
                    y: startVector.y + value.translation.height
                )
                let startDistance = max(hypot(startVector.x, startVector.y), 1)
                let factor = Double(hypot(currentVector.x, currentVector.y) / startDistance)
                onChange(TimelineTransformOverlayGeometry.scaled(baseline, by: factor), true)
            }
            .onEnded { value in
                let baseline = dragBaseline ?? state.transform
                let origin = dragStartPoint ?? point
                let pivot = dragStartCenter ?? center
                let startVector = CGPoint(x: origin.x - pivot.x, y: origin.y - pivot.y)
                let currentVector = CGPoint(
                    x: startVector.x + value.translation.width,
                    y: startVector.y + value.translation.height
                )
                let startDistance = max(hypot(startVector.x, startVector.y), 1)
                let factor = Double(hypot(currentVector.x, currentVector.y) / startDistance)
                onChange(TimelineTransformOverlayGeometry.scaled(baseline, by: factor), false)
                dragBaseline = nil
                dragStartPoint = nil
                dragStartCenter = nil
            }
    }

    private func rotationGesture(at point: CGPoint, center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let baseline = dragBaseline ?? state.transform
                if dragBaseline == nil {
                    dragBaseline = baseline
                    dragStartPoint = point
                    dragStartCenter = center
                }
                let origin = dragStartPoint ?? point
                let pivot = dragStartCenter ?? center
                let startVector = CGPoint(x: origin.x - pivot.x, y: origin.y - pivot.y)
                let currentVector = CGPoint(
                    x: startVector.x + value.translation.width,
                    y: startVector.y + value.translation.height
                )
                onChange(TimelineTransformOverlayGeometry.rotated(baseline, from: startVector, to: currentVector), true)
            }
            .onEnded { value in
                let baseline = dragBaseline ?? state.transform
                let origin = dragStartPoint ?? point
                let pivot = dragStartCenter ?? center
                let startVector = CGPoint(x: origin.x - pivot.x, y: origin.y - pivot.y)
                let currentVector = CGPoint(
                    x: startVector.x + value.translation.width,
                    y: startVector.y + value.translation.height
                )
                onChange(TimelineTransformOverlayGeometry.rotated(baseline, from: startVector, to: currentVector), false)
                dragBaseline = nil
                dragStartPoint = nil
                dragStartCenter = nil
            }
    }
}
