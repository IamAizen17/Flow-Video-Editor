import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Metal
import UIKit
import XCTest
@testable import FlowEditor

final class ProjectModelTests: XCTestCase {

    func testEncodedProjectPackageRoundTripsWithoutPassword() throws {
        let project = EditorProject.make(name: "Encoded")
        let data = try ProjectPackageService.encode(project: project, includeMedia: false, mediaFiles: [])
        XCTAssertFalse(data.isEmpty)
        XCTAssertEqual(data.prefix(8), Data("FLOWPROJ".utf8))
        XCTAssertEqual(data[8], 1)
        let decoded = try ProjectPackageService.decode(data)
        XCTAssertEqual(decoded.project.name, "Encoded")
        XCTAssertTrue(decoded.mediaFiles.isEmpty)
    }

    func testProjectMetadataPersistsAndLegacyProjectsDefaultMetadata() throws {
        var project = EditorProject.make(name: "Tagged Project")
        project.isFavorite = true
        project.isPinned = true
        project.tags = ["client", "social"]
        let encoded = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(EditorProject.self, from: encoded)
        XCTAssertTrue(decoded.isFavorite)
        XCTAssertTrue(decoded.isPinned)
        XCTAssertEqual(decoded.tags, ["client", "social"])

        var legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "isFavorite")
        legacyObject.removeValue(forKey: "isPinned")
        legacyObject.removeValue(forKey: "tags")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacy = try JSONDecoder().decode(EditorProject.self, from: legacyData)
        XCTAssertFalse(legacy.isFavorite)
        XCTAssertFalse(legacy.isPinned)
        XCTAssertTrue(legacy.tags.isEmpty)
    }

    func testProjectPackageWithoutMediaPreservesReplaceableMediaLayers() throws {
        var project = EditorProject.make(name: "Missing Footage")
        let asset = MediaAsset(originalName: "Footage.mov", relativePath: "Media/Footage.mov", kind: .video)
        project.media = [asset]
        var layer = TimelineLayer(name: "Footage", trackIndex: 0, source: .media, durationFrames: 30)
        layer.sourceMediaID = asset.id
        project.compositions[0].layers = [layer]
        project.clips = [TimelineClip(mediaID: asset.id, trackIndex: 0, durationFrames: 30)]

        let data = try ProjectPackageService.encode(project: project, includeMedia: false, mediaFiles: [])
        let decoded = try ProjectPackageService.decode(data)

        XCTAssertTrue(decoded.mediaFiles.isEmpty)
        XCTAssertEqual(decoded.project.media.count, 1)
        XCTAssertEqual(decoded.project.media.first?.relativePath, "")
        XCTAssertEqual(decoded.project.compositions[0].layers.count, 1)
        XCTAssertEqual(decoded.project.compositions[0].layers.first?.sourceMediaID, asset.id)
        XCTAssertEqual(decoded.project.clips.count, 1)

        let reExported = try ProjectPackageService.encode(
            project: decoded.project,
            includeMedia: true,
            mediaFiles: []
        )
        let reDecoded = try ProjectPackageService.decode(reExported)
        XCTAssertEqual(reDecoded.project.media.first?.relativePath, "")
        XCTAssertEqual(reDecoded.project.compositions[0].layers.count, 1)
    }

    @MainActor
    func testRemovingMissingMediaPlaceholderDoesNotReportCleanupFailure() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowPlaceholderTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let store = ProjectStore(repository: repository)
        var project = EditorProject.make(name: "Missing Media")
        let placeholder = MediaAsset(originalName: "Missing.mov", relativePath: "", kind: .video)
        project.media = [placeholder]
        try repository.save(project)
        store.refresh()

        let updated = store.removeMedia(placeholder, from: project)
        XCTAssertTrue(updated.media.isEmpty)
        XCTAssertNil(store.lastError)
    }

    @MainActor
    func testProjectAutosaveFlushPersistsLatestSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowAutosaveTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let store = ProjectStore(repository: repository)
        let project = try XCTUnwrap(store.createProject(name: "Autosave"))
        var updated = project
        updated.name = "Autosave Persisted"

        store.save(updated)
        await store.flushPendingSaves(updated)

        let loaded = try repository.loadProjects()
        XCTAssertEqual(loaded.projects.first(where: { $0.id == project.id })?.name, "Autosave Persisted")
        XCTAssertNil(store.lastError)
    }

    func testEncodedProjectPackageRejectsCorruption() throws {
        let project = EditorProject.make(name: "Encoded")
        var data = try ProjectPackageService.encode(project: project, includeMedia: false, mediaFiles: [])
        data[data.count - 1] ^= 0x01
        XCTAssertThrowsError(try ProjectPackageService.decode(data))
    }

    func testFlowProjectPackageUsesFlowMagicAndRejectsMalformedMagic() throws {
        let project = EditorProject.make(name: "Flow")
        let data = try ProjectPackageService.encode(project: project, includeMedia: false, mediaFiles: [])
        XCTAssertEqual(data.prefix(8), Data("FLOWPROJ".utf8))
        XCTAssertEqual(data[8], 1)
        XCTAssertEqual(try ProjectPackageService.decode(data).project.name, "Flow")

        XCTAssertThrowsError(try ProjectPackageService.decode(Data("INVALID!".utf8) + Data([1])))
        XCTAssertThrowsError(try ProjectPackageService.decode(Data("INVALID!".utf8) + Data([2])))
    }

    func testEffectPreviewSourceSettingRoundTripsAndDefaultsForLegacyProjects() throws {
        let settings = EditorPreviewSettings(effectPreviewSource: "Current Frame")
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(EditorPreviewSettings.self, from: encoded)
        XCTAssertEqual(decoded.effectPreviewSource, "Current Frame")

        let legacy = """
        {"quality":"Auto","motionBlurEnabled":false}
        """
        let legacySettings = try JSONDecoder().decode(EditorPreviewSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(legacySettings.effectPreviewSource, "Flow Default")
    }

    func testPreviewContentModeNeverUsesRawSourceForNormalCompositionPlayback() {
        XCTAssertEqual(
            EditorPreviewContentMode.resolve(
                hasComposite: false,
                isIsolatedLayerMode: false,
                hasIsolatedSource: true,
                isCompositionRendering: true
            ),
            .rendering
        )
        XCTAssertEqual(
            EditorPreviewContentMode.resolve(
                hasComposite: true,
                isIsolatedLayerMode: true,
                hasIsolatedSource: true,
                isCompositionRendering: true
            ),
            .composite
        )
        XCTAssertEqual(
            EditorPreviewContentMode.resolve(
                hasComposite: false,
                isIsolatedLayerMode: true,
                hasIsolatedSource: true,
                isCompositionRendering: true
            ),
            .isolatedSource
        )
    }

    func testTimelineCoordinateSpaceKeepsRulerAndLanesCenterLocked() {
        let layout = TimelineCoordinateSpace(laneWidth: 300, pointsPerSecond: 10, playheadTime: 1)
        XCTAssertEqual(layout.x(forSeconds: 1), 150, accuracy: 0.001)
        XCTAssertEqual(layout.x(forFrame: 30, frameRate: 30), 150, accuracy: 0.001)
        XCTAssertEqual(layout.frameDelta(forTranslation: 10, frameRate: 30), 30)
    }

    func testTimelineCoordinateSpaceCentersMarkersAndKeyframesOnTheirFrame() {
        let layout = TimelineCoordinateSpace(laneWidth: 320, pointsPerSecond: 12, playheadTime: 2)
        let frame = 75
        let markerX = layout.centeredX(forFrame: frame, frameRate: 30, itemWidth: 16)
        XCTAssertEqual(markerX + 8, layout.x(forFrame: frame, frameRate: 30), accuracy: 0.001)
        let keyframeX = layout.centeredX(forFrame: frame, frameRate: 30, itemWidth: 14)
        XCTAssertEqual(keyframeX + 7, layout.x(forFrame: frame, frameRate: 30), accuracy: 0.001)
    }

    func testExportPixelBufferPreservesAsymmetricImageOrientation() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let source = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2), format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.red.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            context.setFillColor(UIColor.green.cgColor)
            context.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
            context.setFillColor(UIColor.blue.cgColor)
            context.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
            context.setFillColor(UIColor.yellow.cgColor)
            context.fill(CGRect(x: 1, y: 1, width: 1, height: 1))
        }
        let cgImage = try XCTUnwrap(source.cgImage)
        var optionalBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 2, 2, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &optionalBuffer), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(optionalBuffer)
        try CompositionPixelBufferConverter.draw(cgImage, into: pixelBuffer)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixelBuffer)).assumingMemoryBound(to: UInt8.self)
        func assertPixel(_ x: Int, _ y: Int, red: Int, green: Int, blue: Int, file: StaticString = #filePath, line: UInt = #line) {
            let offset = y * rowBytes + x * 4
            XCTAssertGreaterThanOrEqual(Int(base[offset + 2]), max(red - 20, 0), file: file, line: line)
            XCTAssertGreaterThanOrEqual(Int(base[offset + 1]), max(green - 20, 0), file: file, line: line)
            XCTAssertGreaterThanOrEqual(Int(base[offset]), max(blue - 20, 0), file: file, line: line)
        }
        assertPixel(0, 0, red: 255, green: 0, blue: 0)
        assertPixel(1, 0, red: 0, green: 255, blue: 0)
        assertPixel(0, 1, red: 0, green: 0, blue: 255)
        assertPixel(1, 1, red: 255, green: 255, blue: 0)
    }

    func testPrecomposeUsesHighestTrackAsExternalMatteLayer() throws {
        let bottom = TimelineLayer(name: "Bottom", trackIndex: 0, source: .shape, durationFrames: 30)
        let top = TimelineLayer(name: "Top Matte", trackIndex: 5, source: .shape, durationFrames: 30)
        var parent = TimelineComposition(name: "Parent", width: 100, height: 100,
            frameRate: 30, durationFrames: 30, layers: [bottom, top])

        let nested = try XCTUnwrap(TimelineGraphEngine.precompose(
            parent: &parent,
            selectedLayerIDs: [bottom.id, top.id],
            name: "Nested",
            matteMode: .alpha,
            excludeTopLayer: true
        ))
        XCTAssertEqual(nested.layers.map(\.id), [bottom.id])
        let replacement = try XCTUnwrap(parent.layers.first(where: { $0.precompositionID == nested.id }))
        XCTAssertEqual(replacement.matteSourceLayerID, top.id)
        XCTAssertEqual(replacement.trackIndex, bottom.trackIndex)
        XCTAssertTrue(parent.layers.contains(where: { $0.id == top.id }))
    }

    func testNewLayersStackAboveExistingLayersAfterRootSynchronization() throws {
        var project = EditorProject.make(name: "Layer Order")
        let oldShapeID = try XCTUnwrap(TimelineGraphEngine.addShape(
            to: &project,
            kind: .rectangle,
            name: "Old Shape"
        ))
        let media = MediaAsset(originalName: "New Video.mov", relativePath: "Media/video.mov", kind: .video)
        project.media = [media]
        project.clips = [TimelineClip(mediaID: media.id, trackIndex: 0, durationFrames: 90)]
        TimelineGraphEngine.synchronizeRoot(project: &project)

        let rootIndex = try XCTUnwrap(project.compositions.firstIndex(where: { $0.id == project.rootCompositionID }))
        let root = project.compositions[rootIndex]
        let oldShape = try XCTUnwrap(root.layers.first(where: { $0.id == oldShapeID }))
        let importedMedia = try XCTUnwrap(root.layers.first(where: { $0.id == media.id }))
        XCTAssertGreaterThan(importedMedia.trackIndex, oldShape.trackIndex)

        let newestShapeID = try XCTUnwrap(TimelineGraphEngine.addShape(
            to: &project,
            kind: .star,
            name: "Newest Shape"
        ))
        let newestShape = try XCTUnwrap(project.compositions[rootIndex].layers.first(where: { $0.id == newestShapeID }))
        XCTAssertGreaterThan(newestShape.trackIndex, importedMedia.trackIndex)
    }

    func testTrimPathsOperatorRoundTripsAndEvaluatesAnimatedPercentages() throws {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "trimStart", values: [0]),
            TimelineKeyframe(frame: 20, property: "trimStart", values: [50])
        ]
        let shape = TimelineShape(
            kind: .path,
            points: [[0, 0], [1, 0], [1, 1]],
            operators: [
                TimelineShapeOperator(
                    kind: .trimPaths,
                    startPercent: 0,
                    endPercent: 75,
                    offsetPercent: 10,
                    keyframes: keyframes
                )
            ]
        )
        let decoded = try JSONDecoder().decode(TimelineShape.self, from: JSONEncoder().encode(shape))
        XCTAssertEqual(decoded, shape)
        let trim = try XCTUnwrap(decoded.operators?.first)
        let animatedStart = try XCTUnwrap(
            TimelineGraphEngine.evaluate(keyframes: trim.keyframes ?? [], property: "trimStart", at: 10, fallback: [trim.startPercent]).first
        )
        XCTAssertEqual(animatedStart, 25, accuracy: 0.0001)
    }

    func testShapeLibraryDefinesTwentyThreePrimitives() {
        XCTAssertEqual(TimelineShapeKind.allCases.count, 23)
        XCTAssertEqual(Set(TimelineShapeKind.allCases.map(\.title)).count, 23)
    }

    func testLayerPresetStoreSavesLoadsAndDeletesPresets() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowPresets-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LayerPresetStore(rootDirectory: root)
        let layer = TimelineLayer(name: "Preset", trackIndex: 0, source: .shape)
        let preset = TimelineLayerPreset(name: "Reusable", from: layer)

        try store.save(preset)
        XCTAssertEqual(try store.load(), [preset])
        try store.delete(preset.id)
        XCTAssertTrue(try store.load().isEmpty)
    }

    func testLayerPresetRoundTripsTransformAndAppearance() throws {
        var layer = TimelineLayer(name: "Preset Source", trackIndex: 2, source: .shape,
            shape: TimelineShape(kind: .star, width: 240, height: 240),
            transform: TimelineTransform(positionX: 24, positionY: -12, scaleX: 125, scaleY: 90, rotation: 18, opacity: 82),
            border: TimelineLayerBorder(colorHex: "#FFAA00", width: 4, cornerRadius: 12),
            shadow: TimelineLayerShadow(colorHex: "#000000", opacity: 0.4, blurRadius: 20, offsetX: 2, offsetY: 8))
        layer.effects = [TimelineEffect(kind: .brightnessContrast, parameters: ["brightness": 0.2])]
        let preset = TimelineLayerPreset(name: "Warm Shape", from: layer)
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(TimelineLayerPreset.self, from: data)
        XCTAssertEqual(decoded, preset)
    }

    func testTextStyleDecodesWithoutOptionalFontMetadata() throws {
        let legacy = try JSONEncoder().encode(TimelineTextStyle())
        let decoded = try JSONDecoder().decode(TimelineTextStyle.self, from: legacy)
        XCTAssertNil(decoded.fontFamilyName)
        XCTAssertNil(decoded.fontPostScriptName)
    }

    func testMediaLayerLabelColorPersists() throws {
        var asset = MediaAsset(originalName: "clip.mov", relativePath: "Media/clip.mov", kind: .video)
        asset.labelColor = "Blue"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(asset)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(MediaAsset.self, from: data)
        XCTAssertEqual(decoded.labelColor, "Blue")
    }

    func testMediaAssetRequiresCurrentLabelColorField() throws {
        let asset = MediaAsset(originalName: "clip.mov", relativePath: "Media/clip.mov", kind: .video)
        let encoded = try JSONEncoder().encode(asset)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "labelColor")
        let incomplete = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(MediaAsset.self, from: incomplete))
    }

    func testNewProjectUsesSquareCompositionDefaults() {
        let project = EditorProject.make(name: "Test")
        XCTAssertEqual(project.width, 1080)
        XCTAssertEqual(project.height, 1080)
        XCTAssertEqual(project.frameRate, 30)
        XCTAssertEqual(project.aspectRatioLabel, "1:1")
        XCTAssertEqual(project.backgroundHex, "#090B0F")
        XCTAssertTrue(project.media.isEmpty)
    }

    func testBlankProjectNameUsesDefaultTitle() {
        XCTAssertEqual(EditorProject.make(name: "  ").name, "New Project")
    }

    func testLegacyProjectDecodesWithoutCompositionBackground() throws {
        let project = EditorProject.make(name: "Legacy")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "backgroundHex")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: legacyData)
        XCTAssertEqual(decoded.backgroundHex, "#090B0F")
    }


    func testCustomAspectPresetPersistsEvenWhenItsRatioMatchesAStandardPreset() throws {
        var project = EditorProject.make(name: "Custom Canvas", width: 1920, height: 1080)
        project.aspectPreset = "Custom"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: data)
        XCTAssertEqual(decoded.aspectPreset, "Custom")
        XCTAssertEqual(decoded.width, 1920)
        XCTAssertEqual(decoded.height, 1080)
    }

    func testLegacyProjectInfersAspectPresetWhenKeyIsMissing() throws {
        let project = EditorProject.make(name: "Legacy Landscape", width: 1920, height: 1080)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "aspectPreset")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: legacyData)
        XCTAssertEqual(decoded.aspectPreset, "16:9")
    }

    func testAspectRatioLabelIsReduced() {
        let project = EditorProject.make(name: "Landscape", width: 1920, height: 1080)
        XCTAssertEqual(project.aspectRatioLabel, "16:9")
    }

    func testLegacyProjectDecodesWithDefaultTimelineSettings() throws {
        let project = EditorProject.make(name: "Legacy Timeline")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "previewSettings")
        object.removeValue(forKey: "editingSettings")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: legacyData)
        XCTAssertEqual(decoded.previewSettings.quality, "Auto")
        XCTAssertEqual(decoded.previewSettings.shutterAngle, 180)
        XCTAssertTrue(decoded.editingSettings.clipSnapping)
        XCTAssertTrue(decoded.editingSettings.magneticTimeline)
    }

    func testPreviewSettingsDecodeWhenScaleLockKeyIsMissing() throws {
        var project = EditorProject.make(name: "Older Preview Settings")
        project.previewSettings.quality = "Half"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var preview = try XCTUnwrap(object["previewSettings"] as? [String: Any])
        preview.removeValue(forKey: "lockCompositionScale")
        object["previewSettings"] = preview
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: legacyData)
        XCTAssertEqual(decoded.previewSettings.quality, "Half")
        XCTAssertFalse(decoded.previewSettings.lockCompositionScale)
    }

    func testTimelineSettingsPersistThroughProjectEncoding() throws {
        var project = EditorProject.make(name: "Timeline Settings")
        project.previewSettings.quality = "Half"
        project.previewSettings.motionBlurEnabled = true
        project.previewSettings.shutterAngle = 270
        project.previewSettings.samplesPerFrame = 32
        project.editingSettings.clipSnapping = false
        project.editingSettings.removeEmptyGaps = true
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EditorProject.self, from: data)
        XCTAssertEqual(decoded.previewSettings, project.previewSettings)
        XCTAssertEqual(decoded.editingSettings, project.editingSettings)
    }
}

final class TimelineEffectCatalogTests: XCTestCase {
    func testEveryBuiltInEffectBelongsToAnAvailableCategory() {
        let available = Set(TimelineEffectCatalog.availableCategories)
        XCTAssertEqual(available.count, 4)
        XCTAssertTrue(TimelineEffectKind.allCases.allSatisfy { available.contains($0.categoryGroup) })
    }

    func testEffectCatalogFiltersBuiltInsByCategory() {
        XCTAssertEqual(TimelineEffectCatalog.effects(in: .blurAndSharpen).map(\.title), ["Radial Blur", "Gaussian Blur"])
        XCTAssertEqual(TimelineEffectCatalog.effects(in: .colorCorrection).count, 3)
        XCTAssertEqual(TimelineEffectCatalog.effects(in: .channel).count, 1)
        XCTAssertEqual(TimelineEffectCatalog.effects(in: .stylize).count, 1)
        XCTAssertTrue(TimelineEffectCatalog.effects(in: .time).isEmpty)
    }
}

final class ProjectRepositoryTests: XCTestCase {
    func testSaveWritesVersionedProjectDocument() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ProjectRepository(rootDirectory: directory)
        let project = EditorProject.make(name: "Versioned Project")
        try repository.save(project)
        let manifest = directory.appendingPathComponent("\(project.id.uuidString).json")
        let data = try Data(contentsOf: manifest)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertNotNil(object["project"])
    }

    func testUnwrappedProjectManifestIsQuarantinedInsteadOfMigrated() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let project = EditorProject.make(name: "Unwrapped")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        try data.write(to: directory.appendingPathComponent("\(project.id.uuidString).json"))

        let result = try ProjectRepository(rootDirectory: directory).loadProjects()
        XCTAssertTrue(result.projects.isEmpty)
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings[0].contains("Recovery"))
        let recovery = directory.appendingPathComponent("Recovery", isDirectory: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: recovery.path).count, 1)
    }

    func testMediaPathCannotEscapeProjectDirectory() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ProjectRepository(rootDirectory: directory)
        let asset = MediaAsset(originalName: "outside.mov", relativePath: "../../outside.mov", kind: .video)
        XCTAssertThrowsError(try repository.mediaURL(for: asset, projectID: UUID()))
    }

    func testCorruptManifestIsQuarantinedWithoutBlockingValidProjects() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ProjectRepository(rootDirectory: directory)
        let validProject = EditorProject.make(name: "Valid Project")
        try repository.save(validProject)
        let corruptManifest = directory.appendingPathComponent("damaged.json")
        try Data("{invalid-json".utf8).write(to: corruptManifest)
        let result = try repository.loadProjects()
        XCTAssertEqual(result.projects.map(\.name), ["Valid Project"])
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: corruptManifest.path))
        let recoveryDirectory = directory.appendingPathComponent("Recovery", isDirectory: true)
        let recoveredFiles = try FileManager.default.contentsOfDirectory(at: recoveryDirectory, includingPropertiesForKeys: nil)
        XCTAssertEqual(recoveredFiles.count, 1)
    }

    func testProjectExportRoundTripsCompositionSettings() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ProjectRepository(rootDirectory: directory)
        let project = EditorProject.make(name: "Export", width: 1080, height: 1350, frameRate: 60, backgroundHex: "#163A2B")
        let decoded = try repository.decodeProject(from: repository.exportData(for: project))
        XCTAssertEqual(decoded.width, 1080)
        XCTAssertEqual(decoded.height, 1350)
        XCTAssertEqual(decoded.frameRate, 60)
        XCTAssertEqual(decoded.backgroundHex, "#163A2B")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FlowTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

