import Foundation
import SwiftUI
import UIKit

struct FlowEffectToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? FlowTheme.accent : FlowTheme.separator)
                    .frame(width: 42, height: 24)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 18, height: 18)
                            .padding(3)
                    }
                    .animation(.easeOut(duration: 0.16), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

struct FlowEffectColorWheel: View {
    let title: String
    let color: Color
    let onChange: (Color) -> Void

    private var hsb: (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 1
        var alpha: CGFloat = 1
        UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (hue, saturation, brightness)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.7)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Circle().fill(color).frame(width: 18, height: 18)
                    .overlay(Circle().stroke(FlowTheme.separator, lineWidth: 1))
            }
            GeometryReader { geometry in
                let diameter = min(geometry.size.width, geometry.size.height)
                let radius = max(diameter / 2 - 8, 1)
                let wheelCenter = CGPoint(x: diameter / 2, y: diameter / 2)
                let gestureCenter = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                let markerAngle = hsb.hue * 2 * .pi
                let markerDistance = radius * hsb.saturation
                ZStack {
                    Circle().fill(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                .red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red
                            ]),
                            center: .center
                        )
                    )
                    Circle().fill(
                        RadialGradient(
                            gradient: Gradient(colors: [.white.opacity(0.98), .clear]),
                            center: .center,
                            startRadius: 0,
                            endRadius: radius
                        )
                    )
                    Circle().stroke(Color.white.opacity(0.22), lineWidth: 1)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(Color.black.opacity(0.8), lineWidth: 2))
                        .position(
                            x: wheelCenter.x + cos(markerAngle) * markerDistance,
                            y: wheelCenter.y + sin(markerAngle) * markerDistance
                        )
                }
                .frame(width: diameter, height: diameter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { gesture in
                            let dx = gesture.location.x - gestureCenter.x
                            let dy = gesture.location.y - gestureCenter.y
                            let distance = min(hypot(dx, dy), radius)
                            let hue = (atan2(dy, dx) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1)
                            let saturation = distance / radius
                            onChange(Color(
                                hue: Double(hue),
                                saturation: Double(saturation),
                                brightness: Double(hsb.brightness),
                                opacity: 1
                            ))
                        }
                )
            }
            .frame(height: 142)
        }
    }
}

struct FlowColorBalanceWheel: View {
    let title: String
    let red: Double
    let green: Double
    let blue: Double
    let onChange: (Double, Double, Double) -> Void

    var body: some View {
        let wheelX = red
        let wheelY = (green - blue) / sqrt(3)
        let angle = atan2(wheelY, wheelX)
        let hue = (angle / (2 * Double.pi) + 1).truncatingRemainder(dividingBy: 1)
        let strength = min(sqrt(wheelX * wheelX + wheelY * wheelY) / 100, 1)
        let initialColor = Color(hue: hue, saturation: strength, brightness: 0.5, opacity: 1)
        VStack(alignment: .leading, spacing: 8) {
            FlowEffectColorWheel(title: title, color: initialColor) { color in
                var hue: CGFloat = 0
                var saturation: CGFloat = 0
                var brightness: CGFloat = 1
                var alpha: CGFloat = 1
                UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
                let angle = Double(hue) * 2 * Double.pi
                let strength = Double(saturation) * 100
                onChange(
                    cos(angle) * strength,
                    cos(angle - 2 * Double.pi / 3) * strength,
                    cos(angle + 2 * Double.pi / 3) * strength
                )
            }
            HStack(spacing: 12) {
                Text("R \(Int(red.rounded()))")
                Text("G \(Int(green.rounded()))")
                Text("B \(Int(blue.rounded()))")
            }
            .font(.system(size: 8, weight: .semibold, design: .monospaced))
            .foregroundStyle(FlowTheme.secondaryText)
        }
    }
}

struct FlowCurveEditor: View {
    let title: String
    let points: [[Double]]
    let onChange: ([[Double]]) -> Void
    @State private var activePoint: Int?
    @State private var curveTool: CurveTool = .bezier
    @State private var pencilDraft: [[Double]]?

    private enum CurveTool: Equatable {
        case bezier
        case pencil
    }

    private static let maximumPoints = 256

    init(title: String, points: [[Double]], onChange: @escaping ([[Double]]) -> Void) {
        self.title = title
        self.points = points
        self.onChange = onChange
    }

    private var editablePoints: [[Double]] {
        guard points.count >= 2, points.allSatisfy({ $0.count >= 2 }) else {
            return [[0, 0], [1, 1]]
        }
        return points
    }

