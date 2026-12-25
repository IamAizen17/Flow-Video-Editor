import Foundation

struct AlightMotionImportResult {
    let project: EditorProject
    let warnings: [String]
    let missingMediaCount: Int
    let unsupportedEffectCount: Int
}

enum AlightMotionXMLImportError: LocalizedError {
    case fileTooLarge
    case invalidXML
    case unsupportedDocument
    case invalidComposition
    case malformedValue(String)

    var errorDescription: String? {
        switch self {
        case .fileTooLarge: return "The Alight Motion XML file exceeds the 100 MB import limit."
        case .invalidXML: return "The selected file is not valid Alight Motion XML."
        case .unsupportedDocument: return "This XML document is not an Alight Motion scene export."
        case .invalidComposition: return "The Alight Motion project does not contain a valid composition."
        case .malformedValue(let name): return "The Alight Motion project contains an invalid \(name) value."
        }
    }
}

enum AlightMotionXMLImporter {
    private static let maximumFileSize = 100 * 1_024 * 1_024
    private static let maximumNodes = 250_000
    private static let maximumDepth = 128

    private final class Node {
        let name: String
        let attributes: [String: String]
        var children: [Node] = []
        var text = ""
        init(name: String, attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }
        func child(_ name: String) -> Node? { children.first { $0.name == name } }
        func children(_ name: String) -> [Node] { children.filter { $0.name == name } }
        func value(_ key: String, _ fallback: String = "") -> String { attributes[key] ?? fallback }
    }

    private final class TreeBuilder: NSObject, XMLParserDelegate {
        var root: Node?
        private var stack: [Node] = []
        private(set) var nodeCount = 0
        var failure: Error?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            nodeCount += 1
            guard nodeCount <= AlightMotionXMLImporter.maximumNodes,
                  stack.count < AlightMotionXMLImporter.maximumDepth else {
                failure = AlightMotionXMLImportError.invalidXML
                parser.abortParsing()
                return
            }
            let node = Node(name: elementName, attributes: attributeDict)
            if let parent = stack.last { parent.children.append(node) } else { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.text.append(string)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if !stack.isEmpty { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            failure = parseError
        }
    }

    static func parse(data: Data, fileName: String? = nil) throws -> AlightMotionImportResult {
        guard !data.isEmpty else { throw AlightMotionXMLImportError.invalidXML }
        guard data.count <= maximumFileSize else { throw AlightMotionXMLImportError.fileTooLarge }
        let builder = TreeBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldResolveExternalEntities = false
        parser.parse()
        if let failure = builder.failure { throw failure }
        guard parser.parserError == nil, let root = builder.root, root.name == "scene",
              root.value("am").hasPrefix("com.alightcreative.motion/") else {
            throw AlightMotionXMLImportError.unsupportedDocument
        }

        let width = integer(root.value("width"), fallback: 1080, range: 1...3840)
        let height = integer(root.value("height"), fallback: 1920, range: 1...3840)
        let fps = integer(root.value("fps"), fallback: 30, range: 1...120)
        let durationMilliseconds = number(root.value("totalTime"), fallback: 1_000)
        guard durationMilliseconds > 0 else { throw AlightMotionXMLImportError.invalidComposition }

        var context = ImportContext(frameRate: fps, width: width, height: height)
        context.collectMedia(in: root)
        let rootCompositionID = UUID()
        let rootComposition = try context.makeComposition(from: root, id: rootCompositionID, name: root.value("title", fileName.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "Imported Alight Motion Project"))
        guard !rootComposition.layers.isEmpty else { throw AlightMotionXMLImportError.invalidComposition }

        let name = root.value("title", fileName.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "Imported Alight Motion Project")
        var project = EditorProject.make(
            name: name,
            width: width,
            height: height,
            frameRate: fps,
            backgroundHex: color(root.value("bgcolor"), fallback: "#000000")
        )
        project.duration = durationMilliseconds / 1_000
        project.media = context.mediaAssets
        project.markers = root.children("bookmark").compactMap { node in
            guard let time = Double(node.value("t")), time.isFinite else { return nil }
            return TimelineMarker(frame: AlightMotionXMLImporter.frame(milliseconds: time, fps: fps), title: "Bookmark")
        }
        project.compositions = [rootComposition] + context.nestedCompositions
        project.rootCompositionID = rootCompositionID
        project.modifiedAt = Date()
        return AlightMotionImportResult(
            project: project,
            warnings: context.warnings,
            missingMediaCount: context.mediaAssets.count,
            unsupportedEffectCount: context.unsupportedEffectCount
        )
    }