final class MediaImporterTests: XCTestCase {
    func testImportCopiesSupportedImageAndReturnsProjectRelativePath() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowMediaTests-\(UUID().uuidString)", isDirectory: true)
        let sourceDirectory = root.appendingPathComponent("Source", isDirectory: true)
        let mediaDirectory = root.appendingPathComponent("Project/Media", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = sourceDirectory.appendingPathComponent("sample.png")
        let sourceData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertTrue(FileManager.default.createFile(atPath: source.path, contents: sourceData))
        let asset = try await MediaImporter().importFile(from: source, to: mediaDirectory)
        let copiedFile = mediaDirectory.appendingPathComponent(URL(fileURLWithPath: asset.relativePath).lastPathComponent)
        XCTAssertEqual(asset.originalName, "sample.png")
        XCTAssertEqual(asset.kind, .image)
        XCTAssertTrue(asset.relativePath.hasPrefix("Media/"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path))
        XCTAssertEqual(try Data(contentsOf: copiedFile), sourceData)
    }

    func testImportRejectsZeroByteFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowMediaTests-\(UUID().uuidString)", isDirectory: true)
        let mediaDirectory = root.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("empty.png")
        XCTAssertTrue(FileManager.default.createFile(atPath: source.path, contents: Data()))
        do {
            _ = try await MediaImporter().importFile(from: source, to: mediaDirectory)
            XCTFail("Expected an empty-file validation error.")
        } catch {
            XCTAssertEqual(error as? MediaImporterError, .emptyFile)
        }
    }

    func testImportRejectsUnsupportedFileType() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowMediaTests-\(UUID().uuidString)", isDirectory: true)
        let mediaDirectory = root.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("notes.txt")
        XCTAssertTrue(FileManager.default.createFile(atPath: source.path, contents: Data("notes".utf8)))
        do {
            _ = try await MediaImporter().importFile(from: source, to: mediaDirectory)
            XCTFail("Expected an unsupported-type validation error.")
        } catch {
            XCTAssertEqual(error as? MediaImporterError, .unsupportedType)
        }
    }

    func testDuplicateDetectionUsesFileSizeAndPartialContentHash() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowMediaTests-\(UUID().uuidString)", isDirectory: true)
        let sourceDirectory = root.appendingPathComponent("Source", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root.appendingPathComponent("Projects", isDirectory: true))
        let projectID = UUID()
        let mediaDirectory = try repository.mediaDirectory(for: projectID)
        let source = sourceDirectory.appendingPathComponent("source.png")
        let existing = mediaDirectory.appendingPathComponent("existing.png")
        let data = Data(repeating: 0x5A, count: 128 * 1_024)
        try data.write(to: source)
        try data.write(to: existing)
        let asset = MediaAsset(originalName: "existing.png", relativePath: "Media/existing.png", kind: .image)
        let match = try await MediaImporter().duplicateMatch(for: source, in: [asset], projectID: projectID, repository: repository, progress: { _ in })
        XCTAssertEqual(match?.id, asset.id)
    }
}


final class TimelineEngineTests: XCTestCase {
    func testFrameTimebaseUsesExactFrameBoundaries() {
        XCTAssertEqual(TimelineTimebase.frame(for: 1.5, frameRate: 30), 45)
        XCTAssertEqual(TimelineTimebase.seconds(for: 45, frameRate: 30), 1.5)
        XCTAssertEqual(TimelineTimebase.timecode(for: 45, frameRate: 30), "00:00:01:15")
        XCTAssertEqual(TimelineTimebase.frame(for: Double.greatestFiniteMagnitude, frameRate: 30), Int.max)
        XCTAssertEqual(TimelineTimebase.frame(for: .infinity, frameRate: 30), 0)
    }

    func testClipAndLayerEndFramesSaturateInsteadOfOverflowing() {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: Int.max - 1,
            durationFrames: 4
        )
        let layer = TimelineLayer(
            name: "Overflow Guard",
            trackIndex: 0,
            source: .shape,
            startFrame: Int.max - 1,
            durationFrames: 4
        )
        XCTAssertEqual(clip.endFrame, Int.max)
        XCTAssertEqual(layer.endFrame, Int.max)
    }

    func testMarkerToggleAddsAndRemovesOnlyTheSameFrame() {
        let first = TimelineEngine.toggleMarker([], at: 42)
        XCTAssertEqual(first.map(\.frame), [42])
        let second = TimelineEngine.toggleMarker(first + [TimelineMarker(frame: 90)], at: 42)
        XCTAssertEqual(second.map(\.frame), [90])
    }

    func testMarkerTimeAndTimelinePositionAreDerivedFromFrame() {
        let marker = TimelineMarker(frame: 90)
        XCTAssertEqual(marker.positionInFrames, 90)
        XCTAssertEqual(marker.timeSeconds(frameRate: 30), 3.0, accuracy: 0.0001)
    }

    func testClipSplitPreservesSourceContinuity() throws {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, sourceStartFrame: 20, durationFrames: 100, playbackRate: 2)
        let (left, right) = try XCTUnwrap(TimelineEngine.split(clip, at: 50))
        XCTAssertEqual(left.startFrame, 10)
        XCTAssertEqual(left.durationFrames, 40)
        XCTAssertEqual(right.startFrame, 50)
        XCTAssertEqual(right.sourceStartFrame, 100)
        XCTAssertEqual(right.durationFrames, 60)
    }

    func testClipTrimAndMoveKeepFrameBasedTiming() throws {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 20, sourceStartFrame: 10, durationFrames: 100)
        let trimmed = try XCTUnwrap(TimelineEngine.trimStart(clip, to: 35))
        XCTAssertEqual(trimmed.startFrame, 35)
        XCTAssertEqual(trimmed.sourceStartFrame, 25)
        XCTAssertEqual(trimmed.durationFrames, 85)
        XCTAssertEqual(TimelineEngine.move(trimmed, to: 5).startFrame, 5)
    }

    func testEnsureClipsPreservesMultipleSegmentsForOneMediaLayer() {
        let asset = MediaAsset(originalName: "clip.mov", relativePath: "Media/clip.mov", kind: .video)
        let first = TimelineClip(mediaID: asset.id, trackIndex: 0, startFrame: 0, durationFrames: 30)
        let second = TimelineClip(mediaID: asset.id, trackIndex: 0, startFrame: 60, durationFrames: 30)
        let clips = TimelineEngine.ensureClips(media: [asset], existing: [first, second], frameRate: 30, defaultDurationFrames: 900)
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(clips.map(\.startFrame), [0, 60])
    }

    func testLegacyProjectDefaultsToNoClipsAndMarkers() throws {
        var project = EditorProject.make(name: "Legacy Timeline")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(project)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "clips")
        object.removeValue(forKey: "markers")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        project = try decoder.decode(EditorProject.self, from: legacyData)
        XCTAssertTrue(project.clips.isEmpty)
        XCTAssertTrue(project.markers.isEmpty)
    }

    func testPullToPlayheadCanStackOrPreserveClipSpacing() {
        let first = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, durationFrames: 20)
        let second = TimelineClip(mediaID: UUID(), trackIndex: 1, startFrame: 50, durationFrames: 30)
        let stacked = TimelineEngine.pullToPlayhead([first, second], frame: 100, preserveSpacing: false)
        XCTAssertEqual(stacked.map(\.startFrame), [100, 100])
        let shifted = TimelineEngine.pullToPlayhead([first, second], frame: 100, preserveSpacing: true)
        XCTAssertEqual(shifted.map(\.startFrame), [100, 140])
    }

    func testAlignClipsUsesSharedLeftCenterAndRightEdges() {
        let first = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10, durationFrames: 20)
        let second = TimelineClip(mediaID: UUID(), trackIndex: 1, startFrame: 50, durationFrames: 40)
        XCTAssertEqual(TimelineEngine.align([first, second], edge: "left").map(\.startFrame), [10, 10])
        XCTAssertEqual(TimelineEngine.align([first, second], edge: "center").map(\.startFrame), [40, 30])
        XCTAssertEqual(TimelineEngine.align([first, second], edge: "right").map(\.endFrame), [90, 90])
    }


    func testAlignPreservesSegmentSpacingWithinEachLayer() {
        let layerA = UUID()
        let layerB = UUID()
        let firstSegment = TimelineClip(mediaID: layerA, trackIndex: 0, startFrame: 10, durationFrames: 20)
        let secondSegment = TimelineClip(mediaID: layerA, trackIndex: 0, startFrame: 40, durationFrames: 10)
        let otherLayer = TimelineClip(mediaID: layerB, trackIndex: 1, startFrame: 70, durationFrames: 20)
        let aligned = TimelineEngine.align([firstSegment, secondSegment, otherLayer], edge: "left")
        let layerASegments = aligned.filter { $0.mediaID == layerA }.sorted { $0.startFrame < $1.startFrame }
        XCTAssertEqual(layerASegments.map(\.startFrame), [10, 40])
        XCTAssertEqual(aligned.first(where: { $0.mediaID == layerB })?.startFrame, 10)
    }


    func testKeyframeEaseInInterpolationUsesTemporalCurve() {
        let keys = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0], interpolation: .easeIn),
            TimelineKeyframe(frame: 10, property: "opacity", values: [100])
        ]
        let value = TimelineGraphEngine.evaluate(keyframes: keys, property: "opacity", at: 5, fallback: [100])
        XCTAssertEqual(value.first ?? -1, 25, accuracy: 0.0001)
    }

    func testKeyframeBezierEaseUsesIndependentPerDimensionHandles() {
        let keys = [
            TimelineKeyframe(
                frame: 0,
                property: "position",
                values: [0, 0],
                easeOutSpeed: [0, 20],
                easeOutInfluence: [0.33, 0.33]
            ),
            TimelineKeyframe(
                frame: 10,
                property: "position",
                values: [100, 100],
                easeInSpeed: [20, 0],
                easeInInfluence: [0.33, 0.33]
            )
        ]

        let midpoint = TimelineGraphEngine.evaluate(
            keyframes: keys,
            property: "position",
            at: 5,
            fallback: [0, 0]
        )
        XCTAssertEqual(midpoint.count, 2)
        XCTAssertEqual(midpoint[0], 25, accuracy: 0.5)
        XCTAssertEqual(midpoint[1], 75, accuracy: 0.5)
        XCTAssertNotEqual(
            TimelineGraphEngine.evaluate(keyframes: keys, property: "position", at: 2, fallback: [0, 0])[0],
            TimelineGraphEngine.evaluate(keyframes: keys, property: "position", at: 2, fallback: [0, 0])[1]
        )
    }

    func testKeyframeBezierHandlesRoundTripAndLegacyEaseDecode() throws {
        let keyframe = TimelineKeyframe(
            frame: 12,
            property: "scale",
            values: [100, 80],
            easeInSpeed: [0.5, 0.25],
            easeInInfluence: [0.2, 0.4],
            easeOutSpeed: [1.5, 2.5],
            easeOutInfluence: [0.3, 0.35]
        )
        let encoded = try JSONEncoder().encode(keyframe)
        let decoded = try JSONDecoder().decode(TimelineKeyframe.self, from: encoded)
        XCTAssertEqual(decoded.easeInSpeed, keyframe.easeInSpeed)
        XCTAssertEqual(decoded.easeInInfluence, keyframe.easeInInfluence)
        XCTAssertEqual(decoded.easeOutSpeed, keyframe.easeOutSpeed)
        XCTAssertEqual(decoded.easeOutInfluence, keyframe.easeOutInfluence)

        let legacyJSON = """
        {"id":"00000000-0000-0000-0000-000000000001","frame":0,"property":"opacity","values":[0],"interpolation":"easeIn"}
        """
        let legacy = try JSONDecoder().decode(TimelineKeyframe.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.interpolation, .easeIn)
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(
                keyframes: [legacy, TimelineKeyframe(frame: 10, property: "opacity", values: [100])],
                property: "opacity",
                at: 5,
                fallback: [100]
            ).first ?? -1,
            25,
            accuracy: 0.0001
        )
    }

    func testLayerTimeRemapSupportsNearestAndFrameBlendSamples() {
        let mediaID = UUID()
        let remap = [
            TimelineKeyframe(frame: 0, property: "timeRemap", values: [10.25]),
            TimelineKeyframe(frame: 10, property: "timeRemap", values: [20.75])
        ]
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 0,
            durationFrames: 30,
            sourceDurationFrames: 100
        )
        let blended = TimelineLayer(
            name: "Remapped",
            trackIndex: 0,
            source: .media,
            sourceMediaID: mediaID,
            clips: [clip],
            timeRemapKeyframes: remap,
            timeRemapInterpolation: .frameBlend,
            durationFrames: 30
        )
        let sample = TimelineFrameScheduler.sourceFrameSample(for: blended, at: 5)
        XCTAssertEqual(sample?.lowerFrame, 15)
        XCTAssertEqual(sample?.upperFrame, 16)
        XCTAssertEqual(sample?.blendFraction ?? -1, 0.5, accuracy: 0.000001)

        var nearest = blended
        nearest.timeRemapInterpolation = .nearest
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: nearest, at: 5), 16)
    }

    func testPrecomposeWithMatteCreatesNestedCompositionAndRebasesFrames() throws {
        var project = EditorProject.make(name: "Precompose Test")
        let matte = MediaAsset(originalName: "matte.png", relativePath: "Media/matte.png", kind: .image)
        let fill = MediaAsset(originalName: "fill.png", relativePath: "Media/fill.png", kind: .image)
        project.media = [matte, fill]
        project.clips = [
            TimelineClip(mediaID: matte.id, trackIndex: 0, startFrame: 10, durationFrames: 80),
            TimelineClip(mediaID: fill.id, trackIndex: 1, startFrame: 30, durationFrames: 60)
        ]
        TimelineGraphEngine.synchronizeRoot(project: &project)
        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let matteLayerID = try XCTUnwrap(root.layers.first?.id)
        let selected = Set(root.layers.map(\.id))

        let nestedID = try XCTUnwrap(TimelineGraphEngine.precomposeProject(
            &project,
            selectedLayerIDs: selected,
            name: "Masked Group",
            matteMode: .alpha
        ))
        let updatedRoot = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let nested = try XCTUnwrap(project.compositions.first(where: { $0.id == nestedID }))
        let precompLayer = try XCTUnwrap(updatedRoot.layers.first(where: { $0.precompositionID == nestedID }))

        XCTAssertEqual(updatedRoot.layers.count, 2)
        XCTAssertEqual(precompLayer.matteSourceLayerID, matteLayerID)
        XCTAssertEqual(precompLayer.matteMode, .alpha)
        XCTAssertEqual(nested.layers.count, 1)
        XCTAssertEqual(nested.layers[0].startFrame, 0)
        XCTAssertEqual(nested.layers[0].clips.first?.startFrame, 0)
        XCTAssertEqual(precompLayer.startFrame, 30)
    }

    func testParentingRejectsCyclesAndSupportsUnparenting() throws {
        var project = EditorProject.make(name: "Parenting Test")
        let parent = TimelineLayer(name: "Parent", trackIndex: 0, source: .null, durationFrames: 120)
        let child = TimelineLayer(name: "Child", trackIndex: 1, source: .shape, durationFrames: 120)
        project.compositions[0].layers = [parent, child]

        XCTAssertTrue(TimelineGraphEngine.parentLayers(in: &project, childLayerIDs: [child.id], to: parent.id))
        XCTAssertFalse(TimelineGraphEngine.parentLayers(in: &project, childLayerIDs: [parent.id], to: child.id))
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == child.id })?.parentLayerID, parent.id)

        TimelineGraphEngine.unparentLayers(in: &project, layerIDs: [child.id])
        XCTAssertNil(project.compositions[0].layers.first(where: { $0.id == child.id })?.parentLayerID)
    }

    func testPersistentSoloIncludesGroupDescendantsAndRoundTrips() throws {
        var composition = TimelineComposition(name: "Solo", width: 100, height: 100, frameRate: 30, durationFrames: 90)
        let group = TimelineLayer(name: "Group", trackIndex: 2, source: .group, durationFrames: 90, isSolo: true)
        let child = TimelineLayer(name: "Child", trackIndex: 1, source: .shape, durationFrames: 90, parentLayerID: group.id)
        let nested = TimelineLayer(name: "Nested", trackIndex: 0, source: .shape, durationFrames: 90, parentLayerID: child.id)
        let outside = TimelineLayer(name: "Outside", trackIndex: 3, source: .shape, durationFrames: 90)
        composition.layers = [group, child, nested, outside]
        XCTAssertEqual(TimelineFrameScheduler.soloIncludedLayerIDs(in: composition, soloLayerID: nil), Set([group.id, child.id, nested.id]))
        let decoded = try JSONDecoder().decode(TimelineComposition.self, from: JSONEncoder().encode(composition))
        XCTAssertEqual(decoded.layers.first(where: { $0.id == group.id })?.isSolo, true)
    }

    func testLockedGroupAndHierarchyValidation() throws {
        var composition = TimelineComposition(name: "Locks", width: 100, height: 100, frameRate: 30, durationFrames: 90)
        let group = TimelineLayer(name: "Group", trackIndex: 1, source: .group, durationFrames: 90, isLocked: true)
        let child = TimelineLayer(name: "Child", trackIndex: 0, source: .shape, durationFrames: 90, parentLayerID: group.id)
        composition.layers = [group, child]
        XCTAssertFalse(TimelineFrameScheduler.canEditLayer(child.id, in: composition))
        XCTAssertTrue(TimelineFrameScheduler.hierarchyIsValid(in: composition))
        composition.layers[0].parentLayerID = child.id
        XCTAssertFalse(TimelineFrameScheduler.hierarchyIsValid(in: composition))
        composition.layers[0].parentLayerID = UUID()
        XCTAssertFalse(TimelineFrameScheduler.hierarchyIsValid(in: composition))
        let decoded = try JSONDecoder().decode(TimelineComposition.self, from: JSONEncoder().encode(composition))
        XCTAssertEqual(decoded.layers.first(where: { $0.id == group.id })?.isLocked, true)
        XCTAssertEqual(decoded.layers.first(where: { $0.id == child.id })?.parentLayerID, group.id)
    }

    func testGroupingCreatesParentRelationshipForSelectedLayers() throws {
        var project = EditorProject.make(name: "Grouping Test")
        let first = TimelineLayer(name: "First", trackIndex: 0, source: .shape, durationFrames: 100)
        let second = TimelineLayer(name: "Second", trackIndex: 1, source: .text, durationFrames: 80)
        project.compositions[0].layers = [first, second]

        let groupID = try XCTUnwrap(TimelineGraphEngine.groupLayers(
            in: &project,
            selectedLayerIDs: [first.id, second.id]
        ))
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.parentLayerID, groupID)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.parentLayerID, groupID)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == groupID })?.source, .group)
    }


    func testRemoveEmptyGapsCompactsOnlyPositiveGapsAndPreservesSourceTiming() {
        let first = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 0, sourceStartFrame: 7, durationFrames: 10)
        let second = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 25, sourceStartFrame: 40, durationFrames: 5)
        let third = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 40, sourceStartFrame: 90, durationFrames: 10)

        XCTAssertTrue(TimelineEngine.hasEmptyGaps(in: [first, second, third]))
        let compacted = TimelineEngine.removeEmptyGaps(from: [third, first, second])

        XCTAssertEqual(compacted.map(\.startFrame), [0, 10, 15])
        XCTAssertEqual(compacted.map(\.durationFrames), [10, 5, 10])
        XCTAssertEqual(compacted.map(\.sourceStartFrame), [7, 40, 90])
        XCTAssertFalse(TimelineEngine.hasEmptyGaps(in: compacted))
    }

    func testRemoveEmptyGapsPreservesExistingOverlaps() {
        let first = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 0, durationFrames: 10)
        let overlapping = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 8, durationFrames: 5)
        let later = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 30, durationFrames: 5)

        let compacted = TimelineEngine.removeEmptyGaps(from: [first, overlapping, later])
        XCTAssertEqual(compacted.map(\.startFrame), [0, 8, 13])
    }

    func testTransformKeyframeEngineUpdatesAllTransformPropertiesWithoutDuplicates() {
        var layer = TimelineLayer(
            name: "Animated",
            trackIndex: 0,
            source: .shape,
            shape: TimelineShape(kind: .rectangle),
            transform: TimelineTransform(positionX: 12, positionY: -5, scaleX: 120, scaleY: 80, rotation: 45, opacity: 65),
            durationFrames: 90
        )
        layer = TimelineEngine.addTransformKeyframes(to: layer, at: 24)
        XCTAssertEqual(Set(layer.keyframes.map { $0.property }), Set(["anchor", "position", "scale", "rotation", "opacity"]))
        XCTAssertEqual(layer.keyframes.count, 5)
        XCTAssertEqual(layer.keyframes.first(where: { $0.property == "position" })?.values ?? [], [12, -5])

        layer.transform.positionX = 30
        layer = TimelineEngine.addTransformKeyframes(to: layer, at: 24)
        XCTAssertEqual(layer.keyframes.count, 5)
        XCTAssertEqual(layer.keyframes.first(where: { $0.property == "position" })?.values ?? [], [30, -5])
    }
}


final class TimelineEffectTests: XCTestCase {
    func testEffectCatalogProvidesDefaultsForEveryKind() {
        XCTAssertEqual(TimelineEffectKind.allCases.count, 7)
        for kind in TimelineEffectKind.allCases {
            let effect = TimelineEffect(kind: kind)
            XCTAssertEqual(effect.kind, kind)
            XCTAssertTrue(effect.isEnabled)
            XCTAssertEqual(Set(effect.parameters.keys), Set(kind.defaultParameters.keys))
        }
    }

    func testEffectParametersRoundTripThroughCodable() throws {
        let effect = TimelineEffect(
            kind: .brightnessContrast,
            isEnabled: false,
            parameters: ["brightness": 0.35, "contrast": 1.6]
        )
        let data = try JSONEncoder().encode(effect)
        let decoded = try JSONDecoder().decode(TimelineEffect.self, from: data)
        XCTAssertEqual(decoded, effect)
    }

