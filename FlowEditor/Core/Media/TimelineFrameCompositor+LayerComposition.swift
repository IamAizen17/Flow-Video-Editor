import AVFoundation
import CoreImage
import Foundation
import UIKit
import ImageIO

extension CGPoint {
    static func interpolate(from start: CGPoint, to end: CGPoint, fraction: CGFloat) -> CGPoint {
        CGPoint(
            x: start.x + (end.x - start.x) * fraction,
            y: start.y + (end.y - start.y) * fraction
        )
    }

    static func quadratic(from start: CGPoint, control: CGPoint, to end: CGPoint, t: CGFloat) -> CGPoint {
        let inverse = 1 - t
        let inverseSquared = inverse * inverse
        let tSquared = t * t
        let controlWeight = 2 * inverse * t
        return CGPoint(
            x: inverseSquared * start.x + controlWeight * control.x + tSquared * end.x,
            y: inverseSquared * start.y + controlWeight * control.y + tSquared * end.y
        )
    }

    static func cubic(from start: CGPoint, control1: CGPoint, control2: CGPoint, to end: CGPoint, t: CGFloat) -> CGPoint {
        let inverse = 1 - t
        let inverseSquared = inverse * inverse
        let tSquared = t * t
        let startWeight = inverseSquared * inverse
        let firstControlWeight = 3 * inverseSquared * t
        let secondControlWeight = 3 * inverse * tSquared
        let endWeight = tSquared * t
        return CGPoint(
            x: startWeight * start.x + firstControlWeight * control1.x + secondControlWeight * control2.x + endWeight * end.x,
            y: startWeight * start.y + firstControlWeight * control1.y + secondControlWeight * control2.y + endWeight * end.y
        )
    }
}

struct TextGlyphLayoutItem {
    let text: String
    let rect: CGRect
    let characterIndex: Int
}

final class TextGlyphLayoutBox {
    let items: [TextGlyphLayoutItem]
    let attributes: [NSAttributedString.Key: Any]
    let characterCount: Int

    init(items: [TextGlyphLayoutItem], attributes: [NSAttributedString.Key: Any], characterCount: Int) {
        self.items = items
        self.attributes = attributes
        self.characterCount = characterCount
    }
}