    private final class ImportContext {
        let frameRate: Int
        let width: Int
        let height: Int
        var mediaAssets: [MediaAsset] = []
        var nestedCompositions: [TimelineComposition] = []
        var warnings: [String] = []
        var unsupportedEffectCount = 0
        private var mediaByURI: [String: UUID] = [:]
        private var compositionIDsBySourceID: [String: UUID] = [:]

        init(frameRate: Int, width: Int, height: Int) {
            self.frameRate = frameRate
            self.width = width
            self.height = height
        }

        func collectMedia(in node: Node) {
            if node.name == "media" {
                let uri = node.value("uri")
                if !uri.isEmpty, mediaByURI[uri] == nil {
                    let filename = AlightMotionXMLImporter.safeFilename(node.value("filename", node.value("title", URL(string: uri)?.lastPathComponent ?? "Missing media")))
                    let kind = AlightMotionXMLImporter.mediaKind(node.value("type"))
                    let id = UUID()
                    mediaByURI[uri] = id
                    mediaAssets.append(MediaAsset(
                        id: id,
                        originalName: filename,
                        relativePath: "",
                        kind: kind,
                        pixelWidth: Int(node.value("width")),
                        pixelHeight: Int(node.value("height"))
                    ))
                }
            }
            for child in node.children { collectMedia(in: child) }
        }

        private func resolveMediaID(uri: String, filename: String, fallbackKind: MediaKind) -> UUID? {
            guard !uri.isEmpty else { return nil }
            if let existing = mediaByURI[uri] { return existing }
            let id = UUID()
            mediaByURI[uri] = id
            mediaAssets.append(MediaAsset(
                id: id,
                originalName: AlightMotionXMLImporter.safeFilename(filename.isEmpty ? URL(string: uri)?.lastPathComponent ?? "Missing media" : filename),
                relativePath: "",
                kind: fallbackKind
            ))
            warnings.append("Media reference \(filename.isEmpty ? uri : filename) had no media declaration; a replaceable placeholder was created.")
            return id
        }