    func testLegacyRadialBlurEffectDecodes() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "kind": "radialBlur",
          "isEnabled": true,
          "parameters": { "radius": 18 }
        }
        """.data(using: .utf8)!
        let effect = try JSONDecoder().decode(TimelineEffect.self, from: json)
        XCTAssertEqual(effect.kind, .radialBlur)
        XCTAssertEqual(effect.parameters["radius"], 18)
    }
}


extension ProjectModelTests {
    func testBundledEffectPackageInstallsAndCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal is unavailable on this test device.")
        }
        let bundleDirectory = try XCTUnwrap(
            Bundle(for: ProjectModelTests.self).resourceURL?.appendingPathComponent("LegacyEffects", isDirectory: true)
        )
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowBundledEffects-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let service = try EffectPackageService(rootDirectory: root, device: device)
        try service.installBundledPackages(from: bundleDirectory)
        let packages = try service.bundledPackages(from: bundleDirectory)

        let glow = try XCTUnwrap(packages.first { $0.manifest.id == "com.flow.soft-glow" })
        XCTAssertEqual(glow.manifest.name, "Glow")
        XCTAssertEqual(glow.kernel.functionType, .kernel)
        XCTAssertEqual(glow.manifest.shaderContractVersion, 2)
        XCTAssertEqual(glow.manifest.typedParameters?.map(\.key), [
            "threshold", "radius", "intensity", "glowBasedOn", "compositeOriginal",
            "glowOperation", "glowDimensions", "glowColors", "colorA", "colorB"
        ])
        XCTAssertEqual(glow.manifest.typedParameters?.first(where: { $0.key == "glowOperation" })?.options?.map(\.id), [
            "add", "screen", "colorDodge", "lighten", "multiply", "overlay", "softLight", "hardLight"
        ])
        let radial = try XCTUnwrap(packages.first { $0.manifest.id == "com.flow.builtin.radial-blur" })
        XCTAssertEqual(radial.manifest.typedParameters?.map(\.key), ["radius", "center", "type", "antialiasing"])
        XCTAssertEqual(radial.manifest.typedParameters?.first(where: { $0.key == "antialiasing" })?.options?.map(\.id), ["low", "medium", "high"])
        let gaussian = try XCTUnwrap(packages.first { $0.manifest.id == "com.flow.builtin.gaussian-blur" })
        XCTAssertEqual(gaussian.manifest.typedParameters?.map(\.key), ["radius", "blurDimensions", "repeatEdgePixels"])
        let hue = try XCTUnwrap(packages.first { $0.manifest.id == "com.flow.builtin.hue-shift" })
        XCTAssertEqual(hue.manifest.name, "Hue/Saturation")
        XCTAssertEqual(hue.manifest.typedParameters?.first(where: { $0.key == "channelControl" })?.options?.map(\.id), [
            "master", "reds", "yellows", "greens", "cyans", "blues", "magenta"
        ])
        XCTAssertEqual(hue.manifest.typedParameters?.filter { $0.visibleWhen != nil }.count, 24)
        let invert = try XCTUnwrap(packages.first { $0.manifest.id == "com.flow.builtin.color-invert" })
        XCTAssertEqual(invert.manifest.version, "2.2.0")
        XCTAssertEqual(invert.manifest.typedParameters?.map(\.key), ["channel", "blendWithOriginal"])
        XCTAssertEqual(invert.manifest.typedParameters?.first(where: { $0.key == "channel" })?.options?.map(\.id), [
            "rgb", "red", "green", "blue", "hls", "hue", "lightness", "saturation",
            "yiq", "luminance", "inPhase", "quadrature", "alpha"
        ])
        XCTAssertEqual(invert.manifest.typedParameters?.first(where: { $0.key == "blendWithOriginal" })?.defaultValue?.components?.first, 0)
        let expectedBuiltIns: Set<String> = [
            "com.flow.builtin.radial-blur",
            "com.flow.builtin.gaussian-blur",
            "com.flow.builtin.brightness-contrast",
            "com.flow.builtin.saturation",
            "com.flow.builtin.vignette",
            "com.flow.builtin.hue-shift",
            "com.flow.builtin.color-invert"
        ]
        XCTAssertTrue(expectedBuiltIns.isSubset(of: Set(packages.map { $0.manifest.id })))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("com.flow.soft-glow.floweffect").path
        ))
    }

    func testEffectPackageManifestValidatesAndDecodes() throws {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.glow",
            name: "Glow",
            category: "Stylize",
            version: "1.0.0",
            description: "Soft highlight bloom.",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: "preview.png",
            parameters: [
                EffectPackageParameter(
                    key: "intensity",
                    title: "Intensity",
                    defaultValue: 0.5,
                    minimum: 0,
                    maximum: 2,
                    step: 0.01,
                    unit: nil
                )
            ]
        )
        let data = try JSONEncoder().encode(manifest)
        let decoded = try EffectPackageValidator.decodeAndValidate(
            manifestData: data,
            shaderSource: validEffectShader
        )
        XCTAssertEqual(decoded, manifest)
    }

    func testEffectPackageRejectsDuplicateParameterKeys() {
        let parameter = EffectPackageParameter(
            key: "amount",
            title: "Amount",
            defaultValue: 0.5,
            minimum: 0,
            maximum: 1,
            step: 0.01,
            unit: nil
        )
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: [parameter, parameter]
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: validEffectShader
        ))
    }

    func testEffectPackageRejectsInvalidParameterBounds() {
        let parameter = EffectPackageParameter(
            key: "amount",
            title: "Amount",
            defaultValue: 2,
            minimum: 0,
            maximum: 1,
            step: 0.01,
            unit: nil
        )
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: [parameter]
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: validEffectShader
        ))
    }

    func testEffectPackageRejectsUnexpectedShaderEntryPoint() {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: []
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: "kernel void main() {}"
        ))
    }

    func testEffectPackageRejectsUnsupportedSchemaVersion() {
        let manifest = EffectPackageManifest(
            schemaVersion: 99,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: []
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: validEffectShader
        ))
    }

    func testEffectPackageRejectsUnsupportedShaderContractVersion() {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 99,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: []
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: validEffectShader
        )) { error in
            guard case EffectPackageError.unsupportedShaderContract(99) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testEffectPackageRejectsLegacyShaderSignature() {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: []
        )
        XCTAssertThrowsError(try EffectPackageValidator.validate(
            manifest: manifest,
            shaderSource: "kernel void flow_main() {}"
        ))
    }

    func testEffectPackageParameterBufferUsesManifestOrderAndZeroPadding() throws {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: [
                EffectPackageParameter(key: "first", title: "First", defaultValue: 0.25, minimum: 0, maximum: 1, step: 0.01, unit: nil),
                EffectPackageParameter(key: "second", title: "Second", defaultValue: 0.5, minimum: 0, maximum: 2, step: 0.01, unit: nil)
            ]
        )
        let values = try EffectShaderABI.packedParameters(for: manifest, overrides: ["second": 1.5])
        XCTAssertEqual(values.count, EffectShaderABI.parameterCapacity)
        XCTAssertEqual(values[0], 0.25, accuracy: 0.0001)
        XCTAssertEqual(values[1], 1.5, accuracy: 0.0001)
        XCTAssertTrue(values.dropFirst(2).allSatisfy { $0 == 0 })
    }

    func testEffectPackageParameterBufferRejectsUnknownAndOutOfRangeValues() {
        let manifest = EffectPackageManifest(
            schemaVersion: 1,
            shaderContractVersion: 1,
            id: "com.toxxic.test",
            name: "Test",
            category: "Utility",
            version: "1.0.0",
            description: "",
            entryPoint: "flow_main",
            shaderFile: "shader.metal",
            previewFile: nil,
            parameters: [
                EffectPackageParameter(key: "amount", title: "Amount", defaultValue: 0.5, minimum: 0, maximum: 1, step: 0.01, unit: nil)
            ]
        )
        XCTAssertThrowsError(try EffectShaderABI.packedParameters(for: manifest, overrides: ["unknown": 0.5]))
        XCTAssertThrowsError(try EffectShaderABI.packedParameters(for: manifest, overrides: ["amount": 2]))
        XCTAssertThrowsError(try EffectShaderABI.packedParameters(for: manifest, overrides: ["amount": .infinity]))
    }

    private var validEffectShader: String {
        """
        #include <metal_stdlib>
        using namespace metal;

        kernel void flow_main(
            texture2d<half, access::read> inputTexture [[texture(0)]],
            texture2d<half, access::write> outputTexture [[texture(1)]],
            constant float *parameters [[buffer(0)]],
            uint2 position [[thread_position_in_grid]]
        ) {
            if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) {
                return;
            }
            half4 color = inputTexture.read(position);
            outputTexture.write(color, position);
        }
        """
    }

}


final class RenderGraphTests: XCTestCase {
    func testRenderGraphExecutesNodesInOrder() throws {
        let context = RenderContext(
            backend: .cpu,
            imageContext: CIContext(options: [.cacheIntermediates: false])
        )
        var graph = RenderGraph()
        graph.append { image, _ in
            image.transformed(by: CGAffineTransform(translationX: 10, y: 0))
        }
        graph.append { image, _ in
            image.transformed(by: CGAffineTransform(scaleX: 2, y: 2))
        }

        let input = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20))
        let output = try graph.execute(input: input, context: context)

        XCTAssertEqual(graph.nodeCount, 2)
        XCTAssertEqual(output.extent.origin.x, 20, accuracy: 0.001)
        XCTAssertEqual(output.extent.width, 40, accuracy: 0.001)
    }

    func testRenderEngineCreatesOutputUsingSelectedContext() throws {
        let context = RenderContext(
            backend: .cpu,
            imageContext: CIContext(options: [.cacheIntermediates: false])
        )
        let input = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        let output = try XCTUnwrap(
            FlowRenderEngine().render(input: input, graph: RenderGraph(), context: context)
        )

        XCTAssertEqual(output.width, 16)
        XCTAssertEqual(output.height, 16)
    }

    func testRenderContextUsesSoftwareBackendWithoutMetalDevice() throws {
        let manager = MetalDeviceManager(device: nil)
        let context = try manager.makeRenderContext(backend: .automatic)

        XCTAssertFalse(manager.isGPUAvailable)
        XCTAssertNotNil(context.imageContext)
        XCTAssertThrowsError(try manager.makeRenderContext(backend: .gpu))
    }
}


final class MetalExecutionTests: XCTestCase {
    func testBuiltInEffectsRenderThroughTheSharedGraph() throws {
        let renderer = MetalEffectRenderer(device: nil)
        let input = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 24)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        }
        let effects = TimelineEffectKind.allCases.map { TimelineEffect(kind: $0) }

        let output = try XCTUnwrap(renderer.render(image: input, effects: effects, backend: .cpu))

        XCTAssertEqual(output.size.width, 32, accuracy: 0.001)
        XCTAssertEqual(output.size.height, 24, accuracy: 0.001)
        XCTAssertEqual(output.imageOrientation, .up)
    }


    func testMetalShaderCompilationPipelineDispatchAndTextureReuse() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            throw XCTSkip("Metal is unavailable on this test device.")
        }

        let source = """
        #include <metal_stdlib>
        using namespace metal;

        kernel void fillTexture(
            texture2d<float, access::write> output [[texture(0)]],
            uint2 position [[thread_position_in_grid]]
        ) {
            if (position.x < output.get_width() && position.y < output.get_height()) {
                output.write(float4(0.25, 0.5, 0.75, 1.0), position);
            }
        }
        """

        let compiler = MetalShaderCompiler(device: device)
        let library = try compiler.compile(source: source)
        let cache = MetalPipelineCache(device: device)
        let pipeline = try cache.pipeline(
            library: library,
            functionName: "fillTexture",
            cacheKey: "render-foundation-fill-texture-v1"
        )
        let cachedPipeline = try cache.pipeline(
            library: library,
            functionName: "fillTexture",
            cacheKey: "render-foundation-fill-texture-v1"
        )
        XCTAssertTrue(pipeline === cachedPipeline)

        let pool = MetalTexturePool(device: device, maximumPooledTextures: 2, maximumPooledBytes: 1_024)
        let texture = try XCTUnwrap(pool.acquire(width: 8, height: 8, pixelFormat: .rgba8Unorm))
        let dispatcher = MetalComputeDispatcher(commandQueue: commandQueue)
        let commandBuffer = try dispatcher.dispatch(
            pipeline: pipeline,
            threadCount: MTLSize(width: 8, height: 8, depth: 1),
            textures: [0: texture],
            waitUntilCompleted: true
        )

        XCTAssertEqual(commandBuffer.status, .completed)
        pool.recycle(texture)
        let reusedTexture = try XCTUnwrap(pool.acquire(width: 8, height: 8, pixelFormat: .rgba8Unorm))
        XCTAssertTrue(texture === reusedTexture)
    }
}

final class MetalTextureBridgeTests: XCTestCase {
    func testPreviewAndFinalTextureQualitySelectExpectedFormats() {
        let deviceManager = MetalDeviceManager(device: MTLCreateSystemDefaultDevice())
        let preview = try? deviceManager.makeRenderContext(textureQuality: .preview)
        let final = try? deviceManager.makeRenderContext(textureQuality: .final)
        XCTAssertEqual(preview?.texturePixelFormat, .bgra8Unorm)
        XCTAssertEqual(final?.texturePixelFormat, .rgba16Float)
    }

    func testTextureBridgeRejectsCPUOnlyContext() {
        let bridge = MetalTextureBridge()
        let context = RenderContext(backend: .cpu, imageContext: CIContext(options: [.cacheIntermediates: false]))
        XCTAssertThrowsError(try bridge.makeInputTexture(from: CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)), context: context)) {
            XCTAssertTrue($0 is MetalTextureBridgeError)
        }
    }
    func testTextureBridgeUsesRGBA16FloatAndPreservesDimensions() throws {
        let manager = MetalDeviceManager()
        guard manager.isGPUAvailable else { throw XCTSkip("Metal is unavailable on this test device.") }
        let context = try manager.makeRenderContext(backend: .gpu)
        let source = CIImage(color: CIColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 1)).cropped(to: CGRect(x: 0, y: 0, width: 12, height: 7))
        let bridge = MetalTextureBridge()
        let texture = try bridge.makeInputTexture(from: source, context: context)
        defer { manager.texturePool?.recycle(texture) }
        XCTAssertEqual(texture.pixelFormat, .rgba16Float)
        XCTAssertEqual(texture.width, 12)
        XCTAssertEqual(texture.height, 7)
        let roundTrip = try bridge.makeImage(from: texture)
        XCTAssertEqual(roundTrip.extent.integral.width, 12)
        XCTAssertEqual(roundTrip.extent.integral.height, 7)
    }
    func testTextureBridgePreservesPixelOrientationAndColour() throws {
        let manager = MetalDeviceManager()
        guard manager.isGPUAvailable else { throw XCTSkip("Metal is unavailable on this test device.") }
        let context = try manager.makeRenderContext(backend: .gpu)
        let bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        let lower = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 4))
        let upper = CIImage(color: CIColor(red: 0, green: 0, blue: 1, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 4, width: 8, height: 4))
        let source = upper.composited(over: lower).cropped(to: bounds)
        let bridge = MetalTextureBridge()
        let texture = try bridge.makeInputTexture(from: source, context: context)
        defer { manager.texturePool?.recycle(texture) }
        let roundTrip = try bridge.makeImage(from: texture)

        func renderedBytes(_ image: CIImage) throws -> [UInt8] {
            var pixelBuffer: CVPixelBuffer?
            let attributes = [
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ] as CFDictionary
            let status = CVPixelBufferCreate(kCFAllocatorDefault, 8, 8, kCVPixelFormatType_32BGRA, attributes, &pixelBuffer)
            guard status == kCVReturnSuccess, let pixelBuffer else {
                throw MetalTextureBridgeError.imageConversionFailed
            }
            context.imageContext.render(image, to: pixelBuffer)
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
            guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
                throw MetalTextureBridgeError.imageConversionFailed
            }
            let count = CVPixelBufferGetBytesPerRow(pixelBuffer) * CVPixelBufferGetHeight(pixelBuffer)
            return Array(UnsafeBufferPointer(start: baseAddress.assumingMemoryBound(to: UInt8.self), count: count))
        }

        let sourceBytes = try renderedBytes(source)
        let roundTripBytes = try renderedBytes(roundTrip)
        let maximumDifference = zip(sourceBytes, roundTripBytes)
            .map { abs(Int($0) - Int($1)) }
            .max() ?? 0
        XCTAssertLessThanOrEqual(maximumDifference, 3)
    }

    func testPackageParameterPackingRejectsMoreThanABICapacity() {
        let parameters = (0..<33).map { index in
            EffectPackageParameter(key: "p\(index)", title: "Parameter \(index)", defaultValue: 0.5, minimum: 0, maximum: 1, step: 0.01, unit: nil)
        }
        let manifest = EffectPackageManifest(schemaVersion: 1, shaderContractVersion: 1, id: "com.toxxic.capacity", name: "Capacity", category: "Utility", version: "1.0.0", description: "", entryPoint: "flow_main", shaderFile: "shader.metal", previewFile: nil, parameters: parameters)
        XCTAssertThrowsError(try EffectShaderABI.packedParameters(for: manifest))
    }
    func testPackageKernelExecutesAsOrderedRenderGraphNode() throws {
        let manager = MetalDeviceManager()
        guard manager.isGPUAvailable else { throw XCTSkip("Metal is unavailable on this test device.") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("floweffect")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = """
        {"schemaVersion":1,"shaderContractVersion":1,"id":"com.toxxic.identity","name":"Identity","category":"Utility","version":"1.0.0","description":"","entryPoint":"flow_main","shaderFile":"shader.metal","previewFile":null,"parameters":[]}
        """
        let shader = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void flow_main(
            texture2d<half, access::read> inputTexture [[texture(0)]],
            texture2d<half, access::write> outputTexture [[texture(1)]],
            constant float *parameters [[buffer(0)]],
            uint2 position [[thread_position_in_grid]]
        ) {
            if (position.x >= outputTexture.get_width() || position.y >= outputTexture.get_height()) { return; }
            outputTexture.write(inputTexture.read(position), position);
        }
        """
        try Data(manifest.utf8).write(to: root.appendingPathComponent("effects.json"))
        try Data(shader.utf8).write(to: root.appendingPathComponent("shader.metal"))
        let serviceRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: serviceRoot) }
        let service = try EffectPackageService(rootDirectory: serviceRoot, device: manager.device)
        let compiled = try service.compile(at: root)
        var graph = RenderGraph()
        graph.append { image, _ in image }
        graph.appendPackageEffect(compiled)
        let context = try manager.makeRenderContext(backend: .gpu)
        let input = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let output = try XCTUnwrap(FlowRenderEngine().renderThrowing(input: input, graph: graph, context: context))
        XCTAssertEqual(output.width, 8)
        XCTAssertEqual(output.height, 8)

        let sourceImage = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { drawing in
            UIColor.systemRed.setFill()
            drawing.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let effectOutput = try XCTUnwrap(MetalEffectRenderer(device: manager.device).render(
            image: sourceImage,
            effects: [],
            packageEffects: [PackageEffectNode(package: compiled)],
            backend: .gpu
        ))
        XCTAssertEqual(effectOutput.size.width, 8)
        XCTAssertEqual(effectOutput.size.height, 8)
    }
}


final class TimelineCoordinateSpaceTests: XCTestCase {
    func testZeroFrameAndPlayheadShareTheSameRulerCoordinate() {
        let layout = TimelineCoordinateSpace(laneWidth: 300, pointsPerSecond: 12, playheadTime: 0)
        XCTAssertEqual(layout.x(forFrame: 0, frameRate: 60), 150, accuracy: 0.001)
        XCTAssertEqual(layout.x(forSeconds: 0), 150, accuracy: 0.001)
    }

    func testCurrentPlayheadRemainsCenteredAsTimelineScrolls() {
        let layout = TimelineCoordinateSpace(laneWidth: 280, pointsPerSecond: 18, playheadTime: 4.25)
        XCTAssertEqual(layout.x(forSeconds: 4.25), 140, accuracy: 0.001)
        XCTAssertEqual(layout.x(forFrame: 255, frameRate: 60), 140, accuracy: 0.001)
    }
}

final class RenderRequestCoordinatorTests: XCTestCase {
    func testEffectStackRevisionParticipatesInRequestIdentity() {
        let base = RenderRequestIdentity(projectID: UUID(), compositionID: UUID(),
            compositionRevision: 1, frame: 2, width: 320, height: 180,
            colourSpace: "linear-srgb-premultiplied-v1", effectStackRevision: "stack-a")
        let changed = RenderRequestIdentity(projectID: base.projectID, compositionID: base.compositionID,
            compositionRevision: base.compositionRevision, frame: base.frame, width: base.width,
            height: base.height, colourSpace: base.colourSpace, effectStackRevision: "stack-b")
        XCTAssertNotEqual(base, changed)
    }

    func testConcurrentRequestsKeepIndependentLifetimes() {
        let coordinator = RenderRequestCoordinator()
        let identity = RenderRequestIdentity(projectID: UUID(), compositionID: UUID(),
            compositionRevision: 3, frame: 12, width: 540, height: 960,
            colourSpace: "linear-srgb-premultiplied-v1", effectStackRevision: "stack-a")
        let first = coordinator.begin(identity)
        XCTAssertTrue(coordinator.isCurrent(first))
        XCTAssertEqual(coordinator.identity(for: first), identity)
        let second = coordinator.begin(identity)
        XCTAssertTrue(coordinator.isCurrent(first))
        XCTAssertTrue(coordinator.isCurrent(second))
        coordinator.finish(first)
        XCTAssertFalse(coordinator.isCurrent(first))
        XCTAssertTrue(coordinator.isCurrent(second))
        coordinator.cancel()
        XCTAssertFalse(coordinator.isCurrent(second))
    }
}


@MainActor
final class TimelineFrameCompositorTests: XCTestCase {
    func testShapeCompositionProducesAFrameThroughCIImageGraph() async throws {
        var project = EditorProject.make(name: "CI Composition Test")
        let shapeID = try XCTUnwrap(TimelineGraphEngine.addShape(
            to: &project,
            kind: .rectangle,
            name: "Graph Rectangle"
        ))
        let composition = try XCTUnwrap(project.compositions.first)
        XCTAssertTrue(composition.layers.contains(where: { $0.id == shapeID }))

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowCompositorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let cache = PreviewFrameCache()
        let compositor = TimelineFrameCompositor()
        let scale = min(96 / CGFloat(composition.width), 96 / CGFloat(composition.height))
        let rendered = await compositor.render(
            composition: composition,
            project: project,
            repository: repository,
            cache: cache,
            frame: 0,
            depth: 0,
            outputSize: CGSize(width: 96, height: 96),
            renderScaleOverride: scale,
            usePrecompositionCache: false,
            isRealTimePlayback: false,
            textureQuality: .preview
        )
        XCTAssertEqual(rendered?.cgImage?.width, 96)
        XCTAssertEqual(rendered?.cgImage?.height, 96)
        cache.close(projectID: project.id)
    }
}