    private func screenPoint(_ point: [Double], in size: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(min(max(point[0], 0), 1)) * size.width,
            y: (1 - CGFloat(min(max(point[1], 0), 1))) * size.height
        )
    }

    private func curveToolButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.secondaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(selected ? FlowTheme.accent.opacity(0.12) : FlowTheme.elevated, in: Capsule())
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }

    private func smoothCurve() {
        var next = editablePoints
        guard next.count > 2 else { return }
        let original = next
        for index in 1..<(next.count - 1) {
            next[index][1] = (original[index - 1][1] + original[index][1] * 2 + original[index + 1][1]) / 4
        }
        onChange(next)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.7)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Text("CURVE")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
            }
            HStack(spacing: 7) {
                curveToolButton("Bezier", selected: curveTool == .bezier) {
                    curveTool = .bezier
                    pencilDraft = nil
                }
                curveToolButton("Pencil", selected: curveTool == .pencil) {
                    curveTool = .pencil
                    pencilDraft = nil
                }
                Spacer()
                Button("Smooth", action: smoothCurve)
                    .font(.system(size: 8, weight: .semibold))
                    .tint(FlowTheme.accent)
            }
            GeometryReader { geometry in
                let size = geometry.size
                Canvas { context, canvasSize in
                    for index in 0...4 {
                        let fraction = CGFloat(index) / 4
                        var grid = Path()
                        grid.move(to: CGPoint(x: fraction * canvasSize.width, y: 0))
                        grid.addLine(to: CGPoint(x: fraction * canvasSize.width, y: canvasSize.height))
                        grid.move(to: CGPoint(x: 0, y: fraction * canvasSize.height))
                        grid.addLine(to: CGPoint(x: canvasSize.width, y: fraction * canvasSize.height))
                        context.stroke(grid, with: .color(FlowTheme.separator), lineWidth: 0.7)
                    }

                    let values = editablePoints
                    var curve = Path()
                    if let first = values.first {
                        curve.move(to: screenPoint(first, in: canvasSize))
                    }
                    if values.count > 1 {
                        for index in 1..<values.count {
                            let previous = values[index - 1]
                            let current = values[index]
                            let before = index > 1 ? values[index - 2] : previous
                            let after = index + 1 < values.count ? values[index + 1] : current
                            let dx = max(current[0] - previous[0], 0.00001)
                            let startSlope = (current[1] - before[1]) / max(current[0] - before[0], 0.00001)
                            let endSlope = (after[1] - previous[1]) / max(after[0] - previous[0], 0.00001)
                            let controlOne = [previous[0] + dx / 3, previous[1] + startSlope * dx / 3]
                            let controlTwo = [current[0] - dx / 3, current[1] - endSlope * dx / 3]
                            curve.addCurve(
                                to: screenPoint(current, in: canvasSize),
                                control1: screenPoint(controlOne, in: canvasSize),
                                control2: screenPoint(controlTwo, in: canvasSize)
                            )
                        }
                    }
                    context.stroke(curve, with: .color(FlowTheme.accent), lineWidth: 2)
                    for point in values {
                        let location = screenPoint(point, in: canvasSize)
                        let marker = CGRect(x: location.x - 5, y: location.y - 5, width: 10, height: 10)
                        context.fill(Path(ellipseIn: marker), with: .color(FlowTheme.primaryText))
                        context.stroke(Path(ellipseIn: marker), with: .color(FlowTheme.accent), lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let x = min(max(Double(gesture.location.x / max(size.width, 1)), 0), 1)
                            let y = min(max(1 - Double(gesture.location.y / max(size.height, 1)), 0), 1)
                            if curveTool == .pencil {
                                guard x > 0.001, x < 0.999 else { return }
                                var next = pencilDraft ?? [[0, 0], [1, 1]]
                                let nearest = next.indices.dropFirst().dropLast().min {
                                    abs(next[$0][0] - x) < abs(next[$1][0] - x)
                                }
                                if let nearest, abs(next[nearest][0] - x) < 0.015 {
                                    next[nearest][1] = y
                                } else if next.count < Self.maximumPoints {
                                    let insertionIndex = next.firstIndex(where: { $0[0] > x }) ?? (next.count - 1)
                                    next.insert([x, y], at: insertionIndex)
                                }
                                pencilDraft = next
                                onChange(next)
                                return
                            }

                            let current = editablePoints
                            if activePoint == nil {
                                activePoint = current.indices.min { lhs, rhs in
                                    let left = screenPoint(current[lhs], in: size)
                                    let right = screenPoint(current[rhs], in: size)
                                    return hypot(left.x - gesture.location.x, left.y - gesture.location.y)
                                        < hypot(right.x - gesture.location.x, right.y - gesture.location.y)
                                }
                            }
                            guard let index = activePoint, current.indices.contains(index) else { return }
                            var next = current
                            if index == 0 {
                                next[index][0] = 0
                            } else if index == next.count - 1 {
                                next[index][0] = 1
                            } else {
                                let minimumX = next[index - 1][0] + 0.001
                                let maximumX = next[index + 1][0] - 0.001
                                next[index][0] = min(max(x, minimumX), maximumX)
                            }
                            next[index][1] = y
                            onChange(next)
                        }
                        .onEnded { _ in
                            activePoint = nil
                            if curveTool == .pencil { pencilDraft = nil }
                        }
                )
            }
            .frame(height: 132)
            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))

            HStack(spacing: 14) {
                Button("Reset") {
                    onChange([[0, 0], [1, 1]])
                    pencilDraft = nil
                }
                Spacer()
                Button("Add Point") {
                    var next = editablePoints
                    let insertionIndex = next.count - 1
                    let previous = next[insertionIndex - 1]
                    let last = next[insertionIndex]
                    next.insert([(previous[0] + last[0]) / 2, (previous[1] + last[1]) / 2], at: insertionIndex)
                    onChange(next)
                }
                .disabled(editablePoints.count >= EffectShaderABIV2.maximumPathPoints)
                Button("Remove") {
                    var next = editablePoints
                    next.remove(at: next.count - 2)
                    onChange(next)
                }
                .disabled(editablePoints.count <= 2)
            }
            .font(.system(size: 9, weight: .semibold))
            .tint(FlowTheme.accent)
            Text(curveTool == .bezier
                 ? "Bezier mode edits control points. Pencil mode draws a curve freehand."
                 : "Draw left-to-right to add freehand curve points. Changes apply while dragging.")
                .font(.system(size: 8))
                .foregroundStyle(FlowTheme.subtleText)
        }
    }
}