        func makeComposition(from scene: Node, id: UUID, name: String) throws -> TimelineComposition {
            let sceneWidth = AlightMotionXMLImporter.integer(scene.value("width"), fallback: width, range: 1...3840)
            let sceneHeight = AlightMotionXMLImporter.integer(scene.value("height"), fallback: height, range: 1...3840)
            let sceneFPS = AlightMotionXMLImporter.integer(scene.value("fps"), fallback: frameRate, range: 1...120)
            let duration = max(AlightMotionXMLImporter.frame(milliseconds: AlightMotionXMLImporter.number(scene.value("totalTime"), fallback: 1_000), fps: sceneFPS), 1)
            let candidates = scene.children.filter { ["shape", "text", "audio", "nullobj", "embedScene", "camera"].contains($0.name) }
            var layerIDs: [String: UUID] = [:]
            for node in candidates {
                let sourceID = node.value("id")
                if !sourceID.isEmpty { layerIDs[sourceID] = UUID() }
                if node.name == "embedScene", let embedded = node.child("scene") {
                    let nestedID = UUID()
                    let nestedName = node.value("label", "Precomposition")
                    compositionIDsBySourceID[sourceID.isEmpty ? UUID().uuidString : sourceID] = nestedID
                    _ = try makeComposition(from: embedded, id: nestedID, name: nestedName)
                }
            }

            var layers: [TimelineLayer] = []
            for (track, node) in candidates.enumerated() {
                let sourceID = node.value("id")
                let layerID = layerIDs[sourceID] ?? UUID()
                let start = AlightMotionXMLImporter.frame(milliseconds: AlightMotionXMLImporter.number(node.value("startTime"), fallback: 0), fps: sceneFPS)
                let end = AlightMotionXMLImporter.frame(milliseconds: AlightMotionXMLImporter.number(node.value("endTime"), fallback: Double(start) * 1_000 / Double(sceneFPS)), fps: sceneFPS)
                let durationFrames = max(end - start, 1)
                let label = node.value("label", node.value("name", node.name.capitalized))
                let parentID = layerIDs[node.value("parent")]
                let transform = parseTransform(node.child("transform"), width: sceneWidth, height: sceneHeight)
                let effects = parseEffects(node)
                if !node.children("animator").isEmpty {
                    warnings.append("Text animator data on layer \\(label) was not imported.")
                }
                let mappedBlendMode = AlightMotionXMLImporter.blendMode(node.value("blending"))
                if !node.value("blending").isEmpty && mappedBlendMode == nil {
                    warnings.append("Unsupported blend mode on layer \\(label): \\(node.value("blending")).")
                }
                var layer: TimelineLayer

                switch node.name {
                case "audio":
                    let uri = node.value("src")
                    guard let mediaID = resolveMediaID(uri: uri, filename: label, fallbackKind: .audio) else {
                        warnings.append("Audio layer \(label) has no media URI.")
                        continue
                    }
                    let clip = TimelineClip(mediaID: mediaID, trackIndex: track, startFrame: start,
                        sourceStartFrame: AlightMotionXMLImporter.frame(milliseconds: AlightMotionXMLImporter.number(node.value("inTime"), fallback: 0), fps: sceneFPS),
                        durationFrames: durationFrames)
                    layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .media,
                        sourceMediaID: mediaID, clips: [clip], transform: transform, startFrame: start,
                        durationFrames: durationFrames, effects: effects,
                        audioSettings: TimelineAudioSettings(volume: AlightMotionXMLImporter.number(node.value("volume"), fallback: 1)))
                case "shape":
                    let uri = node.value("fillVideo")
                    if node.value("fillType") == "media", let mediaID = resolveMediaID(uri: uri, filename: label, fallbackKind: .video) {
                        let sourceStart = AlightMotionXMLImporter.frame(milliseconds: AlightMotionXMLImporter.number(node.value("inTime"), fallback: 0), fps: sceneFPS)
                        let rate = max(AlightMotionXMLImporter.number(node.value("speed"), fallback: 1), 0.05)
                        let clip = TimelineClip(mediaID: mediaID, trackIndex: track, startFrame: start,
                            sourceStartFrame: sourceStart, durationFrames: durationFrames, playbackRate: rate)
                        let gainDB = AlightMotionXMLImporter.number(node.child("gain")?.value("value"), fallback: 0)
                    let volume = pow(10, gainDB / 20)
                    layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .media,
                            sourceMediaID: mediaID, clips: [clip], transform: transform, startFrame: start,
                            durationFrames: durationFrames, effects: effects, blendMode: mappedBlendMode,
                            audioSettings: TimelineAudioSettings(volume: volume))
                    } else {
                        let fill = AlightMotionXMLImporter.color(node.child("fillColor")?.value("value") ?? "#FFFFFFFF", fallback: "#FFFFFF")
                        let shapeKind = AlightMotionXMLImporter.shapeKindForAM(node.value("s"))
                        let size = AlightMotionXMLImporter.vector(node.children.first(where: { $0.name == "property" && $0.value("name") == "size" })?.value("value")) ?? [400, 400]
                        let shape = TimelineShape(kind: shapeKind, width: size[0], height: size[1], fillHex: fill)
                        layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .shape,
                            shape: shape, transform: transform, startFrame: start, durationFrames: durationFrames,
                            effects: effects, blendMode: AlightMotionXMLImporter.blendMode(node.value("blending")))
                    }
                case "text":
                    let text = node.child("content")?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let font = node.value("font")
                    let fontName = URLComponents(string: font)?.queryItems?.first(where: { $0.name == "name" })?.value
                    let style = TimelineTextStyle(
                        fontSize: AlightMotionXMLImporter.number(node.value("size"), fallback: 72),
                        fontFamilyName: fontName ?? (font.isEmpty ? nil : font),
                        colorHex: AlightMotionXMLImporter.color(node.child("fillColor")?.value("value") ?? "#FFFFFFFF", fallback: "#FFFFFF"),
                        isBold: font.localizedCaseInsensitiveContains("bold"),
                        isItalic: font.localizedCaseInsensitiveContains("italic"),
                        alignment: AlightMotionXMLImporter.textAlignment(node.value("align"))
                    )
                    layer = TimelineLayer(id: layerID, name: label.isEmpty ? String(text.prefix(40)) : label,
                        trackIndex: track, source: .text, text: text, transform: transform,
                        startFrame: start, durationFrames: durationFrames, effects: effects, textStyle: style)
                case "nullobj":
                    layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .null,
                        transform: transform, startFrame: start, durationFrames: durationFrames, effects: effects)
                case "camera":
                    layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .camera,
                        transform: transform, startFrame: start, durationFrames: durationFrames, effects: effects)
                case "embedScene":
                    guard let nestedID = compositionIDsBySourceID[sourceID] else { continue }
                    layer = TimelineLayer(id: layerID, name: label, trackIndex: track, source: .precomposition,
                        precompositionID: nestedID, followsPrecompositionDuration: true,
                        transform: transform, startFrame: start, durationFrames: durationFrames, effects: effects)
                default:
                    continue
                }
                layer.keyframes = parseTransformKeyframes(node.child("transform"), fps: sceneFPS, width: sceneWidth, height: sceneHeight)
                layer.shadow = parseShadow(node.child("shadow"))
                if node.child("shadow") != nil {
                    warnings.append("Shadow on layer \\(label) was imported using Flow's default shadow style and exported offset.")
                }
                layer.parentLayerID = parentID
                layers.append(layer)
            }
            let composition = TimelineComposition(id: id, name: name, width: sceneWidth, height: sceneHeight,
                frameRate: sceneFPS, durationFrames: duration, layers: layers)
            if compositionIDsBySourceID.values.contains(id) {
                nestedCompositions.append(composition)
            }
            return composition
        }

        private func parseEffects(_ node: Node) -> [TimelineEffect] {
            var mapped: [TimelineEffect] = []
            for effect in node.children("effect") {
                let identifier = effect.value("id").lowercased()
                let kind: TimelineEffectKind?
                if identifier.contains("radialblur") { kind = .radialBlur }
                else if identifier.contains("gaussianblur") || identifier.hasSuffix(".blur") { kind = .gaussianBlur }
                else if identifier.contains("brightcont") { kind = .brightnessContrast }
                else if identifier.contains("saturation") { kind = .saturation }
                else if identifier.contains("huesat") { kind = .hueShift }
                else if identifier.contains("vignette") { kind = .vignette }
                else if identifier.contains("invert") { kind = .colorInvert }
                else { kind = nil }
                guard let kind else {
                    unsupportedEffectCount += 1
                    warnings.append("Unsupported Alight Motion effect: \(effect.value("id", "unknown effect")).")
                    continue
                }
                var parameters = kind.defaultParameters
                for property in effect.children("property") {
                    if !property.children("kf").isEmpty {
                        warnings.append("Animated parameter \\(property.value("name")) on effect \\(effect.value("id")) was not imported.")
                    }
                    guard let value = Double(property.value("value")), value.isFinite else { continue }
                    let name = property.value("name").lowercased()
                    switch (kind, name) {
                    case (.radialBlur, "radius"), (.gaussianBlur, "radius"), (.saturation, "saturation"), (.hueShift, "angle"),
                         (.brightnessContrast, "brightness"), (.brightnessContrast, "contrast"),
                         (.vignette, "intensity"), (.vignette, "radius"):
                        parameters[name] = value
                    default: break
                    }
                }
                mapped.append(TimelineEffect(kind: kind, parameters: parameters))
            }
            return mapped
        }

        private func parseShadow(_ node: Node?) -> TimelineLayerShadow? {
            guard let node else { return nil }
            let offset = AlightMotionXMLImporter.vector(node.child("offset")?.value("value")) ?? [0, 0]
            return TimelineLayerShadow(offsetX: offset[0], offsetY: offset[1])
        }

        private func parseTransformKeyframes(_ node: Node?, fps: Int, width: Int, height: Int) -> [TimelineKeyframe] {
            guard let node else { return [] }
            var result: [TimelineKeyframe] = []
            for property in node.children where ["location", "scale", "rotation", "opacity"].contains(property.name) {
                for keyframe in property.children("kf") {
                    if !keyframe.value("e").isEmpty {
                        warnings.append("Custom Alight Motion easing on \\(property.name) keyframes was linearized.")
                    }
                    guard let seconds = Double(keyframe.value("t")), seconds.isFinite, seconds >= 0 else { continue }
                    let frameValue = seconds * Double(fps)
                    guard frameValue < Double(Int.max) else { continue }
                    let frame = Int(frameValue.rounded())
                    let raw = keyframe.value("v")
                    if property.name == "location" || property.name == "scale" {
                        guard let values = AlightMotionXMLImporter.vector(raw) else { continue }
                        if property.name == "location" {
                            result.append(TimelineKeyframe(
                                frame: frame,
                                property: "position",
                                values: [values[0] - Double(width) / 2, Double(height) / 2 - values[1]]
                            ))
                        } else {
                            result.append(TimelineKeyframe(
                                frame: frame,
                                property: "scale",
                                values: [values[0] * 100, (values.count > 1 ? values[1] : values[0]) * 100]
                            ))
                        }
                    } else if let value = Double(raw), value.isFinite {
                        let mapped = property.name == "opacity" ? value * 100 : value
                        result.append(TimelineKeyframe(frame: frame, property: property.name, values: [mapped]))
                    }
                }
            }
            return TimelineKeyframeEditing.canonicalized(result)
        }

        private func parseTransform(_ node: Node?, width: Int, height: Int) -> TimelineTransform {
            guard let node else { return .identity }
            let location = AlightMotionXMLImporter.vector(node.child("location")?.value("value")) ?? [Double(width) / 2, Double(height) / 2]
            let scale = AlightMotionXMLImporter.vector(node.child("scale")?.value("value")) ?? [1, 1]
            let rotation = AlightMotionXMLImporter.number(node.child("rotation")?.value("value"), fallback: 0)
            let opacity = AlightMotionXMLImporter.number(node.child("opacity")?.value("value"), fallback: 1)
            return TimelineTransform(
                positionX: location[0] - Double(width) / 2,
                positionY: Double(height) / 2 - location[1],
                scaleX: scale[0] * 100,
                scaleY: scale.count > 1 ? scale[1] * 100 : scale[0] * 100,
                rotation: rotation,
                opacity: opacity * 100
            )
        }
    }

    private static func frame(milliseconds: Double, fps: Int) -> Int {
        let value = milliseconds / 1_000 * Double(fps)
        guard value.isFinite, value >= 0, value < Double(Int.max) else { return 0 }
        return Int(value.rounded())
    }

    private static func number(_ value: String, fallback: Double) -> Double {
        guard let result = Double(value), result.isFinite else { return fallback }
        return result
    }

    private static func integer(_ value: String, fallback: Int, range: ClosedRange<Int>) -> Int {
        guard let result = Int(value), range.contains(result) else { return fallback }
        return result
    }

    private static func vector(_ value: String?) -> [Double]? {
        guard let value else { return nil }
        let values = value.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return values.count >= 2 && values.allSatisfy(\.isFinite) ? values : nil
    }

    private static func color(_ value: String, fallback: String) -> String {
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6 || raw.count == 8, raw.allSatisfy(\.isHexDigit) else { return fallback }
        return raw.count == 8 ? "#" + String(raw.suffix(6)) : "#" + raw
    }

    private static func mediaKind(_ mime: String) -> MediaKind {
        if mime.hasPrefix("video/") { return .video }
        if mime.hasPrefix("audio/") { return .audio }
        if mime.hasPrefix("image/") { return .image }
        return .unknown
    }

    private static func shapeKindForAM(_ value: String) -> TimelineShapeKind {
        switch value.lowercased() {
        case ".ellipse", ".circle": return .ellipse
        case ".roundedrect", ".roundedrectangle": return .roundedRectangle
        case ".triangle": return .triangle
        default: return .rectangle
        }
    }

    private static func textAlignment(_ value: String) -> TimelineTextAlignment {
        switch value.lowercased() {
        case "left": return .left
        case "right": return .right
        default: return .center
        }
    }

    private static func blendMode(_ value: String) -> TimelineBlendMode? {
        switch value.lowercased() {
        case "multiply": return .multiply
        case "screen": return .screen
        case "overlay": return .overlay
        case "darken": return .darken
        case "lighten": return .lighten
        case "difference": return .difference
        case "add", "plus": return .add
        default: return nil
        }
    }

    private static func safeFilename(_ value: String) -> String {
        let leaf = URL(fileURLWithPath: value).lastPathComponent
        return leaf.isEmpty || leaf == "." ? "Missing media" : leaf
    }
}