@MainActor
final class PreviewFrameCacheVariantTests: XCTestCase {
    func testSoloPreviewUsesAnIndependentCacheVariant() {
        let project = EditorProject.make(name: "Solo Cache")
        let composition = try! XCTUnwrap(project.compositions.first)
        let normal = TimelineFrameCompositor.cacheVariant(for: composition, project: project)
        let solo = TimelineFrameCompositor.cacheVariant(for: composition, project: project, soloLayerID: UUID())
        let hidden = TimelineFrameCompositor.cacheVariant(for: composition, project: project, hiddenLayerID: UUID())
        XCTAssertNotEqual(normal, solo)
        XCTAssertNotEqual(normal, hidden)
        XCTAssertNotEqual(solo, hidden)
    }

    func testNearestPrecompositionFrameKeepsTheLastRenderedFrameAvailable() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        await cache.cachePrecompositionFrame(image, projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 5, cacheVariant: "preview")
        await cache.cachePrecompositionFrame(image, projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 7, cacheVariant: "preview")

        let nearest = await cache.nearestPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            atOrBefore: 8,
            maxDistance: 3,
            cacheVariant: "preview"
        )
        XCTAssertEqual(nearest?.frame, 7)
        let distant = await cache.nearestPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            atOrBefore: 12,
            maxDistance: 3,
            cacheVariant: "preview"
        )
        XCTAssertNil(distant)
        cache.close(projectID: projectID)
    }

    func testTransientPlaybackFrameIsImmediatelyAvailableInMemory() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }

        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 3,
            frame: 12,
            cacheVariant: "playback-memory",
            persistToDisk: false
        )

        XCTAssertNotNil(cache.cachedPrecompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 3,
            frame: 12,
            cacheVariant: "playback-memory"
        ))
        let coverage = await cache.cacheCoverage(
            projectID: projectID,
            compositionID: compositionID,
            revision: 3,
            frameCount: 20,
            cacheVariant: "playback-memory",
            includeDisk: false
        )
        XCTAssertTrue(coverage.contains { $0.level == .memory && $0.startFrame == 12 && $0.endFrame == 13 })
        cache.close(projectID: projectID)
    }

    func testTransientMediaFrameIsImmediatelyAvailableInMemory() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let mediaID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }

        await cache.cacheMediaFrame(
            image,
            projectID: projectID,
            mediaID: mediaID,
            frame: 24,
            renderSize: CGSize(width: 8, height: 8),
            persistToDisk: false
        )

        XCTAssertNotNil(cache.cachedMediaFrame(
            projectID: projectID,
            mediaID: mediaID,
            sourceFrame: 24,
            renderSize: CGSize(width: 8, height: 8)
        ))
        cache.close(projectID: projectID)
    }

    func testPrecompositionFramesAreIsolatedByOutputVariant() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        await cache.cachePrecompositionFrame(image, projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w8-h8-linear-srgb-v1")
        let matchingVariant = await cache.precompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w8-h8-linear-srgb-v1")
        let otherVariant = await cache.precompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w16-h16-linear-srgb-v1")
        XCTAssertNotNil(matchingVariant)
        XCTAssertNil(otherVariant)
        XCTAssertNotNil(cache.cachedPrecompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w8-h8-linear-srgb-v1"))
        await cache.waitForPendingWrites()
        await cache.waitForPendingDiskWrites(projectID: projectID)
        cache.clearMemory()
        XCTAssertNil(cache.cachedPrecompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w8-h8-linear-srgb-v1"))
        let restored = await cache.precompositionFrame(projectID: projectID, compositionID: compositionID,
            revision: 1, frame: 4, cacheVariant: "w8-h8-linear-srgb-v1")
        XCTAssertNotNil(restored)
        cache.close(projectID: projectID)
    }

    func testMissingPrecompositionFrameReturnsNilWithoutAddingCoverage() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let variant = "missing-frame-test"

        let image = await cache.precompositionFrame(
            projectID: projectID,
            compositionID: compositionID,
            revision: 0,
            frame: 4,
            cacheVariant: variant
        )
        XCTAssertNil(image)

        let coverage = await cache.cacheCoverage(
            projectID: projectID,
            compositionID: compositionID,
            revision: 0,
            frameCount: 12,
            cacheVariant: variant,
            includeDisk: true
        )
        XCTAssertTrue(coverage.isEmpty)
    }
}


final class CompositionPlaybackClockTests: XCTestCase {
    func testClockAdvancesAtCompositionFrameRate() {
        var clock = CompositionPlaybackClock(frameRate: 30, durationFrames: 300)
        clock.play(at: 100)
        XCTAssertEqual(clock.frame(at: 100.5), 15)
        XCTAssertEqual(clock.frame(at: 101), 30)
    }

    @MainActor
    func testPlaybackDriverRunsWithoutASelectedSourcePlayer() {
        let driver = CompositionPlaybackDriver()
        driver.configure(frameRate: 60, durationFrames: 120, initialFrame: 0, loopEnabled: false)
        driver.play()
        XCTAssertTrue(driver.isPlaying)
        driver.pause()
        XCTAssertFalse(driver.isPlaying)
    }

    func testClockPauseAndSeekPreserveFrameAlignment() {
        var clock = CompositionPlaybackClock(frameRate: 24, durationFrames: 240)
        clock.play(at: 10)
        XCTAssertEqual(clock.pause(at: 10.5), 12)
        XCTAssertFalse(clock.isPlaying)
        clock.seek(to: 90, at: 20)
        XCTAssertEqual(clock.frame(at: 25), 90)
        clock.play(at: 25)
        XCTAssertEqual(clock.frame(at: 25.25), 96)
    }

    func testClockLoopsAndClampsAtCompositionEnd() {
        var looping = CompositionPlaybackClock(frameRate: 10, durationFrames: 20, initialFrame: 15, loopEnabled: true)
        looping.play(at: 0)
        XCTAssertEqual(looping.frame(at: 1), 5)

        var bounded = CompositionPlaybackClock(frameRate: 10, durationFrames: 20, initialFrame: 18)
        bounded.play(at: 0)
        XCTAssertEqual(bounded.frame(at: 1), 19)
    }

    func testClockRejectsInvalidHostTimeAndStopsAtFrameZero() {
        var clock = CompositionPlaybackClock(frameRate: 30, durationFrames: 90, initialFrame: 20)
        clock.play(at: 4)
        XCTAssertEqual(clock.frame(at: .infinity), 20)
        clock.stop()
        XCTAssertEqual(clock.frame(at: 10), 0)
        XCTAssertFalse(clock.isPlaying)
    }
}