private final class EffectPreviewModel: ObservableObject {
    @Published var processed: UIImage?
    @Published private(set) var processedIdentity = "default"
    private let renderer = MetalEffectRenderer()
    private let revisionLock = NSLock()
    private let renderQueue = DispatchQueue(label: "com.flow.editor.effect-preview", qos: .userInitiated)
    private var revision = 0
    private var pendingRender: DispatchWorkItem?

    func render(
        _ effects: [TimelineEffect],
        packageEffects: [TimelinePackageEffect] = [],
        packages: [CompiledEffectPackage] = [],
        atFrame frame: Int = 0,
        sourceImage: UIImage? = nil,
        sourceIdentity: String = "default"
    ) {
        revisionLock.lock()
        revision += 1
        let currentRevision = revision
        revisionLock.unlock()

        pendingRender?.cancel()
        let original = sourceImage ?? EffectPreviewModel.sample
        guard !effects.isEmpty || !packageEffects.isEmpty else {
            processed = original
            processedIdentity = sourceIdentity
            return
        }
        let source = max(original.size.width, original.size.height) > 480
            ? (original.preparingThumbnail(of: CGSize(width: 480, height: 480)) ?? original)
            : original
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCurrent(revision: currentRevision) else { return }
            let packageNodes = packageEffects.compactMap { reference -> PackageEffectNode? in
                guard reference.isEnabled,
                      let package = packages.first(where: {
                          $0.manifest.id == reference.packageID &&
                          $0.manifest.supportsVersion(reference.packageVersion)
                      }) else { return nil }
                let overrides = EffectParameterEvaluator.evaluate(
                    definitions: package.manifest.parameters,
                    baseValues: reference.parameters,
                    keyframes: reference.keyframes ?? [],
                    atFrame: frame
                )
                return PackageEffectNode(
                    package: package,
                    parameterOverrides: overrides,
                    typedParameterOverrides: reference.typedParameters ?? [:]
                )
            }
            let result = self.renderer.render(image: source, effects: effects, packageEffects: packageNodes, atFrame: frame)
            DispatchQueue.main.async {
                guard self.isCurrent(revision: currentRevision) else { return }
                self.processed = result
                self.processedIdentity = sourceIdentity
            }
        }
        pendingRender = work
        renderQueue.async(execute: work)
    }

    private func isCurrent(revision expected: Int) -> Bool {
        revisionLock.lock()
        defer { revisionLock.unlock() }
        return revision == expected
    }

    deinit {
        pendingRender?.cancel()
    }

    static let sample: UIImage = {
        if let url = Bundle.main.url(
            forResource: "default-preview",
            withExtension: "jpg",
            subdirectory: "FlowEffects/Preview"
        ), let image = UIImage(contentsOfFile: url.path) {
            return image
        }

        let size = CGSize(width: 480, height: 270)
        return UIGraphicsImageRenderer(size: size).image { output in
            let rect = CGRect(origin: .zero, size: size)
            let colors = [UIColor(red: 0.08, green: 0.18, blue: 0.24, alpha: 1).cgColor,
                          UIColor(red: 0.10, green: 0.52, blue: 0.42, alpha: 1).cgColor,
                          UIColor(red: 0.78, green: 0.42, blue: 0.22, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.52, 1])!
            output.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            output.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.78).cgColor)
            output.cgContext.fillEllipse(in: CGRect(x: 270, y: 24, width: 130, height: 130))
            output.cgContext.setFillColor(UIColor.black.withAlphaComponent(0.22).cgColor)
            output.cgContext.fillEllipse(in: CGRect(x: 52, y: 108, width: 130, height: 130))
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 0, y: 220))
            path.addCurve(to: CGPoint(x: 480, y: 170), controlPoint1: CGPoint(x: 160, y: 40), controlPoint2: CGPoint(x: 320, y: 300))
            output.cgContext.setStrokeColor(UIColor.white.cgColor)
            output.cgContext.setLineWidth(7)
            output.cgContext.addPath(path.cgPath)
            output.cgContext.strokePath()
        }
    }()
}