extension TimelineFrameCompositor {
    func makeCompositionLayerImage(
        _ source: CIImage,
        for layer: TimelineLayer,
        composition: TimelineComposition,
        frame: Int,
        renderScale: CGFloat,
        sourceSize: CGSize? = nil,
        outputBounds: CGRect
    ) -> CIImage? {
        let canvas = CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height))
        let transform = resolvedTransform(for: layer, composition: composition, frame: frame)
        let layerSize: CGSize
        if layer.source == .shape, let shape = layer.shape {
            layerSize = CGSize(width: max(CGFloat(shape.width), 1), height: max(CGFloat(shape.height), 1))
        } else if layer.source == .media, let sourceSize,
                  sourceSize.width > 0, sourceSize.height > 0 {
            layerSize = sourceSize
        } else {
            layerSize = canvas
        }
        let drawRect = CGRect(
            x: canvas.width / 2 - layerSize.width / 2,
            y: canvas.height / 2 - layerSize.height / 2,
            width: layerSize.width,
            height: layerSize.height
        )
        let pixelRect = CGRect(
            x: drawRect.minX * renderScale,
            y: drawRect.minY * renderScale,
            width: drawRect.width * renderScale,
            height: drawRect.height * renderScale
        )
        guard pixelRect.width > 0, pixelRect.height > 0,
              source.extent.width > 0, source.extent.height > 0 else { return nil }

        let resized = source.transformed(by: CGAffineTransform(
            scaleX: pixelRect.width / source.extent.width,
            y: pixelRect.height / source.extent.height
        ))
        var layerImage = resized.transformed(by: CGAffineTransform(
            translationX: pixelRect.minX - resized.extent.minX,
            y: pixelRect.minY - resized.extent.minY
        ))

        if let shadow = layer.shadow, shadow.isEnabled, shadow.opacity > 0 {
            let alphaMask = layerImage.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
            let blurred = alphaMask
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(shadow.blurRadius * Double(renderScale), 0)])
                .cropped(to: outputBounds)
            let shadowColor = CIColor(color: color(shadow.colorHex))
            let opacity = CGFloat(min(max(shadow.opacity, 0), 1))
            let coloredShadow = blurred.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: shadowColor.red, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: shadowColor.green, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: shadowColor.blue, w: 0),
                "inputAVector": CIVector(x: opacity, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ]).transformed(by: CGAffineTransform(
                translationX: CGFloat(shadow.offsetX) * renderScale,
                y: -CGFloat(shadow.offsetY) * renderScale
            )).cropped(to: outputBounds)
            layerImage = layerImage.composited(over: coloredShadow)
        }

        if let border = layer.border, border.width > 0 {
            let borderFormat = UIGraphicsImageRendererFormat()
            borderFormat.scale = 1
            let borderRenderer = UIGraphicsImageRenderer(size: pixelRect.size, format: borderFormat)
            let borderImage = borderRenderer.image { output in
                let rect = CGRect(origin: .zero, size: pixelRect.size).insetBy(
                    dx: CGFloat(border.width) * renderScale / 2,
                    dy: CGFloat(border.width) * renderScale / 2
                )
                let path = UIBezierPath(
                    roundedRect: rect,
                    cornerRadius: CGFloat(border.cornerRadius) * renderScale
                )
                output.cgContext.setStrokeColor(color(border.colorHex).cgColor)
                output.cgContext.setLineWidth(CGFloat(border.width) * renderScale)
                output.cgContext.addPath(path.cgPath)
                output.cgContext.strokePath()
            }
            if let cgImage = borderImage.cgImage {
                let borderCI = CIImage(cgImage: cgImage).transformed(by: CGAffineTransform(
                    translationX: pixelRect.minX,
                    y: pixelRect.minY
                ))
                layerImage = borderCI.composited(over: layerImage)
            }
        }

        // Anchor coordinates place the layer center in composition space.
        // Position offsets use the same composition-space axis convention as
        // the compositor's CIImage output coordinates.
        let sourceCenterX = drawRect.midX * renderScale
        let sourceCenterY = drawRect.midY * renderScale
        let positionX = (canvas.width * CGFloat(transform.anchorX) + CGFloat(transform.positionX)) * renderScale
        let positionY = (canvas.height * CGFloat(transform.anchorY) + CGFloat(transform.positionY)) * renderScale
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
        // Apply scale, rotation and skew around the layer's geometric center,
        // then place that center at the normalized anchor position plus offset.
        let tx = positionX - a * sourceCenterX - c * sourceCenterY
        let ty = positionY - b * sourceCenterX - d * sourceCenterY
        let ciTransform = CGAffineTransform(
            a: a,
            b: b,
            c: c,
            d: d,
            tx: tx,
            ty: ty
        )
        layerImage = layerImage.transformed(by: ciTransform).cropped(to: outputBounds)

        let opacity = CGFloat(min(max(transform.opacity / 100, 0), 1))
        if opacity < 1 {
            layerImage = layerImage.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity)
            ]).cropped(to: outputBounds)
        }
        return layerImage
    }

    func applyMatte(
        _ image: CIImage,
        matte: CIImage,
        mode: TimelineMatteMode,
        bounds: CGRect
    ) -> CIImage {
        var mask = matte
        if mode == .alpha || mode == .alphaInverted {
            mask = mask.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)
            ])
        }
        if mode == .alphaInverted || mode == .lumaInverted {
            mask = mask.applyingFilter("CIColorInvert")
        }
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: bounds),
            kCIInputMaskImageKey: mask
        ]).cropped(to: bounds)
    }

    func blendLayer(
        _ foreground: CIImage,
        over background: CIImage,
        mode: TimelineBlendMode,
        bounds: CGRect
    ) -> CIImage {
        let filterName: String?
        switch mode {
        case .normal: filterName = nil
        case .multiply: filterName = "CIMultiplyBlendMode"
        case .screen: filterName = "CIScreenBlendMode"
        case .overlay: filterName = "CIOverlayBlendMode"
        case .darken: filterName = "CIDarkenBlendMode"
        case .lighten: filterName = "CILightenBlendMode"
        case .difference: filterName = "CIDifferenceBlendMode"
        case .add: filterName = "CIAdditionCompositing"
        }
        guard let filterName else { return foreground.composited(over: background).cropped(to: bounds) }
        return foreground.applyingFilter(filterName, parameters: [
            kCIInputBackgroundImageKey: background
        ]).cropped(to: bounds)
    }


    func evaluatedTransform(for layer: TimelineLayer, composition: TimelineComposition, frame: Int) -> TimelineTransform {
        var transform = layer.transform
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: frame, layerStartFrame: layer.startFrame)
        func value(_ property: String, fallback: [Double]) -> [Double] {
            TimelineGraphEngine.compiledEvaluator(
                compositionID: composition.id,
                compositionRevision: composition.revision,
                layerID: layer.id,
                property: property,
                keyframes: layer.keyframes,
                fallback: fallback
            ).value(at: Double(localFrame))
        }
        let anchor = value("anchor", fallback: [transform.anchorX, transform.anchorY])
        let position = value("position", fallback: [transform.positionX, transform.positionY])
        let scale = value("scale", fallback: [transform.scaleX, transform.scaleY])
        let rotation = value("rotation", fallback: [transform.rotation])
        let opacity = value("opacity", fallback: [transform.opacity])
        let skew = value("skew", fallback: [transform.skewX, transform.skewY])
        if anchor.count > 1 { transform.anchorX = anchor[0]; transform.anchorY = anchor[1] }
        if position.count > 1 { transform.positionX = position[0]; transform.positionY = position[1] }
        if scale.count > 1 { transform.scaleX = scale[0]; transform.scaleY = scale[1] }
        if let value = rotation.first { transform.rotation = value }
        if let value = opacity.first { transform.opacity = value }
        if skew.count > 1 { transform.skewX = skew[0]; transform.skewY = skew[1] }
        return transform
    }

    func resolvedTransform(for layer: TimelineLayer, composition: TimelineComposition, frame: Int) -> TimelineTransform {
        var result = evaluatedTransform(for: layer, composition: composition, frame: frame)
        var parentID = layer.parentLayerID
        var visited = Set<UUID>()
        while let id = parentID, visited.insert(id).inserted,
              let parent = composition.layers.first(where: { $0.id == id }) {
            let parentTransform = evaluatedTransform(for: parent, composition: composition, frame: frame)
            let scaledX = result.positionX * parentTransform.scaleX / 100
            let scaledY = result.positionY * parentTransform.scaleY / 100
            let angle = parentTransform.rotation * .pi / 180
            result.positionX = parentTransform.positionX + scaledX * cos(angle) - scaledY * sin(angle)
            result.positionY = parentTransform.positionY + scaledX * sin(angle) + scaledY * cos(angle)
            result.scaleX *= parentTransform.scaleX / 100
            result.scaleY *= parentTransform.scaleY / 100
            result.rotation += parentTransform.rotation
            result.skewX += parentTransform.skewX
            result.skewY += parentTransform.skewY
            result.opacity = result.opacity * parentTransform.opacity / 100
            parentID = parent.parentLayerID
        }
        return result
    }

    func localTransform(
        fromResolvedTransform resolved: TimelineTransform,
        for layer: TimelineLayer,
        composition: TimelineComposition,
        frame: Int
    ) -> TimelineTransform? {
        let localBaseline = evaluatedTransform(for: layer, composition: composition, frame: frame)
        var result = resolved
        var parentTransforms: [TimelineTransform] = []
        var parentID = layer.parentLayerID
        var visited = Set<UUID>()

        while let id = parentID, visited.insert(id).inserted,
              let parent = composition.layers.first(where: { $0.id == id }) {
            parentTransforms.append(evaluatedTransform(for: parent, composition: composition, frame: frame))
            parentID = parent.parentLayerID
        }

        for parent in parentTransforms.reversed() {
            let scaleX = parent.scaleX / 100
            let scaleY = parent.scaleY / 100
            guard scaleX.isFinite, scaleY.isFinite,
                  abs(scaleX) > 0.000001, abs(scaleY) > 0.000001 else { return nil }

            let deltaX = result.positionX - parent.positionX
            let deltaY = result.positionY - parent.positionY
            let angle = parent.rotation * .pi / 180
            let cosine = cos(angle)
            let sine = sin(angle)

            result.positionX = (deltaX * cosine + deltaY * sine) / scaleX
            result.positionY = (-deltaX * sine + deltaY * cosine) / scaleY
            result.scaleX /= scaleX
            result.scaleY /= scaleY
            result.rotation -= parent.rotation
        }

        result.anchorX = localBaseline.anchorX
        result.anchorY = localBaseline.anchorY
        result.skewX = localBaseline.skewX
        result.skewY = localBaseline.skewY
        result.opacity = localBaseline.opacity
        return result
    }

    static func cgBlendMode(for mode: TimelineBlendMode) -> CGBlendMode {
        switch mode {
        case .normal: return .normal
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .darken: return .darken
        case .lighten: return .lighten
        case .difference: return .difference
        case .add: return .plusLighter
        }
    }

    func renderShape(
        _ shape: TimelineShape,
        scale: CGFloat,
        frame: Int,
        composition: TimelineComposition,
        layer: TimelineLayer
    ) -> UIImage {
        let scale = max(scale.isFinite ? scale : 1, 0.01)
        let size = CGSize(width: CGFloat(shape.width) * scale, height: CGFloat(shape.height) * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { output in
            let strokeWidth = CGFloat(shape.strokeWidth) * scale
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
            var scaledShape = shape
            scaledShape.cornerRadius *= Double(scale)
            scaledShape.strokeWidth *= Double(scale)
            let path = shapePath(scaledShape, rect: rect, frame: frame, composition: composition, layer: layer)
            let hasTrimPaths = shape.operators?.contains(where: { $0.isEnabled && $0.kind == .trimPaths }) == true
            if hasTrimPaths || shape.kind == .ring || shape.kind == .line || shape.kind == .path {
                output.cgContext.setStrokeColor(color(shape.strokeHex ?? shape.fillHex).cgColor)
                output.cgContext.setLineWidth(max(strokeWidth, min(size.width, size.height) * 0.01))
                output.cgContext.setLineCap(.round)
                output.cgContext.setLineJoin(.round)
                output.cgContext.addPath(path.cgPath)
                output.cgContext.strokePath()
                return
            }
            output.cgContext.setFillColor(color(shape.fillHex).cgColor)
            output.cgContext.addPath(path.cgPath)
            output.cgContext.drawPath(using: .fill)
            if let stroke = shape.strokeHex, shape.strokeWidth > 0 {
                output.cgContext.setStrokeColor(color(stroke).cgColor)
                output.cgContext.setLineWidth(strokeWidth)
                output.cgContext.addPath(path.cgPath)
                output.cgContext.strokePath()
            }
        }
    }

    func shapePath(
        _ shape: TimelineShape,
        rect: CGRect,
        frame: Int,
        composition: TimelineComposition,
        layer: TimelineLayer
    ) -> UIBezierPath {
        let basePath: UIBezierPath
        switch shape.kind {
        case .rectangle:
            basePath = UIBezierPath(rect: rect)
        case .roundedRectangle:
            basePath = UIBezierPath(roundedRect: rect, cornerRadius: CGFloat(shape.cornerRadius))
        case .ellipse, .ring:
            basePath = UIBezierPath(ovalIn: rect)
        case .line:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            basePath = path
        case .path:
            let path = UIBezierPath()
            guard let first = shape.points.first else { return path }
            path.move(to: CGPoint(x: rect.minX + CGFloat(first[0]) * rect.width, y: rect.minY + CGFloat(first[1]) * rect.height))
            for point in shape.points.dropFirst() {
                path.addLine(to: CGPoint(x: rect.minX + CGFloat(point[0]) * rect.width, y: rect.minY + CGFloat(point[1]) * rect.height))
            }
            basePath = path
        default:
            let points = shape.points.count >= 3 ? shape.points : shape.kind.defaultPoints
            let path = UIBezierPath()
            guard let first = points.first else { return path }
            path.move(to: CGPoint(x: rect.minX + CGFloat(first[0]) * rect.width, y: rect.minY + CGFloat(first[1]) * rect.height))
            for point in points.dropFirst() {
                path.addLine(to: CGPoint(x: rect.minX + CGFloat(point[0]) * rect.width, y: rect.minY + CGFloat(point[1]) * rect.height))
            }
            path.close()
            basePath = path
        }

        var result = basePath
        for shapeOperator in shape.operators ?? [] where shapeOperator.isEnabled {
            guard shapeOperator.kind == .trimPaths else { continue }
            let operatorKeyframes = shapeOperator.keyframes ?? []
            func operatorValue(_ property: String, fallback: Double) -> Double {
                TimelineGraphEngine.compiledEvaluator(
                    compositionID: composition.id,
                    compositionRevision: composition.revision,
                    layerID: layer.id,
                    property: "shapeOperator:\(shapeOperator.id.uuidString):\(property)",
                    keyframes: operatorKeyframes,
                    fallback: [fallback]
                ).value(at: Double(frame)).first ?? fallback
            }
            let start = operatorValue("trimStart", fallback: shapeOperator.startPercent)
            let end = operatorValue("trimEnd", fallback: shapeOperator.endPercent)
            let offset = operatorValue("trimOffset", fallback: shapeOperator.offsetPercent)
            result = trimmedPath(result, startPercent: start, endPercent: end, offsetPercent: offset)
        }
        return result
    }

    func trimmedPath(
        _ path: UIBezierPath,
        startPercent: Double,
        endPercent: Double,
        offsetPercent: Double
    ) -> UIBezierPath {
        if endPercent - startPercent >= 100 { return path }
        let points = flattenedPoints(path.cgPath)
        guard points.count > 1 else { return UIBezierPath() }
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let totalLength = lengths.reduce(0, +)
        guard totalLength > 0.001 else { return UIBezierPath() }

        func normalized(_ value: Double) -> Double {
            let remainder = value.truncatingRemainder(dividingBy: 100)
            return remainder < 0 ? remainder + 100 : remainder
        }
        let startUnit = normalized(startPercent + offsetPercent) / 100
        let endUnit = normalized(endPercent + offsetPercent) / 100
        if abs(startUnit - endUnit) < 0.000001 { return UIBezierPath() }
        let startDistance = CGFloat(startUnit) * totalLength
        let endDistance = CGFloat(endUnit) * totalLength
        let result = UIBezierPath()

        func appendRange(_ lower: CGFloat, _ upper: CGFloat) {
            guard upper > lower else { return }
            var distance: CGFloat = 0
            var hasStarted = false
            for index in lengths.indices {
                let segmentLength = lengths[index]
                let segmentEnd = distance + segmentLength
                let overlapStart = max(lower, distance)
                let overlapEnd = min(upper, segmentEnd)
                if overlapEnd > overlapStart, segmentLength > 0 {
                    let first = CGPoint.interpolate(
                        from: points[index],
                        to: points[index + 1],
                        fraction: (overlapStart - distance) / segmentLength
                    )
                    let last = CGPoint.interpolate(
                        from: points[index],
                        to: points[index + 1],
                        fraction: (overlapEnd - distance) / segmentLength
                    )
                    if !hasStarted {
                        result.move(to: first)
                        hasStarted = true
                    } else {
                        result.addLine(to: first)
                    }
                    result.addLine(to: last)
                }
                distance = segmentEnd
            }
        }

        if endDistance > startDistance {
            appendRange(startDistance, endDistance)
        } else {
            appendRange(startDistance, totalLength)
            appendRange(0, endDistance)
        }
        return result
    }

    func flattenedPoints(_ path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        func append(_ point: CGPoint) {
            if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 0.001 { return }
            points.append(point)
        }
        path.applyWithBlock { elementPointer in
            let element = elementPointer.pointee
            switch element.type {
            case .moveToPoint:
                current = element.points[0]
                subpathStart = current
                append(current)
            case .addLineToPoint:
                current = element.points[0]
                append(current)
            case .addQuadCurveToPoint:
                let control = element.points[0]
                let end = element.points[1]
                let origin = current
                for step in 1...16 {
                    let t = CGFloat(step) / 16
                    append(CGPoint.quadratic(from: origin, control: control, to: end, t: t))
                }
                current = end
            case .addCurveToPoint:
                let control1 = element.points[0]
                let control2 = element.points[1]
                let end = element.points[2]
                let origin = current
                for step in 1...24 {
                    let t = CGFloat(step) / 24
                    append(CGPoint.cubic(from: origin, control1: control1, control2: control2, to: end, t: t))
                }
                current = end
            case .closeSubpath:
                append(subpathStart)
                current = subpathStart
            @unknown default:
                break
            }
        }
        return points
    }


    func renderText(_ text: String, style: TimelineTextStyle, size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let paragraph = NSMutableParagraphStyle()
            switch style.alignment {
            case .left: paragraph.alignment = .left
            case .center: paragraph.alignment = .center
            case .right: paragraph.alignment = .right
            }
            paragraph.lineSpacing = CGFloat(max(style.lineSpacing, 0))
            let fontSize = CGFloat(min(max(style.fontSize, 8), 512))
            let registeredFont = style.fontPostScriptName.flatMap { UIFont(name: $0, size: fontSize) }
                ?? style.fontFamilyName.flatMap { UIFont(name: $0, size: fontSize) }
            var font = registeredFont ?? UIFont.systemFont(ofSize: fontSize, weight: style.isBold ? .bold : .regular)
            if style.isItalic {
                if let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
                    font = UIFont(descriptor: descriptor, size: fontSize)
                }
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color(style.colorHex),
                .paragraphStyle: paragraph,
                .kern: CGFloat(style.letterSpacing)
            ]
            if style.shadowEnabled {
                let shadow = NSShadow()
                shadow.shadowColor = UIColor.black.withAlphaComponent(0.75)
                shadow.shadowBlurRadius = 8
                shadow.shadowOffset = CGSize(width: 2, height: 3)
                attributes[.shadow] = shadow
            }
            let bounds = CGRect(x: 24, y: 24, width: size.width - 48, height: size.height - 48)
            (text as NSString).draw(in: bounds, withAttributes: attributes)
        }
    }

    func textGlyphLayout(_ text: String, style: TimelineTextStyle, size: CGSize) -> TextGlyphLayoutBox {
        let key = Self.cacheFingerprint(TextRasterDescriptor(
            text: text,
            style: style,
            width: Int(size.width),
            height: Int(size.height)
        ))
        if let cached = textGlyphLayoutCache.object(forKey: key as NSString) { return cached }

        let attributes = textAttributes(style)
        let storage = NSTextStorage(attributedString: NSAttributedString(string: text, attributes: attributes))
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: max(size.width - 48, 1), height: max(size.height - 48, 1)))
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: textContainer)

        let source = text as NSString
        var items: [TextGlyphLayoutItem] = []
        var characterIndex = 0
        var location = 0
        while location < source.length {
            let characterRange = source.rangeOfComposedCharacterSequence(at: location)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
            let glyphRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            let character = source.substring(with: characterRange)
            if !character.trimmingCharacters(in: .newlines).isEmpty, !glyphRect.isNull, !glyphRect.isEmpty {
                items.append(TextGlyphLayoutItem(
                    text: character,
                    rect: glyphRect.offsetBy(dx: 24, dy: 24),
                    characterIndex: characterIndex
                ))
            }
            characterIndex += 1
            location = NSMaxRange(characterRange)
        }
        let result = TextGlyphLayoutBox(items: items, attributes: attributes, characterCount: max(characterIndex, 1))
        textGlyphLayoutCache.setObject(result, forKey: key as NSString)
        return result
    }

    func textAttributes(_ style: TimelineTextStyle) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        switch style.alignment {
        case .left: paragraph.alignment = .left
        case .center: paragraph.alignment = .center
        case .right: paragraph.alignment = .right
        }
        paragraph.lineSpacing = CGFloat(max(style.lineSpacing, 0))
        let fontSize = CGFloat(min(max(style.fontSize, 8), 512))
        let registeredFont = style.fontPostScriptName.flatMap { UIFont(name: $0, size: fontSize) }
            ?? style.fontFamilyName.flatMap { UIFont(name: $0, size: fontSize) }
        var font = registeredFont ?? UIFont.systemFont(ofSize: fontSize, weight: style.isBold ? .bold : .regular)
        if style.isItalic,
           let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            font = UIFont(descriptor: descriptor, size: fontSize)
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color(style.colorHex),
            .paragraphStyle: paragraph,
            .kern: CGFloat(style.letterSpacing)
        ]
        if style.shadowEnabled {
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.75)
            shadow.shadowBlurRadius = 8
            shadow.shadowOffset = CGSize(width: 2, height: 3)
            attributes[.shadow] = shadow
        }
        return attributes
    }

    func renderAnimatedText(
        _ layout: TextGlyphLayoutBox,
        animators: [TimelineTextAnimator],
        frame: Int,
        scale: CGFloat,
        size: CGSize,
        composition: TimelineComposition,
        layer: TimelineLayer
    ) -> UIImage {
        let evaluatedAnimators = animators.map { animator in
            var selector = animator.rangeSelector
            let animatorKeyframes = animator.keyframes ?? []
            func animatorValue(_ property: String, fallback: [Double]) -> [Double] {
                guard !animatorKeyframes.isEmpty else { return fallback }
                return TimelineGraphEngine.compiledEvaluator(
                    compositionID: composition.id,
                    compositionRevision: composition.revision,
                    layerID: layer.id,
                    property: "textAnimator:\(animator.id.uuidString):\(property)",
                    keyframes: animatorKeyframes,
                    fallback: fallback
                ).value(at: Double(frame))
            }
            selector.start = animatorValue("rangeStart", fallback: [selector.start]).first ?? selector.start
            selector.end = animatorValue("rangeEnd", fallback: [selector.end]).first ?? selector.end
            selector.offset = animatorValue("rangeOffset", fallback: [selector.offset]).first ?? selector.offset
            let opacity = animatorValue("opacity", fallback: [animator.opacity]).first ?? animator.opacity
            let position = animatorValue("position", fallback: [animator.positionX, animator.positionY])
            let scaleValues = animatorValue("scale", fallback: [animator.scaleX, animator.scaleY])
            let tracking = animatorValue("tracking", fallback: [animator.tracking]).first ?? animator.tracking
            return EvaluatedTextAnimator(
                id: animator.id,
                selector: selector,
                opacity: opacity,
                positionX: position.first ?? animator.positionX,
                positionY: position.count > 1 ? position[1] : animator.positionY,
                scaleX: scaleValues.first ?? animator.scaleX,
                scaleY: scaleValues.count > 1 ? scaleValues[1] : animator.scaleY,
                tracking: tracking
            )
        }

        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { output in
            var accumulatedTracking: [UUID: Double] = [:]
            for glyph in layout.items {
                var opacity = 1.0
                var offsetX = 0.0
                var offsetY = 0.0
                var scaleX = 1.0
                var scaleY = 1.0
                var trackingOffset = 0.0
                for animator in evaluatedAnimators {
                    let amount = textRangeAmount(
                        animator.selector,
                        characterIndex: glyph.characterIndex,
                        characterCount: layout.characterCount
                    )
                    trackingOffset += accumulatedTracking[animator.id] ?? 0
                    guard amount > 0 else { continue }
                    opacity *= 1 + (min(max(animator.opacity, 0), 100) / 100 - 1) * amount
                    offsetX += animator.positionX * amount
                    offsetY += animator.positionY * amount
                    scaleX *= max(0, 1 + (animator.scaleX / 100 - 1) * amount)
                    scaleY *= max(0, 1 + (animator.scaleY / 100 - 1) * amount)
                    accumulatedTracking[animator.id] = (accumulatedTracking[animator.id] ?? 0) + animator.tracking * amount
                }

                let glyphRect = glyph.rect.offsetBy(
                    dx: CGFloat(trackingOffset * Double(scale)),
                    dy: 0
                )
                let center = CGPoint(x: glyphRect.midX, y: glyphRect.midY)
                output.cgContext.saveGState()
                output.cgContext.translateBy(x: center.x + CGFloat(offsetX) * scale, y: center.y + CGFloat(offsetY) * scale)
                output.cgContext.scaleBy(x: CGFloat(scaleX), y: CGFloat(scaleY))
                output.cgContext.translateBy(x: -center.x, y: -center.y)
                output.cgContext.setAlpha(CGFloat(min(max(opacity, 0), 1)))
                (glyph.text as NSString).draw(in: glyphRect, withAttributes: layout.attributes)
                output.cgContext.restoreGState()
            }
        }
    }

    func textRangeAmount(
        _ selector: TimelineTextRangeSelector,
        characterIndex: Int,
        characterCount: Int
    ) -> Double {
        selector.amount(atCharacterIndex: characterIndex, characterCount: characterCount)
    }

    struct EvaluatedTextAnimator {
        let id: UUID
        let selector: TimelineTextRangeSelector
        let opacity: Double
        let positionX: Double
        let positionY: Double
        let scaleX: Double
        let scaleY: Double
        let tracking: Double
    }

    struct TextRasterDescriptor: Codable {
        let text: String
        let style: TimelineTextStyle
        let width: Int
        let height: Int
    }

    struct AnimatedTextRasterDescriptor: Codable {
        let text: String
        let style: TimelineTextStyle
        let animators: [TimelineTextAnimator]
        let width: Int
        let height: Int
    }

    static func cacheFingerprint<Value: Encodable>(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(value)) ?? Data()
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }

    static func imageCost(_ image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }

    static func decodeImageThumbnail(at url: URL, maximumPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            autoreleasepool {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(maximumPixelSize, 1),
                        kCGImageSourceShouldCache: true,
                        kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary) else { return nil as UIImage? }
                return UIImage(cgImage: image)
            }
        }.value
    }

    func color(_ hex: String) -> UIColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(cleaned, radix: 16) ?? 0x57E99A
        let red = CGFloat((value >> 16) & 0xFF) / 255
        let green = CGFloat((value >> 8) & 0xFF) / 255
        let blue = CGFloat(value & 0xFF) / 255
        return UIColor(red: red, green: green, blue: blue, alpha: 1)
    }
}