final class TimelineFrameSchedulerTests: XCTestCase {
    func testSourceFrameUsesClipSourceInAndPlaybackRate() {
        let mediaID = UUID()
        let clip = TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 10,
            sourceStartFrame: 4, durationFrames: 8, playbackRate: 2)
        let layer = TimelineLayer(name: "Video", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 30)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 13), 10)
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 19))
    }

    func testLegacyTimelineClipDecodesWithoutReverseAndHoldFlags() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "mediaID": "00000000-0000-0000-0000-000000000002",
          "trackIndex": 0,
          "startFrame": 10,
          "sourceStartFrame": 4,
          "durationFrames": 8,
          "playbackRate": 1
        }
        """.data(using: .utf8)!
        let clip = try JSONDecoder().decode(TimelineClip.self, from: json)
        XCTAssertFalse(clip.reversesPlayback)
        XCTAssertFalse(clip.holdsSourceFrame)
        XCTAssertNil(clip.sourceDurationFrames)
    }

    func testTimelineClipPersistsReverseAndHoldFlags() throws {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, durationFrames: 10,
            isReversed: true, isHoldFrame: true, sourceDurationFrames: 120)
        let decoded = try JSONDecoder().decode(TimelineClip.self, from: JSONEncoder().encode(clip))
        XCTAssertTrue(decoded.reversesPlayback)
        XCTAssertTrue(decoded.holdsSourceFrame)
        XCTAssertEqual(decoded.sourceDurationFrames, 120)
    }

    func testReverseClipMapsBackwardFromItsSourceInFrame() {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 20,
            durationFrames: 6,
            playbackRate: 2,
            isReversed: true
        )
        let layer = TimelineLayer(
            name: "Reverse",
            trackIndex: 0,
            source: .media,
            sourceMediaID: mediaID,
            clips: [clip],
            durationFrames: 20
        )

        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 10), 20)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 12), 16)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 15), 10)
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 16))
    }

    func testSourceFrameStopsAtMeasuredSourceDuration() {
        let mediaID = UUID()
        let clip = TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 0,
            sourceStartFrame: 8, durationFrames: 6, sourceDurationFrames: 10)
        let layer = TimelineLayer(name: "Trimmed Source", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 6)

        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 0), 8)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 1), 9)
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 2))
    }

    func testSlowMotionUsesAllAvailableSourceFrames() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, sourceStartFrame: 0,
            durationFrames: 1, playbackRate: 0.5, sourceDurationFrames: 10)
        XCTAssertEqual(clip.maximumSourceBoundedDurationFrames, 19)
    }

    func testTrimEndClampsToMeasuredSourceDuration() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 4,
            sourceStartFrame: 8, durationFrames: 10, sourceDurationFrames: 10)
        let trimmed = try! XCTUnwrap(TimelineEngine.trimEnd(clip, to: 30))
        XCTAssertEqual(trimmed.durationFrames, 2)
    }

    func testReverseClipTrimAndSplitAdvanceSourceBackward() {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 20,
            durationFrames: 10,
            playbackRate: 2,
            isReversed: true
        )
        let trimmed = try! XCTUnwrap(TimelineEngine.trimStart(clip, to: 13))
        XCTAssertEqual(trimmed.startFrame, 13)
        XCTAssertEqual(trimmed.sourceStartFrame, 14)
        XCTAssertEqual(trimmed.durationFrames, 7)

        let split = try! XCTUnwrap(TimelineEngine.split(clip, at: 13))
        XCTAssertEqual(split.0.durationFrames, 3)
        XCTAssertEqual(split.1.sourceStartFrame, 14)
        XCTAssertEqual(split.1.durationFrames, 7)
    }

    func testHoldClipTrimAndSplitKeepTheHeldSourceFrame() {
        let clip = TimelineClip(
            mediaID: UUID(),
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 7,
            durationFrames: 10,
            playbackRate: 2,
            isHoldFrame: true
        )
        let trimmed = try! XCTUnwrap(TimelineEngine.trimStart(clip, to: 13))
        XCTAssertEqual(trimmed.sourceStartFrame, 7)

        let split = try! XCTUnwrap(TimelineEngine.split(clip, at: 13))
        XCTAssertEqual(split.1.sourceStartFrame, 7)
    }

    func testReverseClipReturnsNilWhenItMovesBeforeSourceZero() {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 0,
            sourceStartFrame: 2,
            durationFrames: 4,
            playbackRate: 2,
            isReversed: true
        )
        let layer = TimelineLayer(name: "Reverse", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 4)

        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 2))
    }

    func testHoldClipAlwaysUsesItsSourceFrame() {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 5,
            sourceStartFrame: 11,
            durationFrames: 8,
            playbackRate: 4,
            isHoldFrame: true
        )
        let layer = TimelineLayer(name: "Hold", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 20)

        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 5), 11)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 10), 11)
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 13))
    }

    func testUnsegmentedLayerMapsCompositionFrameToLocalSourceFrame() {
        let layer = TimelineLayer(name: "Video", trackIndex: 0, source: .media,
            startFrame: 5, durationFrames: 20)
        XCTAssertEqual(TimelineFrameScheduler.sourceFrame(for: layer, at: 12), 7)
        XCTAssertNil(TimelineFrameScheduler.sourceFrame(for: layer, at: 4))
    }

    func testPersistentSoloIncludesNullDescendants() {
        let null = TimelineLayer(name: "Null", trackIndex: 2, source: .null, durationFrames: 30, isSolo: true)
        let child = TimelineLayer(name: "Child", trackIndex: 1, source: .shape, durationFrames: 30, parentLayerID: null.id)
        let outside = TimelineLayer(name: "Outside", trackIndex: 0, source: .shape, durationFrames: 30)
        let composition = TimelineComposition(name: "Null Solo", width: 100, height: 100,
            frameRate: 30, durationFrames: 30, layers: [null, child, outside])
        XCTAssertEqual(TimelineFrameScheduler.soloIncludedLayerIDs(in: composition, soloLayerID: nil), Set([null.id, child.id]))
    }

    func testPersistentSoloFiltersActiveLayersAndAdjustmentSoloKeepsItsInputStack() {
        let base = TimelineLayer(name: "Base", trackIndex: 0, source: .shape, durationFrames: 30)
        let adjustment = TimelineLayer(name: "Grade", trackIndex: 2, source: .adjustment, durationFrames: 30, isSolo: true)
        let unrelated = TimelineLayer(name: "Top", trackIndex: 3, source: .shape, durationFrames: 30)
        let adjustmentComposition = TimelineComposition(name: "Adjustment Solo", width: 100, height: 100,
            frameRate: 30, durationFrames: 30, layers: [base, adjustment, unrelated])
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: adjustmentComposition, at: 5).map(\.id), [base.id, adjustment.id])

        var groupComposition = TimelineComposition(name: "Group Solo", width: 100, height: 100,
            frameRate: 30, durationFrames: 30)
        let group = TimelineLayer(name: "Group", trackIndex: 3, source: .group, durationFrames: 30, isSolo: true)
        let child = TimelineLayer(name: "Child", trackIndex: 2, source: .shape, durationFrames: 30, parentLayerID: group.id)
        let outside = TimelineLayer(name: "Outside", trackIndex: 1, source: .shape, durationFrames: 30)
        groupComposition.layers = [group, child, outside]
        XCTAssertEqual(TimelineFrameScheduler.activeLayers(in: groupComposition, at: 5).map(\.id), [child.id, group.id])
    }

    func testGroupingAndUngroupingPreserveParentAndChildPayload() throws {
        var project = EditorProject.make(name: "Nested Group")
        let parent = TimelineLayer(name: "Parent", trackIndex: 4, source: .group, durationFrames: 90)
        let keys = [TimelineKeyframe(frame: 5, property: "position", values: [20, 0])]
        let effect = TimelineEffect(kind: .brightnessContrast)
        let first = TimelineLayer(name: "First", trackIndex: 1, source: .shape,
            transform: TimelineTransform(positionX: 20), keyframes: keys, durationFrames: 60, parentLayerID: parent.id,
            effects: [effect])
        let audioMediaID = UUID()
        let audioClip = TimelineClip(mediaID: audioMediaID, trackIndex: 0, startFrame: 12, sourceStartFrame: 3, durationFrames: 20)
        let second = TimelineLayer(name: "Second", trackIndex: 0, source: .media, sourceMediaID: audioMediaID,
            clips: [audioClip], startFrame: 12, durationFrames: 20, parentLayerID: parent.id,
            audioSettings: TimelineAudioSettings(volume: 0.4, volumeKeyframes: [
                TimelineKeyframe(frame: 0, property: "audioVolume", values: [0.4])
            ]))
        project.compositions[0].layers = [parent, first, second]
        let groupID = try XCTUnwrap(TimelineGraphEngine.groupLayers(in: &project, selectedLayerIDs: [first.id, second.id]))
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == groupID })?.parentLayerID, parent.id)
        let firstBefore = project.compositions[0].layers.first(where: { $0.id == first.id })
        let secondBefore = project.compositions[0].layers.first(where: { $0.id == second.id })
        XCTAssertTrue(TimelineGraphEngine.ungroupLayers(in: &project, groupLayerID: groupID))
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.transform, firstBefore?.transform)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.keyframes, firstBefore?.keyframes)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.effects, firstBefore?.effects)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.parentLayerID, parent.id)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.audioSettings, secondBefore?.audioSettings)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.clips, secondBefore?.clips)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.startFrame, secondBefore?.startFrame)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.durationFrames, secondBefore?.durationFrames)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.parentLayerID, parent.id)
    }

    func testActiveLayersCanRenderOnlyTheSoloLayer() {
        let low = TimelineLayer(name: "Low", trackIndex: 0, source: .shape, durationFrames: 20)
        let high = TimelineLayer(name: "High", trackIndex: 2, source: .shape, durationFrames: 20)
        let composition = TimelineComposition(name: "Solo", width: 100, height: 100,
            frameRate: 30, durationFrames: 20, layers: [low, high])

        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 5, soloLayerID: high.id)
        XCTAssertEqual(active.map(\.id), [high.id])
        let hidden = TimelineFrameScheduler.activeLayers(in: composition, at: 5, hiddenLayerID: high.id)
        XCTAssertEqual(hidden.map(\.id), [low.id])
    }

    func testActiveLayersRespectVisibilityMatteExclusionAndTrackOrder() {
        let low = TimelineLayer(name: "Low", trackIndex: 0, source: .shape, durationFrames: 20)
        let high = TimelineLayer(name: "High", trackIndex: 2, source: .shape, durationFrames: 20)
        let hidden = TimelineLayer(name: "Hidden", trackIndex: 3, source: .shape, durationFrames: 20, isVisible: false)
        let matte = TimelineLayer(name: "Matte", trackIndex: 1, source: .shape, durationFrames: 20)
        let composition = TimelineComposition(name: "Test", width: 100, height: 100,
            frameRate: 30, durationFrames: 20, layers: [low, high, hidden, matte])
        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 5, excluding: [matte.id])
        XCTAssertEqual(active.map(\.id), [low.id, high.id])
    }
}


final class RenderingBackendParityTests: XCTestCase {
    func testBuiltInEffectsRenderThroughCPUFallbackAndBundledMetalPackages() throws {
        let renderer = MetalEffectRenderer()
        guard renderer.isGPUAvailable else { throw XCTSkip("Metal is unavailable on this test device.") }
        let source = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { output in
            let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
            output.cgContext.setFillColor(UIColor(red: 0.12, green: 0.35, blue: 0.72, alpha: 1).cgColor)
            output.cgContext.fill(bounds)
            output.cgContext.setFillColor(UIColor(red: 0.92, green: 0.24, blue: 0.16, alpha: 1).cgColor)
            output.cgContext.fillEllipse(in: CGRect(x: 7, y: 7, width: 18, height: 18))
        }
        let effects = [
            TimelineEffect(kind: .brightnessContrast, parameters: ["brightness": 0.04, "contrast": 1.15]),
            TimelineEffect(kind: .gaussianBlur, parameters: ["radius": 1.5])
        ]
        let cpu = try XCTUnwrap(renderer.render(image: source, effects: effects, backend: .cpu))
        let gpu = try XCTUnwrap(renderer.render(image: source, effects: effects, backend: .gpu))
        XCTAssertEqual(cpu.size, source.size)
        XCTAssertEqual(gpu.size, source.size)
    }
}

final class TimelinePackageEffectModelTests: XCTestCase {
    func testLayerPersistsPackageEffectReferences() throws {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "intensity", values: [0.25]),
            TimelineKeyframe(frame: 20, property: "intensity", values: [1.25], interpolation: .easeInOut)
        ]
        let reference = TimelinePackageEffect(
            packageID: "com.toxxic.glow",
            packageVersion: "1.2.0",
            parameters: ["intensity": 0.75],
            keyframes: keyframes
        )
        let layer = TimelineLayer(name: "Footage", trackIndex: 0, source: .media, packageEffects: [reference])
        let data = try JSONEncoder().encode(layer)
        let decoded = try JSONDecoder().decode(TimelineLayer.self, from: data)
        XCTAssertEqual(decoded.packageEffects, [reference])
        XCTAssertEqual(decoded.packageEffects?.first?.keyframes, keyframes)
        XCTAssertEqual(decoded.displayKeyframes.filter { $0.property.hasPrefix("effect:") }.count, 2)
    }

    func testLegacyEffectKindsResolveToBundledPackageIdentifiers() {
        XCTAssertEqual(TimelineEffectKind.radialBlur.builtInPackageID, "com.flow.builtin.radial-blur")
        XCTAssertEqual(TimelineEffectKind.gaussianBlur.builtInPackageID, "com.flow.builtin.gaussian-blur")
        XCTAssertEqual(TimelineEffectKind.brightnessContrast.builtInPackageID, "com.flow.builtin.brightness-contrast")
        XCTAssertEqual(TimelineEffectKind.saturation.builtInPackageID, "com.flow.builtin.saturation")
        XCTAssertEqual(TimelineEffectKind.vignette.builtInPackageID, "com.flow.builtin.vignette")
        XCTAssertEqual(TimelineEffectKind.hueShift.builtInPackageID, "com.flow.builtin.hue-shift")
        XCTAssertEqual(TimelineEffectKind.colorInvert.builtInPackageID, "com.flow.builtin.color-invert")
    }

    func testPackageParametersAreAnimatableByDefault() {
        let definition = EffectPackageParameter(
            key: "amount", title: "Amount", defaultValue: 0,
            minimum: 0, maximum: 1, step: 0.01
        )
        XCTAssertTrue(definition.supportsAnimation)
    }

    func testPackageEffectParametersEvaluateKeyframesAtRequestedFrame() {
        let definition = EffectPackageParameter(
            key: "intensity", title: "Intensity", defaultValue: 0.5,
            minimum: 0, maximum: 2, step: 0.01
        )
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "intensity", values: [0.2]),
            TimelineKeyframe(frame: 10, property: "intensity", values: [1.2])
        ]
        let values = EffectParameterEvaluator.evaluate(
            definitions: [definition],
            baseValues: ["intensity": 1.5],
            keyframes: keyframes,
            atFrame: 5
        )
        XCTAssertEqual(values["intensity"] ?? -1, 0.7, accuracy: 0.0001)
    }

    func testPackageEffectParameterKeyframesRespectInterpolationAndBounds() {
        let definition = EffectPackageParameter(
            key: "radius", title: "Radius", defaultValue: 4,
            minimum: 0, maximum: 10, step: 0.1
        )
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "radius", values: [2]),
            TimelineKeyframe(frame: 10, property: "radius", values: [20])
        ]
        let values = EffectParameterEvaluator.evaluate(
            definitions: [definition],
            baseValues: [:],
            keyframes: keyframes,
            atFrame: 10
        )
        XCTAssertEqual(values["radius"] ?? -1, 10, accuracy: 0.0001)
    }

    func testNonAnimatablePackageParameterIgnoresKeyframes() {
        let definition = EffectPackageParameter(
            key: "seed", title: "Seed", defaultValue: 1,
            minimum: 0, maximum: 10, step: 1, animatable: false
        )
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "seed", values: [2]),
            TimelineKeyframe(frame: 10, property: "seed", values: [9])
        ]
        let values = EffectParameterEvaluator.evaluate(
            definitions: [definition],
            baseValues: ["seed": 4],
            keyframes: keyframes,
            atFrame: 10
        )
        XCTAssertEqual(values["seed"], 4)
    }

    func testLayerBlendModePersists() throws {
        let layer = TimelineLayer(name: "Blend", trackIndex: 0, source: .shape, blendMode: .multiply)
        let decoded = try JSONDecoder().decode(TimelineLayer.self, from: JSONEncoder().encode(layer))
        XCTAssertEqual(decoded.blendMode, .multiply)
    }

    func testLegacyLayerWithoutBlendModeStillDecodes() throws {
        let layer = TimelineLayer(name: "Legacy Blend", trackIndex: 0, source: .shape)
        let encoded = try JSONEncoder().encode(layer)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "blendMode")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TimelineLayer.self, from: legacyData)
        XCTAssertNil(decoded.blendMode)
    }

    func testLegacyLayerWithoutPackageEffectsStillDecodes() throws {
        let layer = TimelineLayer(name: "Legacy", trackIndex: 0, source: .shape)
        let encoded = try JSONEncoder().encode(layer)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "packageEffects")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TimelineLayer.self, from: legacyData)
        XCTAssertNil(decoded.packageEffects)
        XCTAssertNil(decoded.audioSettings)
    }
}


final class NestedCompositionFrameMappingTests: XCTestCase {
    func testNestedCompositionUsesParentTimeAndNestedFrameRate() {
        XCTAssertEqual(TimelineFrameScheduler.nestedCompositionFrame(
            parentLocalFrame: 15, parentFrameRate: 30, nestedFrameRate: 60, nestedDurationFrames: 300
        ), 30)
    }

    func testNestedFrameMapsBackToParentFrameRate() {
        XCTAssertEqual(TimelineFrameScheduler.parentCompositionFrame(
            nestedFrame: 30, parentFrameRate: 30, nestedFrameRate: 60
        ), 15)
        XCTAssertEqual(TimelineFrameScheduler.parentCompositionFrame(
            nestedFrame: 24, parentFrameRate: 60, nestedFrameRate: 24
        ), 60)
    }

    func testNestedCompositionFrameClampsToDuration() {
        XCTAssertEqual(TimelineFrameScheduler.nestedCompositionFrame(
            parentLocalFrame: 120, parentFrameRate: 30, nestedFrameRate: 60, nestedDurationFrames: 45
        ), 44)
    }
}


final class TimelineAudioSchedulerTests: XCTestCase {
    func testAudioSegmentsRespectClipSourceInRateAndCompositionBounds() {
        let mediaID = UUID()
        let clip = TimelineClip(mediaID: mediaID, trackIndex: 1, startFrame: 20,
            sourceStartFrame: 48, durationFrames: 40, playbackRate: 1.5)
        let layer = TimelineLayer(name: "Music", trackIndex: 1, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 100,
            audioSettings: TimelineAudioSettings(volume: 0.6, fadeInFrames: 8, fadeOutFrames: 10))
        let asset = MediaAsset(id: mediaID, originalName: "Music.m4a", relativePath: "Music.m4a", kind: .audio)
        var project = EditorProject.make(name: "Audio Schedule")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 50
        composition.layers = [layer]
        project.compositions = [composition]

        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].sourceStartFrame, 48)
        XCTAssertEqual(segments[0].destinationStartFrame, 20)
        XCTAssertEqual(segments[0].durationFrames, 30)
        XCTAssertEqual(segments[0].sourceDurationFrames, 45)
        XCTAssertEqual(segments[0].volume, 0.6, accuracy: 0.0001)
        XCTAssertEqual(segments[0].fadeInFrames, 8)
        XCTAssertEqual(segments[0].fadeOutFrames, 10)
    }

    func testAudioGainAutomationIsScheduledAndIncludedInMixIdentity() {
        let mediaID = UUID()
        let automation = [
            TimelineKeyframe(frame: 0, property: "audioVolume", values: [0.25]),
            TimelineKeyframe(frame: 20, property: "audioVolume", values: [1.5], easeInSpeed: [0.02], easeInInfluence: [0.25])
        ]
        let layer = TimelineLayer(
            name: "Animated Music",
            trackIndex: 0,
            source: .media,
            sourceMediaID: mediaID,
            clips: [TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 10, durationFrames: 40)],
            durationFrames: 50,
            audioSettings: TimelineAudioSettings(volume: 0.8, volumeKeyframes: automation)
        )
        let asset = MediaAsset(id: mediaID, originalName: "Music.m4a", relativePath: "Media/Music.m4a", kind: .audio)
        var project = EditorProject.make(name: "Audio Automation")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 60
        composition.layers = [layer]
        project.compositions = [composition]

        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        let segment = try! XCTUnwrap(segments.first)
        XCTAssertEqual(segment.volumeKeyframes.map(\.frame), [0, 20])
        XCTAssertEqual(segment.volumeKeyframes.map(\.property), ["audioVolume", "audioVolume"])
        XCTAssertEqual(segment.volumeKeyframes[0].values.first ?? -1, 0.25, accuracy: 0.0001)
        let initialSignature = TimelineAudioScheduler.signature(in: composition, project: project)

        var changed = automation
        changed[1].easeInSpeed = [0.08]
        composition.layers[0].audioSettings = TimelineAudioSettings(volume: 0.8, volumeKeyframes: changed)
        XCTAssertNotEqual(initialSignature, TimelineAudioScheduler.signature(in: composition, project: project))
    }

    func testAudioWaveformServiceDecodesAndCachesPCMPeaks() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowWaveform-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tone.caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
        buffer.frameLength = 44_100
        let samples = try XCTUnwrap(buffer.floatChannelData).pointee
        for frame in 0..<44_100 {
            samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / 44_100) * 0.35)
        }
        try file.write(from: buffer)

        let service = AudioWaveformService()
        let first = try await service.waveform(for: url, sampleCount: 64)
        let second = try await service.waveform(for: url, sampleCount: 64)
        XCTAssertEqual(first.samples.count, 64)
        XCTAssertEqual(first.durationSeconds, 1, accuracy: 0.02)
        XCTAssertGreaterThan(first.samples.max() ?? 0, 0.2)
        XCTAssertEqual(second, first)
    }

    func testAudioSchedulerFlattensNestedPrecompositionTimingAndGain() {
        let mediaID = UUID()
        let audioAsset = MediaAsset(id: mediaID, originalName: "Nested.m4a", relativePath: "Media/Nested.m4a", kind: .audio)
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 24,
            sourceStartFrame: 12,
            durationFrames: 24,
            sourceDurationFrames: 48
        )
        let nestedLayer = TimelineLayer(
            name: "Nested Audio",
            trackIndex: 1,
            source: .media,
            sourceMediaID: mediaID,
            clips: [clip],
            startFrame: 24,
            durationFrames: 24,
            audioSettings: TimelineAudioSettings(volume: 0.5)
        )
        let nested = TimelineComposition(
            name: "Nested",
            width: 100,
            height: 100,
            frameRate: 24,
            durationFrames: 48,
            layers: [nestedLayer]
        )
        let parentLayer = TimelineLayer(
            name: "Precomp",
            trackIndex: 4,
            source: .precomposition,
            precompositionID: nested.id,
            startFrame: 30,
            durationFrames: 60,
            audioSettings: TimelineAudioSettings(volume: 0.8, fadeInFrames: 15, fadeOutFrames: 15)
        )
        var project = EditorProject.make(name: "Nested Audio")
        var parent = project.compositions[0]
        parent.frameRate = 30
        parent.durationFrames = 120
        parent.layers = [parentLayer]
        project.media = [audioAsset]
        project.compositions = [parent, nested]

        let segment = TimelineAudioScheduler.segments(in: parent, project: project).first
        XCTAssertEqual(segment?.destinationStartFrame, 60)
        XCTAssertEqual(segment?.durationFrames, 30)
        XCTAssertEqual(segment?.sourceStartFrame, 12)
        XCTAssertEqual(segment?.sourceDurationFrames, 24)
        XCTAssertEqual(try XCTUnwrap(segment).volume, 0.4, accuracy: 0.001)
        XCTAssertEqual(segment?.fadeInFrames, 0)
        XCTAssertEqual(segment?.fadeOutFrames, 15)
    }

    func testAudioSchedulerClampsSegmentsToMeasuredSourceDuration() {
        let mediaID = UUID()
        let clip = TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 0,
            sourceStartFrame: 8, durationFrames: 10, sourceDurationFrames: 10)
        let layer = TimelineLayer(name: "Bounded Audio", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [clip], durationFrames: 10)
        let asset = MediaAsset(id: mediaID, originalName: "Audio.m4a", relativePath: "Audio.m4a", kind: .audio)
        var project = EditorProject.make(name: "Bounded Audio")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 10
        composition.layers = [layer]
        project.compositions = [composition]

        let segment = try! XCTUnwrap(TimelineAudioScheduler.segments(in: composition, project: project).first)
        XCTAssertEqual(segment.durationFrames, 2)
        XCTAssertEqual(segment.sourceDurationFrames, 2)
    }

    func testAudioSchedulerOmitsReverseAndHeldClipsUntilTimeStretchSupportExists() {
        let mediaID = UUID()
        let reverse = TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 0,
            sourceStartFrame: 30, durationFrames: 20, playbackRate: 1, isReversed: true)
        let hold = TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 20,
            sourceStartFrame: 12, durationFrames: 20, isHoldFrame: true)
        let layer = TimelineLayer(name: "Video", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, clips: [reverse, hold], durationFrames: 40)
        let asset = MediaAsset(id: mediaID, originalName: "Video.mov", relativePath: "Video.mov", kind: .video)
        var project = EditorProject.make(name: "Audio Schedule")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 40
        composition.layers = [layer]
        project.compositions = [composition]

        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.count, 1)
        XCTAssertTrue(segments[0].isReversed)
        XCTAssertEqual(segments[0].sourceStartFrame, 30)
        XCTAssertFalse(segments.contains { $0.id == hold.id })
    }

    func testAudioSchedulerExcludesHiddenLayersAndNonAudioVisualAssets() {
        let audioID = UUID()
        let imageID = UUID()
        let audioLayer = TimelineLayer(name: "Audio", trackIndex: 1, source: .media, sourceMediaID: audioID, durationFrames: 30)
        let hiddenLayer = TimelineLayer(name: "Hidden", trackIndex: 2, source: .media, sourceMediaID: audioID, durationFrames: 30, isVisible: false)
        let imageLayer = TimelineLayer(name: "Image", trackIndex: 3, source: .media, sourceMediaID: imageID, durationFrames: 30)
        let audioAsset = MediaAsset(id: audioID, originalName: "Audio.m4a", relativePath: "Audio.m4a", kind: .audio)
        let imageAsset = MediaAsset(id: imageID, originalName: "Still.png", relativePath: "Still.png", kind: .image)
        var project = EditorProject.make(name: "Audio Schedule")
        project.media = [audioAsset, imageAsset]
        var composition = project.compositions[0]
        composition.durationFrames = 30
        composition.layers = [audioLayer, hiddenLayer, imageLayer]
        project.compositions = [composition]

        let segments = TimelineAudioScheduler.segments(in: composition, project: project)
        XCTAssertEqual(segments.map(\.layerID), [audioLayer.id])
    }

    func testMutedAudioAndOverlappingFadesAreNormalized() {
        let mediaID = UUID()
        let layer = TimelineLayer(name: "Muted", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, durationFrames: 12,
            audioSettings: TimelineAudioSettings(volume: 9, isMuted: true, fadeInFrames: 10, fadeOutFrames: 10))
        let asset = MediaAsset(id: mediaID, originalName: "Audio.m4a", relativePath: "Audio.m4a", kind: .audio)
        var project = EditorProject.make(name: "Audio Schedule")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 12
        composition.layers = [layer]
        project.compositions = [composition]
        let segment = try! XCTUnwrap(TimelineAudioScheduler.segments(in: composition, project: project).first)
        XCTAssertEqual(segment.volume, 4)
        XCTAssertTrue(segment.isMuted)
        XCTAssertEqual(segment.fadeInFrames, 10)
        XCTAssertEqual(segment.fadeOutFrames, 2)
    }
}


final class TimelineAudioMixSignatureTests: XCTestCase {
    func testNestedCompositionPersistentSoloFiltersNestedAudioTracks() {
        var project = EditorProject.make(name: "Nested Solo")
        let rootID = project.rootCompositionID
        let nestedID = UUID()
        let firstID = UUID()
        let secondID = UUID()
        let first = TimelineLayer(name: "Nested A", trackIndex: 0, source: .media, sourceMediaID: firstID, durationFrames: 60)
        let second = TimelineLayer(name: "Nested B", trackIndex: 1, source: .media, sourceMediaID: secondID, durationFrames: 60, isSolo: true)
        let nested = TimelineComposition(id: nestedID, name: "Nested", width: 100, height: 100, frameRate: 30, durationFrames: 60, layers: [first, second])
        let precomp = TimelineLayer(name: "Precomp", trackIndex: 0, source: .precomposition, precompositionID: nestedID, durationFrames: 60)
        var root = project.compositions.first(where: { $0.id == rootID })!
        root.durationFrames = 60
        root.layers = [precomp]
        project.compositions = [root, nested]
        project.media = [
            MediaAsset(id: firstID, originalName: "a.m4a", relativePath: "a.m4a", kind: .audio),
            MediaAsset(id: secondID, originalName: "b.m4a", relativePath: "b.m4a", kind: .audio)
        ]
        let segments = TimelineAudioScheduler.segments(in: root, project: project)
        XCTAssertEqual(segments.map(\.layerID), [second.id])
    }

    func testAudioSchedulerRespectsTransientSoloAndHiddenLayerSelection() {
        let firstID = UUID()
        let secondID = UUID()
        let firstLayer = TimelineLayer(
            name: "First Audio",
            trackIndex: 0,
            source: .media,
            sourceMediaID: firstID,
            durationFrames: 60
        )
        let secondLayer = TimelineLayer(
            name: "Second Audio",
            trackIndex: 1,
            source: .media,
            sourceMediaID: secondID,
            durationFrames: 60
        )
        let firstAsset = MediaAsset(id: firstID, originalName: "first.m4a", relativePath: "Media/first.m4a", kind: .audio)
        let secondAsset = MediaAsset(id: secondID, originalName: "second.m4a", relativePath: "Media/second.m4a", kind: .audio)
        var project = EditorProject.make(name: "Solo Audio")
        project.media = [firstAsset, secondAsset]
        var composition = project.compositions[0]
        composition.durationFrames = 60
        composition.layers = [firstLayer, secondLayer]
        project.compositions = [composition]

        let soloSegments = TimelineAudioScheduler.segments(
            in: composition,
            project: project,
            soloLayerID: secondLayer.id
        )
        XCTAssertEqual(soloSegments.map(\.layerID), [secondLayer.id])

        var persistedSoloComposition = composition
        persistedSoloComposition.layers[1].isSolo = true
        let persistedSoloSegments = TimelineAudioScheduler.segments(in: persistedSoloComposition, project: project)
        XCTAssertEqual(persistedSoloSegments.map(\.layerID), [secondLayer.id])

        let hiddenSegments = TimelineAudioScheduler.segments(
            in: composition,
            project: project,
            hiddenLayerID: secondLayer.id
        )
        XCTAssertEqual(hiddenSegments.map(\.layerID), [firstLayer.id])
        XCTAssertNotEqual(
            TimelineAudioScheduler.signature(in: composition, project: project),
            TimelineAudioScheduler.signature(in: composition, project: project, soloLayerID: secondLayer.id)
        )
    }

    func testAudioMixSignatureChangesWhenAudioParametersChange() {
        let mediaID = UUID()
        let layer = TimelineLayer(name: "Music", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, durationFrames: 60)
        let asset = MediaAsset(id: mediaID, originalName: "Music.m4a", relativePath: "Music.m4a", kind: .audio)
        var project = EditorProject.make(name: "Audio Signature")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 60
        composition.layers = [layer]
        project.compositions = [composition]
        let original = TimelineAudioScheduler.signature(in: composition, project: project)

        composition.layers[0].audioSettings = TimelineAudioSettings(volume: 0.4, isMuted: true)
        XCTAssertNotEqual(original, TimelineAudioScheduler.signature(in: composition, project: project))
    }

    func testAudioMixSignatureIgnoresVisualOnlyTransformChanges() {
        let mediaID = UUID()
        let layer = TimelineLayer(name: "Music", trackIndex: 0, source: .media,
            sourceMediaID: mediaID, durationFrames: 60)
        let asset = MediaAsset(id: mediaID, originalName: "Music.m4a", relativePath: "Music.m4a", kind: .audio)
        var project = EditorProject.make(name: "Audio Signature")
        project.media = [asset]
        var composition = project.compositions[0]
        composition.durationFrames = 60
        composition.layers = [layer]
        let original = TimelineAudioScheduler.signature(in: composition, project: project)
        composition.layers[0].transform.scaleX = 140
        XCTAssertEqual(original, TimelineAudioScheduler.signature(in: composition, project: project))
    }
}

@MainActor
final class TimelineAudioMixerIntegrationTests: XCTestCase {
    func testMixerBuildsPlayerItemFromProjectAudioMedia() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowAudioMix-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root)
        var project = EditorProject.make(name: "Audio Mix Integration")
        let mediaDirectory = try repository.mediaDirectory(for: project.id)
        let audioURL = mediaDirectory.appendingPathComponent("music.caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: audioURL, settings: format.settings)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            buffer.frameLength = 44_100
            let samples = try XCTUnwrap(buffer.floatChannelData).pointee
            for frame in 0..<44_100 {
                samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / 44_100) * 0.25)
            }
            try file.write(from: buffer)
        }

        let mediaID = UUID()
        project.media = [MediaAsset(
            id: mediaID,
            originalName: "music.caf",
            relativePath: "Media/music.caf",
            kind: .audio
        )]
        var composition = try XCTUnwrap(project.compositions.first)
        composition.durationFrames = 45
        composition.layers = [
            TimelineLayer(name: "Music A", trackIndex: 0, source: .media,
                sourceMediaID: mediaID, startFrame: 0, durationFrames: 30,
                audioSettings: TimelineAudioSettings(effects: [
                    AudioEffectPackage(kind: .reverb, parameters: ["preset": 3, "wetDryMix": 55])
                ])),
            TimelineLayer(name: "Music B", trackIndex: 1, source: .media,
                sourceMediaID: mediaID, startFrame: 15, durationFrames: 30)
        ]
        project.compositions = [composition]

        let item = try await TimelineAudioMixer().makePlayerItem(
            project: project,
            composition: composition,
            repository: repository
        )
        let playerItem = try XCTUnwrap(item)
        let audioInputCount = playerItem.audioMix?.inputParameters.count
        let playerDuration = try await playerItem.asset.load(.duration)
        let audioTracks = try await playerItem.asset.loadTracks(withMediaType: .audio)
        let compositionTracks = audioTracks.compactMap { $0 as? AVCompositionTrack }
        let segmentDurations = compositionTracks.flatMap(\.segments).map {
            $0.timeMapping.target.duration.seconds
        }
        XCTAssertEqual(audioInputCount, 2)
        XCTAssertEqual(compositionTracks.count, 2)
        XCTAssertTrue(compositionTracks.allSatisfy { !$0.segments.isEmpty })
        XCTAssertTrue(segmentDurations.contains { abs($0 - 1) < 0.05 })
        XCTAssertGreaterThan(playerDuration.seconds, 1.4)
    }
}



@MainActor
final class CompositionExportTests: XCTestCase {
    func testCompositionExportMuxesTimelineAudioIntoMP4() async throws {
        var project = EditorProject.make(name: "Audio Export Test")
        var composition = try XCTUnwrap(project.compositions.first)
        composition.width = 64
        composition.height = 64
        composition.frameRate = 2
        composition.durationFrames = 4

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowAudioExport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root.appendingPathComponent("Projects", isDirectory: true))
        let mediaDirectory = try repository.mediaDirectory(for: project.id)
        let audioURL = mediaDirectory.appendingPathComponent("music.caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let audioFile = try AVAudioFile(forWriting: audioURL, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200))
        buffer.frameLength = 88_200
        let samples = try XCTUnwrap(buffer.floatChannelData).pointee
        for frame in 0..<88_200 {
            samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / 44_100) * 0.2)
        }
        try audioFile.write(from: buffer)

        let mediaID = UUID()
        project.media = [MediaAsset(
            id: mediaID,
            originalName: "music.caf",
            relativePath: "Media/music.caf",
            kind: .audio
        )]
        composition.layers = [
            TimelineLayer(name: "Music", trackIndex: 0, source: .media,
                sourceMediaID: mediaID, startFrame: 0, durationFrames: 4,
                audioSettings: TimelineAudioSettings(effects: [
                    AudioEffectPackage(kind: .reverb, parameters: ["preset": 3, "wetDryMix": 55])
                ]))
        ]
        project.compositions = [composition]

        let outputURL = root.appendingPathComponent("audio-composition.mp4")
        let service = CompositionExportService()
        let result = try await service.export(
            project: project,
            compositionID: composition.id,
            repository: repository,
            outputURL: outputURL,
            settings: CompositionExportSettings(width: 128, height: 128, frameRate: 2, averageBitRate: 300_000)
        )
        let exportedAsset = AVURLAsset(url: result)
        let audioTracks = try await exportedAsset.loadTracks(withMediaType: .audio)
        let videoTracks = try await exportedAsset.loadTracks(withMediaType: .video)
        XCTAssertEqual(audioTracks.count, 1)
        let audioTrack = try XCTUnwrap(audioTracks.first)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let audioRange = try await audioTrack.load(.timeRange)
        let videoRange = try await videoTrack.load(.timeRange)
        XCTAssertEqual(audioRange.start.seconds, videoRange.start.seconds, accuracy: 0.05)
        XCTAssertEqual(audioRange.duration.seconds, videoRange.duration.seconds, accuracy: 0.1)

        let reader = try AVAssetReader(asset: exportedAsset)
        let audioOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        XCTAssertTrue(reader.canAdd(audioOutput))
        reader.add(audioOutput)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Audio reader failed.")
        var audioSampleRanges: [CMTimeRange] = []
        while let sample = audioOutput.copyNextSampleBuffer() {
            let start = CMSampleBufferGetPresentationTimeStamp(sample)
            let duration = CMSampleBufferGetDuration(sample)
            if start.isNumeric, duration.isNumeric, CMTimeCompare(duration, .zero) > 0 {
                audioSampleRanges.append(CMTimeRange(start: start, duration: duration))
            }
        }
        XCTAssertFalse(audioSampleRanges.isEmpty)
        XCTAssertLessThanOrEqual(audioSampleRanges.first?.start.seconds ?? .infinity, 0.05)
        let midpoint = CMTime(seconds: 1, preferredTimescale: 600)
        XCTAssertTrue(audioSampleRanges.contains { CMTimeRangeContainsTime($0, time: midpoint) })
        XCTAssertGreaterThanOrEqual(audioSampleRanges.last.map(CMTimeRangeGetEnd)?.seconds ?? 0, 1.9)
        let exportedDuration = try await exportedAsset.load(.duration)
        XCTAssertGreaterThan(exportedDuration.seconds, 1.5)
    }

    func testCompositionExportWritesH264MP4() async throws {
        var project = EditorProject.make(name: "Export Test")
        var composition = try XCTUnwrap(project.compositions.first)
        composition.width = 64
        composition.height = 64
        composition.frameRate = 2
        composition.durationFrames = 4
        composition.layers = []
        project.compositions = [composition]

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowExportTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let outputURL = root.appendingPathComponent("composition.mp4")
        let repository = ProjectRepository(rootDirectory: root.appendingPathComponent("Projects", isDirectory: true))
        let service = CompositionExportService()
        let settings = CompositionExportSettings(width: 128, height: 128, frameRate: 2, averageBitRate: 300_000)

        let result = try await service.export(
            project: project,
            compositionID: composition.id,
            repository: repository,
            outputURL: outputURL,
            settings: settings
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: result.path))
        XCTAssertGreaterThan((try FileManager.default.attributesOfItem(atPath: result.path)[.size] as? NSNumber)?.intValue ?? 0, 0)
        let asset = AVURLAsset(url: result)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let naturalSize = try await videoTrack.load(.naturalSize)
        let assetDuration = try await asset.load(.duration)
        XCTAssertEqual(naturalSize.width, 128, accuracy: 1)
        XCTAssertEqual(naturalSize.height, 128, accuracy: 1)
        XCTAssertEqual(CMTimeGetSeconds(assetDuration), 2, accuracy: 0.2)
    }

    func testEncodedMP4PreservesAsymmetricFrameOrientation() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowOrientation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let source = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.red.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            context.setFillColor(UIColor.green.cgColor)
            context.fill(CGRect(x: 32, y: 0, width: 32, height: 32))
            context.setFillColor(UIColor.blue.cgColor)
            context.fill(CGRect(x: 0, y: 32, width: 32, height: 32))
            context.setFillColor(UIColor.yellow.cgColor)
            context.fill(CGRect(x: 32, y: 32, width: 32, height: 32))
        }
        let cgImage = try XCTUnwrap(source.cgImage)
        let outputURL = root.appendingPathComponent("orientation.mp4")
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 64,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
        )
        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        XCTAssertTrue(writer.startWriting(), writer.error?.localizedDescription ?? "Writer failed to start.")
        writer.startSession(atSourceTime: .zero)
        var optionalBuffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, try XCTUnwrap(adaptor.pixelBufferPool), &optionalBuffer), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(optionalBuffer)
        try CompositionPixelBufferConverter.draw(cgImage, into: pixelBuffer)
        XCTAssertTrue(adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: 0, timescale: 1)), writer.error?.localizedDescription ?? "Frame append failed.")
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "MP4 writer failed.")

        let asset = AVURLAsset(url: outputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Reader failed to start.")
        let sample = try XCTUnwrap(output.copyNextSampleBuffer())
        let decoded = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
        XCTAssertEqual(CVPixelBufferLockBaseAddress(decoded, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(decoded, .readOnly) }
        let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(decoded)).assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(decoded)
        func pixel(_ x: Int, _ y: Int) -> (red: Int, green: Int, blue: Int) {
            let offset = y * rowBytes + x * 4
            return (Int(bytes[offset + 2]), Int(bytes[offset + 1]), Int(bytes[offset]))
        }
        let topLeft = pixel(16, 16)
        let topRight = pixel(48, 16)
        let bottomLeft = pixel(16, 48)
        let bottomRight = pixel(48, 48)
        XCTAssertGreaterThan(topLeft.red, topLeft.green * 2)
        XCTAssertGreaterThan(topLeft.red, topLeft.blue * 2)
        XCTAssertGreaterThan(topRight.green, topRight.red * 2)
        XCTAssertGreaterThan(topRight.green, topRight.blue * 2)
        XCTAssertGreaterThan(bottomLeft.blue, bottomLeft.red * 2)
        XCTAssertGreaterThan(bottomLeft.blue, bottomLeft.green * 2)
        XCTAssertGreaterThan(bottomRight.red, bottomRight.blue * 2)
        XCTAssertGreaterThan(bottomRight.green, bottomRight.blue * 2)
    }

    func testRecommendedExportSettingsUseEvenDimensionsAndResolutionBitrate() {
        var composition = EditorProject.make(name: "Settings").compositions[0]
        composition.width = 1921
        composition.height = 1081
        let settings = CompositionExportSettings.recommended(for: composition)

        XCTAssertEqual(settings.width, 1920)
        XCTAssertEqual(settings.height, 1080)
        XCTAssertEqual(settings.averageBitRate, 12_000_000)
        XCTAssertTrue(settings.isValid)
    }

    func testCompositionLayerTransformGoldenImages() throws {
        let compositor = TimelineFrameCompositor()
        let canvas = CGSize(width: 100, height: 100)
        let composition = TimelineComposition(name: "Transform Golden", width: 100, height: 100, frameRate: 30, durationFrames: 1)
        let source = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: CGRect(x: 0, y: 0, width: 20, height: 10))
        let cases: [(String, TimelineTransform, CGPoint, CGSize)] = [
            ("center", TimelineTransform(), CGPoint(x: 50, y: 50), CGSize(width: 20, height: 10)),
            ("off-center-anchor", TimelineTransform(anchorX: 0.25, anchorY: 0.75), CGPoint(x: 25, y: 75), CGSize(width: 20, height: 10)),
            ("rotation-0", TimelineTransform(rotation: 0), CGPoint(x: 50, y: 50), CGSize(width: 20, height: 10)),
            ("rotation-90", TimelineTransform(rotation: 90), CGPoint(x: 50, y: 50), CGSize(width: 10, height: 20)),
            ("rotation-180", TimelineTransform(rotation: 180), CGPoint(x: 50, y: 50), CGSize(width: 20, height: 10)),
            ("rotation-270", TimelineTransform(rotation: 270), CGPoint(x: 50, y: 50), CGSize(width: 10, height: 20)),
            ("non-uniform", TimelineTransform(scaleX: 200, scaleY: 50), CGPoint(x: 50, y: 50), CGSize(width: 40, height: 5)),
            ("combined", TimelineTransform(anchorX: 0.25, anchorY: 0.75, positionX: 8, positionY: -6, scaleX: 150, scaleY: 50, rotation: 90), CGPoint(x: 33, y: 69), CGSize(width: 5, height: 30))
        ]
        let ciContext = CIContext(options: [.cacheIntermediates: false])
        for (name, transform, center, size) in cases {
            let layer = TimelineLayer(name: name, trackIndex: 0, source: .shape,
                shape: TimelineShape(kind: .rectangle, width: 20, height: 10), transform: transform, durationFrames: 1)
            let image = try XCTUnwrap(compositor.makeCompositionLayerImage(source, for: layer, composition: composition,
                frame: 0, renderScale: 1, outputBounds: CGRect(origin: .zero, size: canvas)), name)
            let cg = try XCTUnwrap(ciContext.createCGImage(image, from: CGRect(origin: .zero, size: canvas)), name)
            let data = try XCTUnwrap(cg.dataProvider?.data, name) as Data
            let bytes = CFDataGetBytePtr(data as CFData)!
            let bpp = cg.bitsPerPixel / 8
            var minX = cg.width, minY = cg.height, maxX = -1, maxY = -1
            var sx = 0.0, sy = 0.0, count = 0.0
            for y in 0..<cg.height { for x in 0..<cg.width {
                if bytes[y * cg.bytesPerRow + x * bpp + 3] > 200 {
                    minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
                    sx += Double(x); sy += Double(y); count += 1
                }
            }}
            XCTAssertGreaterThan(count, 0, name)
            XCTAssertEqual(sx / count + 0.5, Double(center.x), accuracy: 1.5, name)
            XCTAssertEqual(Double(cg.height) - (sy / count + 0.5), Double(center.y), accuracy: 1.5, name)
            XCTAssertEqual(Double(maxX - minX + 1), Double(size.width), accuracy: 2, name)
            XCTAssertEqual(Double(maxY - minY + 1), Double(size.height), accuracy: 2, name)
        }
    }
}


final class TimelineInteractionRegressionTests: XCTestCase {
    func testTimelineDurationIncludesLatestLayerAndClipEnd() {
        let early = TimelineLayer(name: "Early", trackIndex: 0, source: .shape,
            startFrame: 10, durationFrames: 20)
        let lateClip = TimelineClip(mediaID: UUID(), trackIndex: 1,
            startFrame: 90, sourceStartFrame: 0, durationFrames: 80, playbackRate: 1)
        let late = TimelineLayer(name: "Late", trackIndex: 1, source: .media,
            clips: [lateClip], startFrame: 90, durationFrames: 20)
        let composition = TimelineComposition(name: "Duration", width: 100, height: 100,
            frameRate: 30, durationFrames: 60, layers: [early, late])
        XCTAssertEqual(late.endFrame, 170)
        XCTAssertEqual(TimelineEngine.timelineDurationFrames(for: composition), 170)
        XCTAssertEqual(TimelineEngine.timelineDurationFrames(for: composition, minimumFrames: 240), 240)
    }

    func testLayerReorderingUpdatesRenderTrackIndicesAndClipIndices() {
        let bottom = TimelineLayer(name: "Bottom", trackIndex: 0, source: .shape)
        let middleClip = TimelineClip(mediaID: UUID(), trackIndex: 1, durationFrames: 20)
        let middle = TimelineLayer(name: "Middle", trackIndex: 1, source: .media, clips: [middleClip])
        let top = TimelineLayer(name: "Top", trackIndex: 2, source: .shape)
        let reordered = TimelineEngine.reorderLayers(
            [bottom, middle, top],
            displayOrder: [top.id, middle.id, bottom.id],
            movingLayerID: bottom.id,
            toIndex: 0
        )
        XCTAssertEqual(reordered.sorted { $0.trackIndex > $1.trackIndex }.map(\.id), [bottom.id, top.id, middle.id])
        let movedMiddle = try! XCTUnwrap(reordered.first { $0.id == middle.id })
        XCTAssertEqual(movedMiddle.clips.first?.trackIndex, movedMiddle.trackIndex)
        XCTAssertEqual(Set(reordered.map(\.trackIndex)), Set([0, 1, 2]))
    }

    func testLayerColumnRangeSelectionSupportsBothDirectionsAndAdditiveSelection() {
        let ids = (0..<5).map { _ in UUID() }
        let existing: Set<UUID> = [ids[4]]
        XCTAssertEqual(
            TimelineLayerSelection.rangeSelection(layerIDs: ids, anchorIndex: 1, targetIndex: 3, adding: existing),
            Set([ids[1], ids[2], ids[3], ids[4]])
        )
        XCTAssertEqual(
            TimelineLayerSelection.rangeSelection(layerIDs: ids, anchorIndex: 3, targetIndex: 1),
            Set([ids[1], ids[2], ids[3]])
        )
    }

    func testTimelineClipMoveClampsBeforeZero() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 12, durationFrames: 20)
        XCTAssertEqual(TimelineEngine.move(clip, to: -30).startFrame, 0)
    }

    func testTimelineClipMovePreservesDurationAndTrack() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 4, startFrame: 12, durationFrames: 20)
        let moved = TimelineEngine.move(clip, to: 90)
        XCTAssertEqual(moved.startFrame, 90)
        XCTAssertEqual(moved.endFrame, 110)
        XCTAssertEqual(moved.durationFrames, clip.durationFrames)
        XCTAssertEqual(moved.trackIndex, clip.trackIndex)
    }

    func testMarkerCenterAlignsWithRulerTimeCoordinate() {
        let layout = TimelineCoordinateSpace(laneWidth: 320, pointsPerSecond: 24, playheadTime: 2.5)
        let frame = 75
        let markerLeft = layout.centeredX(forFrame: frame, frameRate: 30, itemWidth: 16)
        let markerCenter = markerLeft + 8
        let rulerTick = layout.x(forSeconds: Double(frame) / 30)
        XCTAssertEqual(markerCenter, rulerTick, accuracy: 0.001)
    }

    func testTimelineSnappingUsesNearestFrameBoundaryWithinTolerance() {
        XCTAssertEqual(TimelineEngine.snappedFrame(98, candidates: [40, 100, 160], tolerance: 3), 100)
        XCTAssertEqual(TimelineEngine.snappedFrame(96, candidates: [40, 100, 160], tolerance: 3), 96)
        XCTAssertEqual(TimelineEngine.snappedFrame(-4, candidates: [0], tolerance: 3), 0)
    }

    func testTimelineProjectHistoryRestoresSplitSnapshotsWithUndoAndRedo() throws {
        let original = EditorProject.make(name: "Before Split")
        var edited = original
        edited.name = "After Split"
        var history = TimelineProjectHistory()
        history.record(original)

        let undone = try XCTUnwrap(history.undo(current: edited))
        XCTAssertEqual(undone, original)
        XCTAssertTrue(history.canRedo)
        let redone = try XCTUnwrap(history.redo(current: undone))
        XCTAssertEqual(redone, edited)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }

    func testSplitClipCreatesRightSegmentOnLayerImmediatelyAboveSource() throws {
        let mediaID = UUID()
        let originalClip = TimelineClip(mediaID: mediaID, trackIndex: 2, startFrame: 10,
            sourceStartFrame: 5, durationFrames: 100, playbackRate: 1)
        let otherClip = TimelineClip(mediaID: mediaID, trackIndex: 2, startFrame: 140, durationFrames: 20)
        let source = TimelineLayer(name: "Source", trackIndex: 2, source: .media,
            sourceMediaID: mediaID, clips: [originalClip, otherClip],
            transform: TimelineTransform(positionX: 12, positionY: -4, scaleX: 125),
            startFrame: 10, durationFrames: 150)
        let top = TimelineLayer(name: "Top", trackIndex: 3, source: .shape, durationFrames: 200)
        let bottom = TimelineLayer(name: "Bottom", trackIndex: 0, source: .shape, durationFrames: 200)
        var composition = TimelineComposition(name: "Split", width: 100, height: 100,
            frameRate: 30, durationFrames: 200, layers: [bottom, source, top])

        let splitLayerID = try XCTUnwrap(TimelineEngine.splitClipIntoNewLayer(
            originalClip.id, at: 50, in: &composition
        ))
        let leftLayer = try XCTUnwrap(composition.layers.first(where: { $0.id == source.id }))
        let rightLayer = try XCTUnwrap(composition.layers.first(where: { $0.id == splitLayerID }))
        let shiftedTop = try XCTUnwrap(composition.layers.first(where: { $0.id == top.id }))

        XCTAssertEqual(leftLayer.clips.map(\.id), [originalClip.id, otherClip.id])
        XCTAssertEqual(leftLayer.clips.first?.durationFrames, 40)
        XCTAssertEqual(rightLayer.trackIndex, source.trackIndex + 1)
        XCTAssertEqual(rightLayer.clips.count, 1)
        XCTAssertEqual(rightLayer.sourceMediaID, splitLayerID)
        XCTAssertEqual(rightLayer.clips.first?.mediaID, splitLayerID)
        XCTAssertEqual(rightLayer.clips.first?.startFrame, 50)
        XCTAssertEqual(rightLayer.clips.first?.sourceStartFrame, 45)
        XCTAssertEqual(rightLayer.clips.first?.durationFrames, 60)
        XCTAssertEqual(rightLayer.transform, source.transform)
        XCTAssertEqual(shiftedTop.trackIndex, top.trackIndex + 1)
        XCTAssertTrue(shiftedTop.clips.isEmpty)
    }

    func testTimelineTrimOperationsKeepAtLeastOneFrameAndRespectSourceBounds() {
        let clip = TimelineClip(mediaID: UUID(), trackIndex: 0, startFrame: 10,
            sourceStartFrame: 4, durationFrames: 20, sourceDurationFrames: 24)
        XCTAssertNil(TimelineEngine.trimEnd(clip, to: clip.startFrame))
        XCTAssertEqual(TimelineEngine.trimEnd(clip, to: 100)?.durationFrames, 20)
        let leading = TimelineEngine.trimStart(clip, to: 15)
        XCTAssertEqual(leading?.startFrame, 15)
        XCTAssertEqual(leading?.sourceStartFrame, 9)
        XCTAssertEqual(leading?.durationFrames, 15)
        XCTAssertNil(TimelineEngine.trimStart(clip, to: clip.endFrame))
    }

    func testPreviewFrameFreshnessAllowsBoundedLateFrames() {
        XCTAssertTrue(TimelineEngine.isPreviewFrameFresh(renderedFrame: 56, playheadFrame: 60, frameRate: 60))
        XCTAssertFalse(TimelineEngine.isPreviewFrameFresh(renderedFrame: 55, playheadFrame: 60, frameRate: 60))
        XCTAssertTrue(TimelineEngine.isPreviewFrameFresh(renderedFrame: 58, playheadFrame: 60, frameRate: 30))
        XCTAssertFalse(TimelineEngine.isPreviewFrameFresh(renderedFrame: 61, playheadFrame: 60, frameRate: 60))
    }
}


@MainActor
final class PlaybackCacheCoverageRegressionTests: XCTestCase {
    func testMemoryOnlyCompositionFramesAppearInMemoryCoverage() async {
        let cache = PreviewFrameCache()
        let projectID = UUID()
        let compositionID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        await cache.cachePrecompositionFrame(
            image,
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frame: 12,
            cacheVariant: "playback-memory",
            persistToDisk: false
        )
        let ranges = await cache.cacheCoverage(
            projectID: projectID,
            compositionID: compositionID,
            revision: 1,
            frameCount: 30,
            cacheVariant: "playback-memory",
            includeDisk: false
        )
        XCTAssertEqual(ranges.first?.startFrame, 12)
        XCTAssertEqual(ranges.first?.endFrame, 13)
        XCTAssertEqual(ranges.first?.level, .memory)
        cache.close(projectID: projectID)
    }
}

private struct RenderQueueSnapshotFixture: Encodable {
    let jobs: [RenderQueueJob]
    let isPaused: Bool
}

@MainActor
final class RenderQueuePersistenceTests: XCTestCase {
    func testRenderQueuePersistsJobsAndPausedState() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowRenderQueue-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let queueURL = root.appendingPathComponent("render-queue.json")
        let outputDirectory = root.appendingPathComponent("renders", isDirectory: true)
        let repository = ProjectRepository(rootDirectory: root.appendingPathComponent("projects", isDirectory: true))
        let project = EditorProject.make(name: "Queued Project")
        let composition = try XCTUnwrap(project.compositions.first)
        let settings = CompositionExportSettings.recommended(for: composition)

        let queue = RenderQueueService(
            repository: repository,
            queueFileURL: queueURL,
            outputDirectory: outputDirectory,
            automaticallyStarts: false
        )
        let jobID = try queue.enqueue(project: project, compositionID: composition.id, settings: settings)
        queue.pauseAfterCurrentRender()

        let restored = RenderQueueService(
            repository: repository,
            queueFileURL: queueURL,
            outputDirectory: outputDirectory,
            automaticallyStarts: false
        )
        XCTAssertEqual(restored.jobs.map(\.id), [jobID])
        XCTAssertEqual(restored.jobs.first?.state, .queued)
        XCTAssertTrue(restored.isPaused)
        XCTAssertEqual(restored.jobs.first?.project.name, "Queued Project")
    }

    func testRenderQueueReordersAndCancelsQueuedJobs() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowRenderQueueActions-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = EditorProject.make(name: "Queue Actions")
        let composition = try XCTUnwrap(project.compositions.first)
        let queue = RenderQueueService(
            queueFileURL: root.appendingPathComponent("queue.json"),
            outputDirectory: root.appendingPathComponent("renders", isDirectory: true),
            automaticallyStarts: false
        )
        let firstID = try queue.enqueue(project: project, compositionID: composition.id, settings: .recommended(for: composition))
        let secondID = try queue.enqueue(project: project, compositionID: composition.id, settings: .recommended(for: composition))
        queue.move(secondID, to: 0)
        XCTAssertEqual(queue.jobs.map(\.id), [secondID, firstID])
        queue.cancel(secondID)
        XCTAssertEqual(queue.jobs.first?.state, .cancelled)
        XCTAssertEqual(queue.jobs.last?.state, .queued)
    }

    func testCorruptRenderQueueIsQuarantinedInsteadOfSilentlyDiscarded() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowRenderQueueCorrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let queueURL = root.appendingPathComponent("render-queue.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("invalid queue data".utf8).write(to: queueURL)

        let restored = RenderQueueService(
            queueFileURL: queueURL,
            outputDirectory: root.appendingPathComponent("renders", isDirectory: true),
            automaticallyStarts: false
        )
        XCTAssertTrue(restored.jobs.isEmpty)
        XCTAssertNotNil(restored.persistenceError)
        XCTAssertTrue(FileManager.default.fileExists(atPath: queueURL.appendingPathExtension("corrupt").path))
    }

    func testInterruptedRenderIsRequeuedAndPartialOutputRemoved() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowRenderRecovery-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let queueURL = root.appendingPathComponent("render-queue.json")
        let outputURL = root.appendingPathComponent("partial.mp4")
        try Data([1, 2, 3]).write(to: outputURL)
        let project = EditorProject.make(name: "Interrupted")
        let composition = try XCTUnwrap(project.compositions.first)
        let job = RenderQueueJob(
            id: UUID(),
            name: project.name,
            project: project,
            compositionID: composition.id,
            settings: .recommended(for: composition),
            outputURL: outputURL,
            createdAt: Date(),
            state: .rendering,
            progress: 0.6,
            errorMessage: nil,
            startedAt: Date(),
            finishedAt: nil
        )
        let fixture = RenderQueueSnapshotFixture(jobs: [job], isPaused: false)
        try JSONEncoder().encode(fixture).write(to: queueURL)

        let restored = RenderQueueService(
            queueFileURL: queueURL,
            outputDirectory: root.appendingPathComponent("renders", isDirectory: true),
            automaticallyStarts: false
        )
        XCTAssertEqual(restored.jobs.first?.state, .queued)
        XCTAssertEqual(restored.jobs.first?.progress, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path))
    }

    func testTimeRemapClampsBelowZeroAndAboveSourceDuration() {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 0,
            sourceStartFrame: 10,
            durationFrames: 10,
            sourceDurationFrames: 30
        )
        let layer = TimelineLayer(
            name: "Bounded Remap",
            trackIndex: 0,
            source: .media,
            sourceMediaID: mediaID,
            clips: [clip],
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [-12]),
                TimelineKeyframe(frame: 9, property: "timeRemap", values: [120])
            ],
            timeRemapInterpolation: .frameBlend,
            durationFrames: 10
        )

        let first = TimelineFrameScheduler.sourceFrameSample(for: layer, at: 0)
        XCTAssertEqual(first?.lowerFrame, 0)
        XCTAssertEqual(first?.upperFrame, 1)
        XCTAssertEqual(first?.blendFraction ?? -1, 0, accuracy: 0.0001)

        let last = TimelineFrameScheduler.sourceFrameSample(for: layer, at: 9)
        XCTAssertEqual(last?.lowerFrame, 29)
        XCTAssertEqual(last?.upperFrame, 29)
        XCTAssertEqual(last?.blendFraction ?? -1, 0, accuracy: 0.0001)
    }

    func testSplitRebasesEveryLayerLocalAnimationTrack() throws {
        let mediaID = UUID()
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 10,
            sourceStartFrame: 0,
            durationFrames: 20,
            sourceDurationFrames: 100
        )
        let transformKeys = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0]),
            TimelineKeyframe(frame: 10, property: "opacity", values: [100]),
            TimelineKeyframe(frame: 20, property: "opacity", values: [200])
        ]
        let remapKeys = [
            TimelineKeyframe(frame: 0, property: "timeRemap", values: [10]),
            TimelineKeyframe(frame: 10, property: "timeRemap", values: [20]),
            TimelineKeyframe(frame: 20, property: "timeRemap", values: [30])
        ]
        let trimKeys = [
            TimelineKeyframe(frame: 0, property: "trimStart", values: [0]),
            TimelineKeyframe(frame: 10, property: "trimStart", values: [50]),
            TimelineKeyframe(frame: 20, property: "trimStart", values: [100])
        ]
        let shape = TimelineShape(
            kind: .path,
            points: [[0, 0], [1, 1]],
            operators: [TimelineShapeOperator(keyframes: trimKeys)]
        )
        let animator = TimelineTextAnimator(name: "Reveal", keyframes: trimKeys)
        let packageEffect = TimelinePackageEffect(
            packageID: "test.effect",
            packageVersion: "1",
            keyframes: trimKeys
        )
        let audio = TimelineAudioSettings(
            volumeKeyframes: [
                TimelineKeyframe(frame: 0, property: "audioVolume", values: [1]),
                TimelineKeyframe(frame: 10, property: "audioVolume", values: [0.5]),
                TimelineKeyframe(frame: 20, property: "audioVolume", values: [0.25])
            ]
        )
        let source = TimelineLayer(
            name: "Animated Source",
            trackIndex: 0,
            source: .media,
            sourceMediaID: mediaID,
            shape: shape,
            clips: [clip],
            keyframes: transformKeys,
            timeRemapKeyframes: remapKeys,
            textAnimators: [animator],
            startFrame: 10,
            durationFrames: 20,
            packageEffects: [packageEffect],
            audioSettings: audio
        )
        var composition = TimelineComposition(
            name: "Split",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 60,
            layers: [source]
        )

        let splitID = try XCTUnwrap(TimelineEngine.splitClipIntoNewLayer(clip.id, at: 20, in: &composition))
        let right = try XCTUnwrap(composition.layers.first(where: { $0.id == splitID }))
        XCTAssertEqual(right.keyframes.map(\.frame), [0, 10])
        XCTAssertEqual(TimelineGraphEngine.evaluate(keyframes: right.keyframes, property: "opacity", at: 0, fallback: [0]).first, 100)
        XCTAssertEqual(right.timeRemapKeyframes?.map(\.frame), [0, 10])
        XCTAssertEqual(right.timeRemapKeyframes?.first?.values.first, 20)
        XCTAssertEqual(right.textAnimators?.first?.keyframes?.map(\.frame), [0, 10])
        XCTAssertEqual(right.shape?.operators?.first?.keyframes?.map(\.frame), [0, 10])
        XCTAssertEqual(right.packageEffects?.first?.keyframes?.map(\.frame), [0, 10])
        XCTAssertEqual(right.audioSettings?.volumeKeyframes?.map(\.frame), [0, 10])
    }

    func testPrecomposeKeepsLayerLocalKeyframeTimeOrigins() throws {
        let first = TimelineLayer(
            name: "First",
            trackIndex: 0,
            source: .shape,
            keyframes: [
                TimelineKeyframe(frame: 0, property: "opacity", values: [0]),
                TimelineKeyframe(frame: 10, property: "opacity", values: [100])
            ],
            startFrame: 40,
            durationFrames: 30
        )
        let second = TimelineLayer(
            name: "Second",
            trackIndex: 1,
            source: .shape,
            timeRemapKeyframes: [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [4]),
                TimelineKeyframe(frame: 12, property: "timeRemap", values: [18])
            ],
            startFrame: 50,
            durationFrames: 20
        )
        var parent = TimelineComposition(
            name: "Parent",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 120,
            layers: [first, second]
        )
        let nested = try XCTUnwrap(TimelineGraphEngine.precompose(
            parent: &parent,
            selectedLayerIDs: [first.id, second.id],
            name: "Nested"
        ))
        let rebasedFirst = try XCTUnwrap(nested.layers.first(where: { $0.id == first.id }))
        let rebasedSecond = try XCTUnwrap(nested.layers.first(where: { $0.id == second.id }))
        XCTAssertEqual(rebasedFirst.startFrame, 0)
        XCTAssertEqual(rebasedFirst.keyframes.map(\.frame), [0, 10])
        XCTAssertEqual(rebasedSecond.startFrame, 10)
        XCTAssertEqual(rebasedSecond.timeRemapKeyframes?.map(\.frame), [0, 12])
    }

    func testAdaptiveAudioAutomationSamplingTracksBezierCurvature() {
        let keyframes = [
            TimelineKeyframe(
                frame: 0,
                property: "audioVolume",
                values: [0],
                easeOutSpeed: [0],
                easeOutInfluence: [0.45]
            ),
            TimelineKeyframe(
                frame: 60,
                property: "audioVolume",
                values: [1],
                easeInSpeed: [0],
                easeInInfluence: [0.45]
            )
        ]
        let frames = TimelineGraphEngine.adaptiveSampleFrames(
            between: [0, 60],
            maximumInterval: 6,
            tolerance: 0.001,
            valueAt: { frame in
                TimelineGraphEngine.evaluate(
                    keyframes: keyframes,
                    property: "audioVolume",
                    at: frame,
                    fallback: [0]
                ).first ?? 0
            }
        )
        XCTAssertGreaterThan(frames.count, 2)
        XCTAssertEqual(frames.first, 0)
        XCTAssertEqual(frames.last, 60)
        XCTAssertLessThanOrEqual(zip(frames, frames.dropFirst()).map { $1 - $0 }.max() ?? 0, 6)
    }


    func testAdvancedEasingPresetsEvaluateAndPersist() throws {
        let start = TimelineKeyframe(
            frame: 0,
            property: "opacity",
            values: [0],
            easingPreset: .elastic
        )
        let end = TimelineKeyframe(frame: 20, property: "opacity", values: [100])
        let value = TimelineGraphEngine.evaluate(
            keyframes: [start, end],
            property: "opacity",
            at: 10,
            fallback: [0]
        ).first
        XCTAssertNotNil(value)
        XCTAssertGreaterThan(value ?? 0, 0)

        let decoded = try JSONDecoder().decode(
            TimelineKeyframe.self,
            from: JSONEncoder().encode(start)
        )
        XCTAssertEqual(decoded.easingPreset, .elastic)
    }

    func testRovingPositionKeyframesRedistributeBySpatialDistance() {
        let keys = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 40, property: "position", values: [10, 0], isRoving: true),
            TimelineKeyframe(frame: 100, property: "position", values: [10, 40])
        ]
        let updated = TimelineGraphEngine.reflowRovingKeyframes(keys, property: "position")
        XCTAssertEqual(updated.map(\.frame), [0, 20, 100])
        XCTAssertNil(updated.first?.isRoving)
        XCTAssertNil(updated.last?.isRoving)
    }


    func testSpatialBezierModesGenerateEditableTangentsAndCurve() throws {
        let keys = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 30, property: "position", values: [100, 0]),
            TimelineKeyframe(frame: 90, property: "position", values: [100, 100])
        ]
        let curved = TimelineGraphEngine.applySpatialBezierMode(.auto, to: keys)
        let middle = try XCTUnwrap(curved.first(where: { $0.frame == 30 }))
        XCTAssertEqual(middle.spatialBezierMode, .auto)
        XCTAssertNotNil(middle.spatialInTangent)
        XCTAssertNotNil(middle.spatialOutTangent)

        let midpoint = TimelineGraphEngine.evaluate(
            keyframes: curved,
            property: "position",
            at: 60,
            fallback: [0, 0]
        )
        XCTAssertEqual(midpoint.count, 2)
        XCTAssertGreaterThan(midpoint[0], 100)
        XCTAssertGreaterThan(midpoint[1], 0)

        let decoded = try JSONDecoder().decode(
            TimelineKeyframe.self,
            from: JSONEncoder().encode(middle)
        )
        XCTAssertEqual(decoded.spatialInTangent, middle.spatialInTangent)
        XCTAssertEqual(decoded.spatialOutTangent, middle.spatialOutTangent)
    }


    func testMidSegmentSplitPreservesBezierValuesAfterTimeRebase() {
        let original = [
            TimelineKeyframe(
                frame: 0,
                property: "opacity",
                values: [0],
                easeOutSpeed: [2.4],
                easeOutInfluence: [0.42]
            ),
            TimelineKeyframe(
                frame: 30,
                property: "opacity",
                values: [100],
                easeInSpeed: [-0.8],
                easeInInfluence: [0.28]
            )
        ]
        let rebased = TimelineGraphEngine.rebasedKeyframes(original, after: 11)

        for frame in 0...19 {
            let originalValue = TimelineGraphEngine.evaluate(
                keyframes: original,
                property: "opacity",
                at: frame + 11,
                fallback: [0]
            ).first ?? 0
            let rebasedValue = TimelineGraphEngine.evaluate(
                keyframes: rebased,
                property: "opacity",
                at: frame,
                fallback: [0]
            ).first ?? 0
            XCTAssertEqual(rebasedValue, originalValue, accuracy: 0.0001)
        }
    }


    func testTextRangeSelectorWrapsPercentagesAndClampsCharacters() {
        let fullRange = TimelineTextRangeSelector(start: 0, end: 100, offset: 55, units: .percentage)
        XCTAssertEqual(fullRange.amount(atCharacterIndex: 4, characterCount: 10), 1)

        let wrappedRange = TimelineTextRangeSelector(start: 80, end: 20, units: .percentage)
        XCTAssertEqual(wrappedRange.amount(atCharacterIndex: 9, characterCount: 10), 1)
        XCTAssertEqual(wrappedRange.amount(atCharacterIndex: 5, characterCount: 10), 0)

        let characterRange = TimelineTextRangeSelector(start: 2, end: 5, offset: 20, units: .characters)
        XCTAssertEqual(characterRange.amount(atCharacterIndex: 9, characterCount: 10), 0)
        XCTAssertEqual(characterRange.amount(atCharacterIndex: 3, characterCount: 10), 0)
    }


    func testTextAnimatorRangeSelectorKeyframesEvaluate() {
        let keys = [
            TimelineKeyframe(frame: 0, property: "rangeStart", values: [0]),
            TimelineKeyframe(frame: 10, property: "rangeStart", values: [100])
        ]
        let value = TimelineGraphEngine.evaluate(
            keyframes: keys,
            property: "rangeStart",
            at: 5,
            fallback: [0]
        ).first
        XCTAssertEqual(value ?? -1, 50, accuracy: 0.0001)
    }

    func testHoldEasingPresetKeepsValueUntilNextKeyframe() {
        let start = TimelineKeyframe(frame: 0, property: "opacity", values: [10], isHold: true)
        let end = TimelineKeyframe(frame: 10, property: "opacity", values: [90])
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(keyframes: [start, end], property: "opacity", at: 9, fallback: [0]),
            [10]
        )
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(keyframes: [start, end], property: "opacity", at: 10, fallback: [0]),
            [90]
        )
    }


    func testContinuousSpatialBezierPreservesHandleLengthsAndAlignsDirection() throws {
        let keys = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(
                frame: 30,
                property: "position",
                values: [100, 0],
                spatialInTangent: [-10, 0],
                spatialOutTangent: [0, 20]
            ),
            TimelineKeyframe(frame: 90, property: "position", values: [100, 100])
        ]
        let continuous = TimelineGraphEngine.applySpatialBezierMode(.continuous, to: keys)
        let middle = try XCTUnwrap(continuous.first(where: { $0.frame == 30 }))
        let incoming = try XCTUnwrap(middle.spatialInTangent)
        let outgoing = try XCTUnwrap(middle.spatialOutTangent)
        let incomingLength = sqrt(incoming.reduce(0) { $0 + $1 * $1 })
        let outgoingLength = sqrt(outgoing.reduce(0) { $0 + $1 * $1 })
        XCTAssertEqual(incomingLength, 10, accuracy: 0.0001)
        XCTAssertEqual(outgoingLength, 20, accuracy: 0.0001)
        XCTAssertEqual(incoming[0] / incoming[1], outgoing[0] / outgoing[1], accuracy: 0.0001)
    }


    func testEnsureClipsPreservesExistingTrackIndicesAndAllocatesAfterReservedTracks() {
        let existingAsset = MediaAsset(originalName: "Existing.mov", relativePath: "", kind: .video)
        let importedAsset = MediaAsset(originalName: "Imported.mov", relativePath: "", kind: .video)
        let existingClip = TimelineClip(mediaID: existingAsset.id, trackIndex: 5, startFrame: 12, sourceStartFrame: 7, durationFrames: 90)
        let ensured = TimelineEngine.ensureClips(
            media: [existingAsset, importedAsset],
            existing: [existingClip],
            frameRate: 30,
            defaultDurationFrames: 300,
            startFrame: 24,
            reservedTrackIndices: [8]
        )

        XCTAssertEqual(ensured.first(where: { $0.id == existingClip.id })?.trackIndex, 5)
        let importedClip = try! XCTUnwrap(ensured.first(where: { $0.mediaID == importedAsset.id }))
        XCTAssertEqual(importedClip.trackIndex, 9)
        XCTAssertEqual(importedClip.startFrame, 24)
    }

    func testRootSynchronizationUsesLayerPlacementAndMirrorsAllMediaClips() throws {
        var project = EditorProject.make(name: "Root Synchronization")
        let firstAsset = MediaAsset(originalName: "First.mov", relativePath: "", kind: .video)
        let secondAsset = MediaAsset(originalName: "Second.mov", relativePath: "", kind: .audio)
        project.media = [firstAsset, secondAsset]
        let firstClip = TimelineClip(mediaID: firstAsset.id, trackIndex: 99, startFrame: 10, sourceStartFrame: 4, durationFrames: 80)
        var staleProjectClip = firstClip
        staleProjectClip.startFrame = 0
        let secondClip = TimelineClip(mediaID: secondAsset.id, trackIndex: 7, startFrame: 30, sourceStartFrame: 12, durationFrames: 60)
        project.clips = [staleProjectClip, secondClip]
        let shape = TimelineLayer(name: "Existing Shape", trackIndex: 0, source: .shape)
        var firstLayer = TimelineLayer(name: "First", trackIndex: 5, source: .media, sourceMediaID: firstAsset.id, clips: [firstClip])
        firstLayer.transform.positionX = 42
        project.compositions[0].layers = [shape, firstLayer]

        TimelineGraphEngine.synchronizeRoot(project: &project)

        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let firstMediaLayer = try XCTUnwrap(root.layers.first(where: { $0.sourceMediaID == firstAsset.id }))
        let secondMediaLayer = try XCTUnwrap(root.layers.first(where: { $0.sourceMediaID == secondAsset.id }))
        XCTAssertEqual(firstMediaLayer.trackIndex, 5)
        XCTAssertEqual(firstMediaLayer.transform.positionX, 42)
        XCTAssertEqual(secondMediaLayer.trackIndex, -1)
        XCTAssertEqual(firstMediaLayer.clips.map(\.id), [firstClip.id])
        XCTAssertEqual(secondMediaLayer.clips.map(\.id), [secondClip.id])
        XCTAssertEqual(project.clips.map(\.id), [firstClip.id, secondClip.id])
        XCTAssertEqual(project.clips.map(\.startFrame), [10, 30])
        XCTAssertEqual(project.clips.map(\.sourceStartFrame), [4, 12])
        XCTAssertEqual(project.clips.map(\.trackIndex), [5, -1])
        XCTAssertEqual(Set(root.layers.map(\.trackIndex)).count, root.layers.count)
    }

    func testCompositionEqualTrackIndicesPreserveStoredOrderWithoutUUIDTieBreak() {
        let laterUUID = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!
        let earlierUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let firstStored = TimelineLayer(id: laterUUID, name: "First Stored", trackIndex: 4, source: .shape)
        let secondStored = TimelineLayer(id: earlierUUID, name: "Second Stored", trackIndex: 4, source: .shape)
        let composition = TimelineComposition(
            name: "Stable Order",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 300,
            layers: [firstStored, secondStored]
        )

        XCTAssertEqual(composition.layers.map(\.id), [laterUUID, earlierUUID])
    }

    func testGroupLayerUsesUniqueNonnegativeTrackIndexWhenExistingIndicesAreNegative() throws {
        var project = EditorProject.make(name: "Group Track Allocation")
        let first = TimelineLayer(name: "First", trackIndex: -2, source: .shape)
        let second = TimelineLayer(name: "Second", trackIndex: -1, source: .shape)
        project.compositions[0].layers = [first, second]

        let groupID = try XCTUnwrap(TimelineGraphEngine.groupLayers(
            in: &project,
            selectedLayerIDs: [first.id, second.id]
        ))
        let group = try XCTUnwrap(project.compositions[0].layers.first(where: { $0.id == groupID }))

        XCTAssertEqual(group.trackIndex, 0)
        XCTAssertEqual(Set(project.compositions[0].layers.map(\.trackIndex)).count, project.compositions[0].layers.count)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == first.id })?.parentLayerID, groupID)
        XCTAssertEqual(project.compositions[0].layers.first(where: { $0.id == second.id })?.parentLayerID, groupID)
    }

    func testCompositionDurationSeparatesContentMinimumAndUserDuration() {
        var composition = TimelineComposition(
            name: "Duration Policy",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 900,
            minimumDurationFrames: 120,
            userDurationFrames: 900,
            layers: [TimelineLayer(name: "Long", trackIndex: 0, source: .shape, startFrame: 100, durationFrames: 1_100)]
        )
        composition.recalculateDuration()
        XCTAssertEqual(composition.contentExtentFrames, 1_200)
        XCTAssertEqual(composition.durationFrames, 1_200)

        composition.layers.removeAll()
        composition.recalculateDuration()
        XCTAssertEqual(composition.contentExtentFrames, 1)
        XCTAssertEqual(composition.durationFrames, 900)

        composition.userDurationFrames = nil
        composition.recalculateDuration()
        XCTAssertEqual(composition.durationFrames, 120)
    }

    func testVisualAndAudioReorderSurvivesSaveCloseAndReopen() throws {
        let rootDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowTimelineOrder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootDirectory) }
        let repository = ProjectRepository(rootDirectory: rootDirectory)
        var project = EditorProject.make(name: "Persisted Track Order")
        let audioAsset = MediaAsset(originalName: "Audio.m4a", relativePath: "", kind: .audio)
        project.media = [audioAsset]
        let audioClip = TimelineClip(mediaID: audioAsset.id, trackIndex: 0, durationFrames: 300)
        project.clips = [audioClip]
        let audioLayer = TimelineLayer(id: audioAsset.id, name: "Audio", trackIndex: 0, source: .media,
            sourceMediaID: audioAsset.id, clips: [audioClip])
        let visualBottom = TimelineLayer(name: "Visual Bottom", trackIndex: 1, source: .shape)
        let visualTop = TimelineLayer(name: "Visual Top", trackIndex: 2, source: .shape)
        project.compositions[0].layers = [audioLayer, visualBottom, visualTop]
        TimelineGraphEngine.synchronizeRoot(project: &project)

        let displayOrder = [visualTop.id, visualBottom.id, audioLayer.id]
        let reordered = TimelineEngine.reorderLayers(
            project.compositions[0].layers,
            displayOrder: displayOrder,
            movingLayerID: visualBottom.id,
            toIndex: 0
        )
        project.compositions[0].layers = reordered
        TimelineGraphEngine.synchronizeRoot(project: &project)
        try repository.save(project)

        let reopened = try XCTUnwrap(repository.loadProjects().projects.first(where: { $0.id == project.id }))
        let reopenedRoot = try XCTUnwrap(reopened.compositions.first(where: { $0.id == reopened.rootCompositionID }))
        let reopenedDisplayOrder = TimelineComposition.stableTrackOrder(reopenedRoot.layers).reversed().map(\.id)

        XCTAssertEqual(reopenedDisplayOrder, [visualBottom.id, visualTop.id, audioLayer.id])
        XCTAssertLessThan(
            try XCTUnwrap(reopenedRoot.layers.first(where: { $0.id == audioLayer.id })).trackIndex,
            try XCTUnwrap(reopenedRoot.layers.first(where: { $0.id == visualBottom.id })).trackIndex
        )
        XCTAssertEqual(reopened.clips.first?.trackIndex, reopenedRoot.layers.first(where: { $0.id == audioLayer.id })?.trackIndex)
        XCTAssertEqual(reopenedRoot.layers.map(\.trackIndex).count, Set(reopenedRoot.layers.map(\.trackIndex)).count)
    }

    func testNestedCompositionOrderAndParentRelationshipsSurvivePersistence() throws {
        let rootDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowNestedTimeline-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootDirectory) }
        let repository = ProjectRepository(rootDirectory: rootDirectory)
        var project = EditorProject.make(name: "Nested Persistence")
        let parent = TimelineLayer(name: "Parent Group", trackIndex: 2, source: .group)
        let firstChild = TimelineLayer(name: "First Child", trackIndex: 0, source: .shape, parentLayerID: parent.id)
        let secondChild = TimelineLayer(name: "Second Child", trackIndex: 1, source: .shape, parentLayerID: parent.id)
        project.compositions[0].layers = [parent, firstChild, secondChild]

        let nestedID = try XCTUnwrap(TimelineGraphEngine.precomposeProject(
            &project,
            selectedLayerIDs: [parent.id, firstChild.id, secondChild.id],
            name: "Nested"
        ))
        try repository.save(project)

        let reopened = try XCTUnwrap(repository.loadProjects().projects.first(where: { $0.id == project.id }))
        let nested = try XCTUnwrap(reopened.compositions.first(where: { $0.id == nestedID }))
        XCTAssertNil(nested.userDurationFrames)
        XCTAssertEqual(nested.layers.map(\.id), [firstChild.id, secondChild.id, parent.id])
        XCTAssertEqual(nested.layers.first(where: { $0.id == firstChild.id })?.parentLayerID, parent.id)
        XCTAssertEqual(nested.layers.first(where: { $0.id == secondChild.id })?.parentLayerID, parent.id)
        let replacement = try XCTUnwrap(reopened.compositions.first(where: { $0.id == reopened.rootCompositionID })?.layers.first(where: { $0.precompositionID == nestedID }))
        XCTAssertEqual(replacement.source, .precomposition)
        XCTAssertEqual(replacement.followsPrecompositionDuration, true)
    }

    func testLegacyProjectMigrationReconstructsRootClipsOnceAndPersistsVersion() throws {
        var legacy = EditorProject.make(name: "Legacy Timeline")
        legacy.duration = 5
        legacy.compositions[0].durationFrames = 600
        let asset = MediaAsset(originalName: "Legacy.mov", relativePath: "", kind: .video)
        legacy.media = [asset]
        legacy.clips = []
        legacy.compositions[0].layers = []
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        object.removeValue(forKey: "timelineSchemaVersion")
        var compositions = try XCTUnwrap(object["compositions"] as? [[String: Any]])
        compositions[0].removeValue(forKey: "userDurationFrames")
        object["compositions"] = compositions
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        var migrated = try JSONDecoder().decode(EditorProject.self, from: legacyData)

        XCTAssertEqual(migrated.timelineSchemaVersion, 0)
        XCTAssertEqual(migrated.compositions[0].userDurationFrames, 600)
        let legacyRoundTrip = try JSONDecoder().decode(EditorProject.self, from: JSONEncoder().encode(migrated))
        XCTAssertEqual(legacyRoundTrip.timelineSchemaVersion, 0)
        let clips = TimelineEngine.ensureClips(
            media: migrated.media,
            existing: migrated.clips,
            frameRate: migrated.frameRate,
            defaultDurationFrames: TimelineTimebase.frame(for: migrated.duration, frameRate: migrated.frameRate)
        )
        migrated.clips = clips
        migrated.timelineSchemaVersion = 1
        TimelineGraphEngine.synchronizeRoot(project: &migrated)

        XCTAssertEqual(migrated.clips.count, 1)
        XCTAssertEqual(migrated.compositions[0].layers.filter { $0.sourceMediaID == asset.id }.count, 1)
        XCTAssertEqual(migrated.compositions[0].userDurationFrames, 600)
        XCTAssertEqual(migrated.compositions[0].durationFrames, 600)
        let reopened = try JSONDecoder().decode(EditorProject.self, from: JSONEncoder().encode(migrated))
        XCTAssertEqual(reopened.timelineSchemaVersion, 1)
        XCTAssertEqual(reopened.clips.map(\.id), migrated.clips.map(\.id))
    }


    func testNestedDurationPropagatesThroughOffsetsAndPreservesTrimmedParentLayer() throws {
        var project = EditorProject.make(name: "Nested Duration")
        project.duration = 1
        let rootID = project.rootCompositionID
        var root = try XCTUnwrap(project.compositions.first)
        root.userDurationFrames = 30

        let shrinkingChildID = UUID()
        let shrinkingChild = TimelineComposition(
            id: shrinkingChildID,
            name: "Shrinking Child",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 120,
            layers: [TimelineLayer(name: "Content", trackIndex: 0, source: .shape, durationFrames: 120)]
        )
        let trimmedChildID = UUID()
        let trimmedChild = TimelineComposition(
            id: trimmedChildID,
            name: "Trimmed Child",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 120,
            layers: [TimelineLayer(name: "Content", trackIndex: 0, source: .shape, durationFrames: 120)]
        )
        let followsChild = TimelineLayer(
            name: "Follows Child",
            trackIndex: 1,
            source: .precomposition,
            precompositionID: shrinkingChildID,
            followsPrecompositionDuration: true,
            startFrame: 50,
            durationFrames: 120
        )
        let trimmedParent = TimelineLayer(
            name: "Trimmed Parent",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: trimmedChildID,
            followsPrecompositionDuration: false,
            startFrame: 200,
            durationFrames: 40
        )
        root.layers = [trimmedParent, followsChild]
        root.recalculateDuration()
        project.compositions = [root, shrinkingChild, trimmedChild]
        project.compositions[1].layers.removeAll()

        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: shrinkingChildID)

        let shrunkChild = try XCTUnwrap(project.compositions.first(where: { $0.id == shrinkingChildID }))
        let updatedRoot = try XCTUnwrap(project.compositions.first(where: { $0.id == rootID }))
        XCTAssertEqual(shrunkChild.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first(where: { $0.id == followsChild.id })?.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first(where: { $0.id == followsChild.id })?.startFrame, 50)
        XCTAssertEqual(updatedRoot.durationFrames, 240)
        XCTAssertEqual(shrunkChild.revision, 1)
        XCTAssertEqual(updatedRoot.revision, 1)

        project.compositions.firstIndex(where: { $0.id == trimmedChildID }).map {
            project.compositions[$0].layers.removeAll()
        }
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: trimmedChildID)
        let stillTrimmedRoot = try XCTUnwrap(project.compositions.first(where: { $0.id == rootID }))
        XCTAssertEqual(stillTrimmedRoot.layers.first(where: { $0.id == trimmedParent.id })?.durationFrames, 40)
        XCTAssertEqual(project.compositions.first(where: { $0.id == trimmedChildID })?.revision, 1)
        XCTAssertEqual(stillTrimmedRoot.revision, 2)
    }

    func testRemovingMediaAtomicallyRemovesRootAndNestedReferences() throws {
        var project = EditorProject.make(name: "Remove Media")
        project.duration = 2
        let asset = MediaAsset(originalName: "Source.mov", relativePath: "", kind: .video)
        project.media = [asset]
        let clip = TimelineClip(mediaID: asset.id, trackIndex: 0, startFrame: 20, durationFrames: 120)
        project.clips = [clip]
        let rootLayer = TimelineLayer(id: asset.id, name: "Source", trackIndex: 0, source: .media,
            sourceMediaID: asset.id, clips: [clip], startFrame: 20, durationFrames: 120)
        let nestedID = UUID()
        let nestedClip = TimelineClip(mediaID: asset.id, trackIndex: 0, startFrame: 10, durationFrames: 90)
        let nestedMediaLayer = TimelineLayer(name: "Nested Source", trackIndex: 0, source: .media,
            sourceMediaID: asset.id, clips: [nestedClip], startFrame: 10, durationFrames: 90)
        let nested = TimelineComposition(
            id: nestedID,
            name: "Nested Source Composition",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 100,
            layers: [nestedMediaLayer]
        )
        let parentLayer = TimelineLayer(
            name: "Nested Composition",
            trackIndex: 1,
            source: .precomposition,
            precompositionID: nestedID,
            followsPrecompositionDuration: true,
            startFrame: 30,
            durationFrames: 100
        )
        project.compositions[0].layers = [rootLayer, parentLayer]
        project.compositions[0].userDurationFrames = 60
        project.compositions[0].recalculateDuration()
        project.compositions.append(nested)

        TimelineGraphEngine.removeMediaAsset(asset.id, from: &project)

        let updatedRoot = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let updatedNested = try XCTUnwrap(project.compositions.first(where: { $0.id == nestedID }))
        XCTAssertTrue(project.media.isEmpty)
        XCTAssertTrue(project.clips.isEmpty)
        XCTAssertFalse(updatedRoot.layers.contains(where: { $0.sourceMediaID == asset.id }))
        XCTAssertFalse(updatedNested.layers.contains(where: { $0.sourceMediaID == asset.id }))
        XCTAssertEqual(updatedNested.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first(where: { $0.id == parentLayer.id })?.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first(where: { $0.id == parentLayer.id })?.startFrame, 30)
        XCTAssertEqual(updatedRoot.durationFrames, 60)
        XCTAssertEqual(updatedRoot.revision, 1)
        XCTAssertEqual(updatedNested.revision, 1)
    }


    func testBatchLayerDeletionInvalidatesNestedCompositionAndAncestorsOnce() throws {
        var project = EditorProject.make(name: "Batch Nested Delete")
        project.duration = 1
        var root = try XCTUnwrap(project.compositions.first)
        root.userDurationFrames = 30
        let nestedID = UUID()
        let first = TimelineLayer(name: "First", trackIndex: 0, source: .shape, durationFrames: 120)
        let second = TimelineLayer(name: "Second", trackIndex: 1, source: .shape, durationFrames: 120)
        let nested = TimelineComposition(
            id: nestedID,
            name: "Nested",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 120,
            layers: [first, second]
        )
        let parent = TimelineLayer(
            name: "Nested Layer",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: nestedID,
            followsPrecompositionDuration: true,
            startFrame: 40,
            durationFrames: 120
        )
        root.layers = [parent]
        root.recalculateDuration()
        project.compositions = [root, nested]

        TimelineGraphEngine.removeTimelineLayers(
            [first.id, second.id],
            from: &project,
            compositionID: nestedID
        )

        let updatedRoot = try XCTUnwrap(project.compositions.first(where: { $0.id == root.id }))
        let updatedNested = try XCTUnwrap(project.compositions.first(where: { $0.id == nestedID }))
        XCTAssertTrue(updatedNested.layers.isEmpty)
        XCTAssertEqual(updatedNested.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first?.durationFrames, 1)
        XCTAssertEqual(updatedRoot.layers.first?.startFrame, 40)
        XCTAssertEqual(updatedRoot.durationFrames, 41)
        XCTAssertEqual(updatedNested.revision, 1)
        XCTAssertEqual(updatedRoot.revision, 1)
    }


    func testMediaInsertionAllocatesStableVisualAndAudioTracks() throws {
        var project = EditorProject.make(name: "Imported Track Allocation")
        let existingVisual = TimelineLayer(name: "Existing Visual", trackIndex: 3, source: .shape)
        let existingAudioAsset = MediaAsset(originalName: "Existing Audio.m4a", relativePath: "", kind: .audio)
        let existingAudioClip = TimelineClip(mediaID: existingAudioAsset.id, trackIndex: -1, durationFrames: 120)
        let existingAudio = TimelineLayer(
            id: existingAudioAsset.id,
            name: "Existing Audio",
            trackIndex: -1,
            source: .media,
            sourceMediaID: existingAudioAsset.id,
            clips: [existingAudioClip]
        )
        project.media = [existingAudioAsset]
        project.clips = [existingAudioClip]
        project.compositions[0].layers = [existingAudio, existingVisual]

        let visualAsset = MediaAsset(originalName: "New Visual.mov", relativePath: "", kind: .video)
        let audioAsset = MediaAsset(originalName: "New Audio.m4a", relativePath: "", kind: .audio)
        project.media.append(contentsOf: [visualAsset, audioAsset])
        let visualClip = TimelineClip(mediaID: visualAsset.id, trackIndex: 0, startFrame: 10, durationFrames: 90)
        let audioClip = TimelineClip(mediaID: audioAsset.id, trackIndex: 0, startFrame: 20, durationFrames: 90)
        XCTAssertTrue(TimelineGraphEngine.insertMediaClip(visualClip, for: visualAsset, into: &project, compositionID: project.rootCompositionID))
        XCTAssertTrue(TimelineGraphEngine.insertMediaClip(audioClip, for: audioAsset, into: &project, compositionID: project.rootCompositionID))
        TimelineGraphEngine.synchronizeRoot(project: &project, incrementRevision: false)
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: project.rootCompositionID)

        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        XCTAssertEqual(root.layers.first(where: { $0.id == existingVisual.id })?.trackIndex, 3)
        XCTAssertEqual(root.layers.first(where: { $0.id == existingAudio.id })?.trackIndex, -1)
        XCTAssertEqual(root.layers.first(where: { $0.sourceMediaID == visualAsset.id })?.trackIndex, 4)
        XCTAssertEqual(root.layers.first(where: { $0.sourceMediaID == audioAsset.id })?.trackIndex, -2)
        XCTAssertEqual(project.clips.count, 3)
        XCTAssertEqual(root.revision, 1)
    }


    @MainActor
    func testMergingProjectRemapsDuplicateLayerIDsPerComposition() throws {
        let rootDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowMergeLayerIDs-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootDirectory) }
        let store = ProjectStore(repository: ProjectRepository(rootDirectory: rootDirectory))
        let target = EditorProject.make(name: "Merge Target")
        var source = EditorProject.make(name: "Merge Source")
        let nestedID = UUID()
        let sharedLegacyLayerID = UUID()
        let rootGroup = TimelineLayer(id: sharedLegacyLayerID, name: "Root Group", trackIndex: 2, source: .group)
        let rootChild = TimelineLayer(name: "Root Child", trackIndex: 1, source: .shape, parentLayerID: sharedLegacyLayerID)
        let nestedGroup = TimelineLayer(id: sharedLegacyLayerID, name: "Nested Group", trackIndex: 2, source: .group)
        let nestedChild = TimelineLayer(name: "Nested Child", trackIndex: 1, source: .shape, parentLayerID: sharedLegacyLayerID)
        let nestedComposition = TimelineComposition(
            id: nestedID,
            name: "Source Nested",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 90,
            layers: [nestedGroup, nestedChild]
        )
        let nestedReference = TimelineLayer(
            name: "Nested Reference",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: nestedID,
            followsPrecompositionDuration: true,
            durationFrames: 90
        )
        source.compositions[0].layers = [rootGroup, rootChild, nestedReference]
        source.compositions.append(nestedComposition)

        let merged = store.mergeProject(source, into: target, includeMedia: false)
        let mergedRoot = try XCTUnwrap(merged.compositions.first(where: { $0.id == merged.rootCompositionID }))
        let importedRootLayer = try XCTUnwrap(mergedRoot.layers.first(where: { $0.precompositionID != nil }))
        let importedRootComposition = try XCTUnwrap(merged.compositions.first(where: { $0.id == importedRootLayer.precompositionID }))
        let importedNestedReference = try XCTUnwrap(importedRootComposition.layers.first(where: { $0.precompositionID != nil }))
        let importedNested = try XCTUnwrap(merged.compositions.first(where: { $0.id == importedNestedReference.precompositionID }))
        let rootGroupID = try XCTUnwrap(importedRootComposition.layers.first(where: { $0.name == "Root Group" })?.id)
        let nestedGroupID = try XCTUnwrap(importedNested.layers.first(where: { $0.name == "Nested Group" })?.id)

        XCTAssertNotEqual(rootGroupID, nestedGroupID)
        XCTAssertEqual(importedRootComposition.layers.first(where: { $0.name == "Root Child" })?.parentLayerID, rootGroupID)
        XCTAssertEqual(importedNested.layers.first(where: { $0.name == "Nested Child" })?.parentLayerID, nestedGroupID)
        let allLayerIDs = merged.compositions.flatMap(\.layers).map(\.id)
        XCTAssertEqual(allLayerIDs.count, Set(allLayerIDs).count)
    }


    func testNestedMediaInsertionKeepsRootClipMirrorAndOffsetsSeparate() throws {
        var project = EditorProject.make(name: "Nested Media Import")
        let nestedID = UUID()
        let nestedVisual = TimelineLayer(name: "Nested Visual", trackIndex: 2, source: .shape, durationFrames: 120)
        let nested = TimelineComposition(
            id: nestedID,
            name: "Nested",
            width: 100,
            height: 100,
            frameRate: 30,
            durationFrames: 120,
            layers: [nestedVisual]
        )
        let parentLayer = TimelineLayer(
            name: "Nested Comp",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: nestedID,
            followsPrecompositionDuration: true,
            startFrame: 45,
            durationFrames: 120
        )
        project.compositions[0].layers = [parentLayer]
        project.compositions.append(nested)
        let audioAsset = MediaAsset(originalName: "Nested Audio.m4a", relativePath: "", kind: .audio)
        let visualAsset = MediaAsset(originalName: "Nested Video.mov", relativePath: "", kind: .video)
        project.media = [audioAsset, visualAsset]

        let audioClip = TimelineClip(mediaID: audioAsset.id, trackIndex: 0, startFrame: 10, durationFrames: 90)
        let visualClip = TimelineClip(mediaID: visualAsset.id, trackIndex: 0, startFrame: 20, durationFrames: 80)
        XCTAssertTrue(TimelineGraphEngine.insertMediaClip(audioClip, for: audioAsset, into: &project, compositionID: nestedID))
        XCTAssertTrue(TimelineGraphEngine.insertMediaClip(visualClip, for: visualAsset, into: &project, compositionID: nestedID))
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: nestedID)

        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let updatedNested = try XCTUnwrap(project.compositions.first(where: { $0.id == nestedID }))
        let audioLayer = try XCTUnwrap(updatedNested.layers.first(where: { $0.sourceMediaID == audioAsset.id }))
        let visualLayer = try XCTUnwrap(updatedNested.layers.first(where: { $0.sourceMediaID == visualAsset.id }))
        XCTAssertTrue(project.clips.isEmpty)
        XCTAssertFalse(root.layers.contains(where: { $0.sourceMediaID == audioAsset.id || $0.sourceMediaID == visualAsset.id }))
        XCTAssertLessThan(audioLayer.trackIndex, nestedVisual.trackIndex)
        XCTAssertGreaterThan(visualLayer.trackIndex, nestedVisual.trackIndex)
        XCTAssertEqual(audioLayer.clips.first?.trackIndex, audioLayer.trackIndex)
        XCTAssertEqual(visualLayer.clips.first?.trackIndex, visualLayer.trackIndex)
        XCTAssertEqual(root.layers.first(where: { $0.id == parentLayer.id })?.startFrame, 45)
        XCTAssertEqual(updatedNested.revision, 1)
        XCTAssertEqual(root.revision, 1)
    }

    func testHistoryMemoryReportMeasuresRetainedProjectSnapshots() throws {
        var project = EditorProject.make(name: "History memory profile")
        var history = TimelineProjectHistory()
        for index in 0..<12 {
            project.name = "History revision \(index)"
            project.compositions[0].revision = index
            history.record(project)
        }

        let report = try history.memoryReport()
        XCTAssertEqual(report.undoSnapshotCount, 12)
        XCTAssertEqual(report.redoSnapshotCount, 0)
        XCTAssertGreaterThan(report.estimatedSerializedBytes, 0)
        XCTAssertGreaterThan(report.largestSnapshotBytes, 0)
        XCTAssertGreaterThanOrEqual(report.estimatedSerializedBytes, report.largestSnapshotBytes)
    }

    func testHistoryMemoryProfileWithSixtyFullProjectSnapshots() throws {
        var project = EditorProject.make(name: "Large history memory profile")
        project.compositions[0].layers = (0..<180).map { index in
            TimelineLayer(
                name: "Layer \(index)",
                trackIndex: index,
                source: .shape,
                startFrame: index,
                durationFrames: 900
            )
        }
        measure(metrics: [XCTMemoryMetric()]) {
            var history = TimelineProjectHistory()
            for revision in 0..<60 {
                project.compositions[0].revision = revision
                project.name = "Large revision \(revision)"
                history.record(project)
            }
            XCTAssertEqual(try? history.memoryReport().undoSnapshotCount, 60)
        }
    }


    func testInterruptedAtomicManifestWriteKeepsLastCommittedProject() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowAtomicWrite-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let original = EditorProject.make(name: "Committed version")
        try repository.save(original)

        var update = original
        update.name = "Uncommitted version"
        let interruptedRepository = ProjectRepository(
            rootDirectory: root,
            injectedWriteFailurePoint: .beforeAtomicReplacement
        )
        XCTAssertThrowsError(try interruptedRepository.save(update))

        let loaded = try repository.loadProjects()
        XCTAssertEqual(loaded.projects.first(where: { $0.id == original.id })?.name, "Committed version")
    }

    func testInterruptedWriteBackupRecoversAfterManifestCorruption() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowCrashRecovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repository = ProjectRepository(rootDirectory: root)
        let original = EditorProject.make(name: "Last known good")
        try repository.save(original)
        var update = original
        update.name = "Interrupted update"
        let interruptedRepository = ProjectRepository(
            rootDirectory: root,
            injectedWriteFailurePoint: .afterBackupCreation
        )
        XCTAssertThrowsError(try interruptedRepository.save(update))

        let manifest = try repository.projectsDirectory()
            .appendingPathComponent("\(original.id.uuidString).json")
        try Data("partial manifest".utf8).write(to: manifest, options: .atomic)

        let recovered = try repository.loadProjects()
        XCTAssertEqual(recovered.projects.first(where: { $0.id == original.id })?.name, "Last known good")
        XCTAssertTrue(recovered.warnings.contains(where: { $0.localizedCaseInsensitiveContains("recovered") }))
    }

    @MainActor
    func testProjectStoreFlushPersistsLatestPendingEditImmediately() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowFlushLifecycle-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root)
        let store = ProjectStore(repository: repository)
        var project = EditorProject.make(name: "Lifecycle original")
        let originalModifiedAt = Date(timeIntervalSince1970: 1_000)
        project.modifiedAt = originalModifiedAt
        project.name = "Lifecycle latest"
        store.save(project)

        await store.flushPendingSaves(project)

        let persisted = try repository.loadProjects().projects.first(where: { $0.id == project.id })
        XCTAssertEqual(persisted?.name, "Lifecycle latest")
        XCTAssertGreaterThan(persisted?.modifiedAt ?? .distantPast, originalModifiedAt)
    }


    func testCompoundProjectEditRecordsOneAtomicUndoTransaction() throws {
        let before = EditorProject.make(name: "Before compound edit")
        var after = before
        after.name = "After compound edit"
        after.compositions[0].revision += 1
        var history = TimelineProjectHistory()

        history.recordTransaction(before: before, after: after)
        history.recordTransaction(before: before, after: after)

        XCTAssertEqual(try history.memoryReport().undoSnapshotCount, 1)
        XCTAssertEqual(history.undo(current: after), before)
        XCTAssertEqual(history.redo(current: before), after)
    }


}