struct EffectComparisonPreview: View {
    let effects: [TimelineEffect]
    var packageEffects: [TimelinePackageEffect] = []
    var installedPackages: [CompiledEffectPackage] = []
    var packageRevision = 0
    var currentFrame = 0
    var layerStartFrame = 0
    var sourceImage: UIImage? = nil
    var sourceIdentity = "default"
    @StateObject private var model = EffectPreviewModel()

    init(
        effects: [TimelineEffect],
        packageEffects: [TimelinePackageEffect] = [],
        installedPackages: [CompiledEffectPackage] = [],
        packageRevision: Int = 0,
        currentFrame: Int = 0,
        layerStartFrame: Int = 0,
        sourceImage: UIImage? = nil,
        sourceIdentity: String = "default"
    ) {
        self.effects = effects
        self.packageEffects = packageEffects
        self.installedPackages = installedPackages
        self.packageRevision = packageRevision
        self.currentFrame = currentFrame
        self.layerStartFrame = layerStartFrame
        self.sourceImage = sourceImage
        self.sourceIdentity = sourceIdentity
    }

    private var originalImage: UIImage {
        sourceImage ?? EffectPreviewModel.sample
    }

    private var effectedImage: UIImage {
        model.processedIdentity == sourceIdentity ? (model.processed ?? originalImage) : originalImage
    }

    private var hasAnimatedEffects: Bool {
        effects.contains(where: { !($0.keyframes ?? []).isEmpty })
            || packageEffects.contains(where: { !(($0.keyframes ?? []).isEmpty) })
    }

    private var renderFrame: Int {
        hasAnimatedEffects ? max(currentFrame - layerStartFrame, 0) : 0
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                previewImage(originalImage, size: size)
                    .overlay(alignment: .topLeading) {
                        previewLabel("ORIGINAL")
                    }

                previewImage(effectedImage, size: size)
                    .mask(alignment: .trailing) {
                        Rectangle()
                            .frame(width: size.width / 2, height: size.height)
                    }
                    .overlay(alignment: .topTrailing) {
                        previewLabel("EFFECT")
                    }

                Rectangle()
                    .fill(Color.white.opacity(0.88))
                    .frame(width: 1.5, height: size.height)
                    .offset(x: size.width / 2 - 0.75)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, lineWidth: 1))
        }
        .onAppear {
            model.render(effects, packageEffects: packageEffects, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
        .onChange(of: effects) {
            model.render($0, packageEffects: packageEffects, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
        .onChange(of: packageEffects) {
            model.render(effects, packageEffects: $0, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
        .onChange(of: packageRevision) { _ in
            model.render(effects, packageEffects: packageEffects, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
        .onChange(of: renderFrame) { _ in
            model.render(effects, packageEffects: packageEffects, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
        .onChange(of: sourceIdentity) { _ in
            model.render(effects, packageEffects: packageEffects, packages: installedPackages, atFrame: renderFrame, sourceImage: sourceImage, sourceIdentity: sourceIdentity)
        }
    }

    private func previewImage(_ image: UIImage, size: CGSize) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private func previewLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 7, weight: .heavy, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(7)
    }
}
