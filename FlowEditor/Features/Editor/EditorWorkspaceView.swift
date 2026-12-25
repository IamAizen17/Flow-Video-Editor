import CoreImage
import AVFoundation
import AVKit
import SwiftUI
import UIKit
import os
import PhotosUI
import CoreTransferable
import CoreVideo
import QuartzCore
import UniformTypeIdentifiers

private enum ImportMode { case media, audio }

private enum TimelineWorkspaceMode: String, CaseIterable {
    case compact = "Compact"
    case expanded = "Expanded"
    case fullScreen = "Full Screen"
}

private enum CompositionPreviewFullscreenMode: String, CaseIterable {
    case off = "Off"
    case landscape = "Landscape"
    case portrait = "Portrait"

    var orientationMask: UIInterfaceOrientationMask? {
        switch self {
        case .off: return nil
        case .landscape: return .landscape
        case .portrait: return .portrait
        }
    }
}

@MainActor
private struct CompositionPlaybackObserverView: View {
    @ObservedObject var state: CompositionPlaybackState
    let onFrame: (Int) -> Void
    let onStateChange: (Bool) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: state.frame, perform: onFrame)
            .onChange(of: state.isPlaying, perform: onStateChange)
    }
}

private enum ImportedPhotoTemporaryFile {
    static func copy(from source: URL, fallbackExtension: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowPhotoImport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let originalName = source.lastPathComponent
        let fileName = originalName.isEmpty
            ? UUID().uuidString + "." + fallbackExtension
            : originalName
        let destination = directory.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}

private struct ImportedPhotoVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            ImportedPhotoVideo(url: try ImportedPhotoTemporaryFile.copy(from: received.file, fallbackExtension: "mov"))
        }
    }
}

private struct ImportedPhotoImage: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            ImportedPhotoImage(url: try ImportedPhotoTemporaryFile.copy(from: received.file, fallbackExtension: "jpg"))
        }
    }
}

struct EditorWorkspaceView: View {
    private static let previewDisplayLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "PreviewPerformance"
    )
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var project: EditorProject
    @State private var timelineHistory = TimelineProjectHistory()
    @State private var lastHistoryProject: EditorProject
    @State private var isApplyingHistory = false
    @State private var pendingHistorySnapshot: EditorProject?
    @State private var isTimelineGestureTransactionActive = false
    @State private var historyCommitTask: Task<Void, Never>?
    @State private var audioUnsupportedWarningSignature: String?
    @State private var isPreviewingGraphKeyframeEdit = false
    @State private var graphKeyframeEditSnapshot: EditorProject?
    @State private var activeCompositionID: UUID?
    @State private var player: AVPlayer?
    @State private var videoOutput: AVPlayerItemVideoOutput?
    @State private var playerGeneration = UUID()
    @State private var audioMixPlayer: AVPlayer?
    @State private var audioMixTask: Task<Void, Never>?
    @State private var audioExtractionTask: Task<Void, Never>?
    @State private var audioExtractionGeneration = UUID()
    @State private var audioWaveforms: [UUID: AudioWaveformData] = [:]
    @State private var waveformTasks: [UUID: Task<Void, Never>] = [:]
    @State private var waveformTaskTokens: [UUID: UUID] = [:]
    @State private var audioMixGeneration = UUID()
    @State private var audioMixSignature: String?
    @State private var audioMixPendingSignature: String?
    @State private var shouldResumeAfterAudioInterruption = false
    @State private var loopObserver: Any?
    @StateObject private var frameCache = DecodedFrameCache()
    @StateObject private var previewCache = PreviewFrameCache()
    @StateObject private var exportService = CompositionExportService()
    @StateObject private var renderQueueService = RenderQueueService()
    @State private var frameCompositor = TimelineFrameCompositor()
    @AppStorage("flow.preview.cacheWhenIdle") private var cacheFramesWhenIdle = true
    @AppStorage("flow.preview.diskCacheEnabled") private var diskCacheEnabled = true
    @AppStorage("flow.debug.previewHUD") private var previewDebugHUDEnabled = false
    @AppStorage("flow.animation.autoKeyframe") private var autoKeyframeEnabled = false
    @AppStorage("flow.editing.showAllLayersWhenSelected") private var showAllLayersWhenSelected = true
    @State private var layerDockExpanded = false
    @State private var compactTimelineHeight: CGFloat?
    @State private var timelineWorkspaceMode: TimelineWorkspaceMode = .compact
    @State private var selectedAssetID: UUID?
    @State private var selectedTimelineClipID: UUID?
    @State private var selectedTimelineKeyframeIDs: Set<UUID> = []
    @State private var selectedTimelineKeyframeProperty = ""
    @State private var copiedTimelineKeyframes: [TimelineKeyframe] = []
    @State private var selectedAssetIDs: Set<UUID> = []
    @State private var isSelectionMode = false
    @State private var selectedTool: EditorTool = .select
    @State private var showingImporter = false
    @State private var isImportingMedia = false
    @State private var importProgress: MediaImportProgress?
    @State private var failedImportURLs: [URL] = []
    @State private var pendingImportDuplicates: [MediaImportDuplicate] = []
    @State private var showingDuplicateImportDialog = false
    @State private var temporaryImportDirectories: [URL] = []
    @State private var pendingReplacementAsset: MediaAsset?
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showingPhotosPicker = false
    @State private var showingFullscreenComposition = false
    @State private var previewFullscreenMode: CompositionPreviewFullscreenMode = .off
    @State private var isRenamingLayer = false
    @State private var copiedAsset: MediaAsset?
    @State private var copiedStyleColor: String?
    @State private var editingMarker: TimelineMarker?
    @State private var markerClipboard: TimelineMarker?
    @State private var selectedTimelineMarkerID: UUID?

    @State private var layerHidden = false
    @State private var showKeyframeTracks = false
    @State private var replaceTargetID: UUID?
    @State private var showingImportSourceDialog = false
    @State private var showingSettings = false
    @State private var showingMore = false
    @State private var showingRename = false
    @State private var showingNotice = false
    @State private var showingShapePicker = false
    @State private var showingElementsPanel = false
    @State private var showingVectorDrawing = false
    @State private var showingEffectsPanel = false
    @State private var anchorPointCrosshair: CGPoint?
    @State private var showingGraphEditor = false
    @State private var graphViewportState = TimelineGraphViewportState()
    @State private var showingTimeRemapEditor = false
    @State private var showingAudioSettings = false
    @State private var showingSpeedSettings = false
    @State private var showingTextSettings = false
    @State private var showingTransformSettings = false
    @State private var showingShapeSettings = false
    @State private var showingAppearanceSettings = false
    @State private var showingPresetSettings = false
    @State private var showingBlendSettings = false
    @State private var mediaInformationAsset: MediaAsset?
    @State private var showingExportSheet = false
    @State private var projectAutosaveTask: Task<Void, Never>?
    @State private var compositionSideEffectTask: Task<Void, Never>?
    @State private var notice = ""
    @State private var renameValue = ""
    @State private var importMode: ImportMode = .media
    @State private var isPlaying = false
    @State private var playbackClipID: UUID?
    @State private var playbackDriver = CompositionPlaybackDriver()
    @State private var currentTime: Double = 0
    @State private var timelineViewport = TimelineViewportModel()
    @State private var selectedAssetHasAudio = false
    @State private var loopEnabled = false
    @State private var showGrid = false
    @State private var compositionScale = 1.0
    @State private var compositionPreviewScaleMode: EditorPreviewScaleMode = .fit
    @State private var compositionPreviewPanOffset = CGSize.zero
    @State private var isPreviewNavigationEnabled = false
        @State private var previewQuality = "Auto"
    @State private var previousPreviewScrubFrame: Int?
    @State private var previewScrubDirection = "forward-scrub"
    @State private var isScrubbingPreview = false
    @State private var compositionPrefetchTask: Task<Void, Never>?
    @State private var compositionPrefetchGeneration = UUID()
    @State private var previewPlaybackProducer = PreviewPlaybackProducer()
    @State private var previewIdleCacheFiller = PreviewIdleCacheFiller()
    @State private var previousPreviewCompositions: [UUID: PreviewCompositionSnapshot] = [:]
    @State private var previousPreviewProjectID: UUID?
    @State private var previewRevisionAdvanceTask: Task<Void, Never>?
    @State private var pendingCompositionPrefetchFrame: Int?
    @State private var previewFrameStore = CompositionPreviewFrameStore()
    @State private var compositionPreviewPump = CompositionPreviewFramePump()
    @State private var previewProxyTask: Task<Void, Never>?
    @State private var previewProxyTaskID: UUID?
    @State private var previewProxyQueue: [MediaAsset] = []
    @State private var generatingPreviewProxyIDs: Set<UUID> = []
    private let previewProxyService = PreviewProxyService()
    @State private var timelineCacheCoverageStore = TimelineCacheCoverageStore()
    @State private var cacheCoverageRefreshID = UUID()
    @State private var memoryPressureRegistration: UUID?

    private let repository = ProjectRepository()

    init(project: EditorProject) {
        _project = State(initialValue: project)
        _lastHistoryProject = State(initialValue: project)
        _previewQuality = State(initialValue: project.previewSettings.quality)
        _previousPreviewCompositions = State(
            initialValue: Dictionary(uniqueKeysWithValues: project.compositions.map { ($0.id, PreviewCompositionSnapshot($0)) })
        )
        _previousPreviewProjectID = State(initialValue: project.id)
    }

    private var playbackClockConfiguration: String {
        guard let composition = activeComposition else { return "none" }
        let durationFrames = TimelineEngine.timelineDurationFrames(for: composition)
        return "\(composition.id.uuidString):\(composition.frameRate):\(durationFrames)"
    }

    private var rootComposition: TimelineComposition? {
        project.compositions.first { $0.id == project.rootCompositionID }
    }

    private var activeComposition: TimelineComposition? {
        let id = activeCompositionID ?? project.rootCompositionID
        return project.compositions.first { $0.id == id }
    }

    private var parentCompositionID: UUID? {
        guard let activeID = activeCompositionID, activeID != project.rootCompositionID else { return nil }
        return project.compositions.first(where: { composition in
            composition.layers.contains(where: { $0.precompositionID == activeID })
        })?.id
    }

    private var timelineLayerStartFrames: [UUID: Int] {
        (activeComposition?.layers ?? []).reduce(into: [:]) { result, layer in
            result[layer.id] = layer.startFrame
            if let mediaID = layer.sourceMediaID { result[mediaID] = layer.startFrame }
        }
    }

    private var timelineVisibleAssetIDs: Set<UUID> {
        guard let activeComposition else { return Set(timelineMedia.map(\.id)) }
        return Set(activeComposition.layers.filter(\.isVisible).map { $0.sourceMediaID ?? $0.id })
    }

    private var timelineSoloAssetIDs: Set<UUID> {
        Set((activeComposition?.layers ?? []).filter { $0.isSolo == true }.map { $0.sourceMediaID ?? $0.id })
    }

    private var timelineMutedAudioAssetIDs: Set<UUID> {
        Set((activeComposition?.layers ?? []).filter { $0.audioSettings?.isMuted == true }.map { $0.sourceMediaID ?? $0.id })
    }

    private var timelineLayerParentIDs: [UUID: UUID] {
        guard let activeComposition else { return [:] }
        let layersByID = Dictionary(uniqueKeysWithValues: activeComposition.layers.map { ($0.id, $0) })
        return activeComposition.layers.reduce(into: [:]) { result, layer in
            guard let parentID = layer.parentLayerID,
                  let parent = layersByID[parentID] else { return }
            result[layer.sourceMediaID ?? layer.id] = parent.sourceMediaID ?? parent.id
        }
    }

    private var timelineLockedAssetIDs: Set<UUID> {
        guard let activeComposition else { return [] }
        let lockedLayerIDs = TimelineFrameScheduler.lockedLayerIDs(in: activeComposition)
        return Set(activeComposition.layers
            .filter { lockedLayerIDs.contains($0.id) }
            .map { $0.sourceMediaID ?? $0.id })
    }

    private var layerLocked: Bool {
        guard let activeComposition, let layer = selectedTimelineLayer else { return false }
        return TimelineFrameScheduler.lockedLayerIDs(in: activeComposition).contains(layer.id)
    }

    private var timelineMedia: [MediaAsset] {
        guard let activeComposition else { return project.media }
        let mediaByID = Dictionary(uniqueKeysWithValues: project.media.map { ($0.id, $0) })
        let visibleLayers = activeComposition.layers.enumerated()
            .sorted {
                if $0.element.trackIndex != $1.element.trackIndex {
                    return $0.element.trackIndex > $1.element.trackIndex
                }
                return $0.offset < $1.offset
            }
            .map(\.element)
            .compactMap { layer -> MediaAsset? in
                switch layer.source {
                case .media:
                    guard let mediaID = layer.sourceMediaID else { return nil }
                    return mediaByID[mediaID]
                case .precomposition:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .precomposition, compositionID: layer.precompositionID, importedAt: project.createdAt)
                case .shape:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .shape, shape: layer.shape, importedAt: project.createdAt)
                case .text:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .text, textContent: layer.text, importedAt: project.createdAt)
                case .null:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .null, importedAt: project.createdAt)
                case .adjustment:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .adjustment, importedAt: project.createdAt)
                case .group:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .group, importedAt: project.createdAt)
                case .camera:
                    return MediaAsset(id: layer.id, originalName: layer.name, relativePath: "", kind: .camera, importedAt: project.createdAt)
                }
            }
        return visibleLayers
    }

    private var timelineClips: [TimelineClip] {
        guard let activeComposition else { return project.clips }
        return activeComposition.layers.flatMap { layer in
            if layer.source == .media { return layer.clips }
            return [TimelineClip(id: layer.id, mediaID: layer.id, trackIndex: layer.trackIndex, startFrame: layer.startFrame, durationFrames: layer.durationFrames)]
        }
    }

    private var selectedAsset: MediaAsset? { timelineMedia.first { $0.id == selectedAssetID } }
    private var selectedTimelineLayer: TimelineLayer? {
        guard let selectedAssetID, let activeComposition else { return nil }
        return activeComposition.layers.first { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }
    }

    private var previewTransformOverlay: EditorTransformOverlayState? {
        guard showingTransformSettings,
              let layer = selectedTimelineLayer,
              let composition = activeComposition,
              TimelineFrameScheduler.canEditLayer(layer.id, in: composition) else { return nil }
        let compositionSize = CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height))
        let sourceSize = layer.shape.map {
            CGSize(width: CGFloat($0.width), height: CGFloat($0.height))
        } ?? frameCompositor.sourceSize(for: layer, project: project, repository: repository) ?? compositionSize
        let resolved = frameCompositor.resolvedTransform(for: layer, composition: composition, frame: currentFrame)
        guard frameCompositor.localTransform(
            fromResolvedTransform: resolved,
            for: layer,
            composition: composition,
            frame: currentFrame
        ) != nil else { return nil }
        return EditorTransformOverlayState(
            layerID: layer.id,
            transform: resolved,
            sourceSize: sourceSize,
            compositionSize: compositionSize
        )
    }
    private var selectedAssets: [MediaAsset] { timelineMedia.filter { selectedAssetIDs.contains($0.id) } }
    private var primarySelectedAssetID: UUID? {
        if let selectedAssetID, selectedAssetIDs.contains(selectedAssetID) { return selectedAssetID }
        return timelineMedia.first(where: { selectedAssetIDs.contains($0.id) })?.id
    }
    private var playheadSeconds: Double {
        playbackDriver.isPlaying
            ? TimelineTimebase.seconds(for: playbackDriver.frame, frameRate: activeComposition?.frameRate ?? project.frameRate)
            : currentTime
    }

    private var currentFrame: Int {
        playbackDriver.isPlaying
            ? playbackDriver.frame
            : TimelineTimebase.frame(for: currentTime, frameRate: activeComposition?.frameRate ?? project.frameRate)
    }

    private var selectedMotionPathPoints: [EditorMotionPathPoint] {
        guard let composition = activeComposition,
              let layerID = selectedAssetID,
              let layer = composition.layers.first(where: { $0.id == layerID }) else { return [] }
        let points = layer.keyframes
            .filter { $0.property == "position" }
            .sorted { $0.frame < $1.frame }
        guard points.count > 1 else { return [] }
        return points.compactMap { keyframe in
            guard keyframe.values.count >= 2 else { return nil }
            return EditorMotionPathPoint(
                id: keyframe.id,
                frame: keyframe.frame,
                position: CGPoint(
                    x: 0.5 + keyframe.values[0] / Double(max(composition.width, 1)),
                    y: 0.5 + keyframe.values[1] / Double(max(composition.height, 1))
                ),
                incomingHandle: keyframe.spatialInTangent.flatMap { tangent in
                    guard tangent.count >= 2 else { return nil }
                    return CGPoint(
                        x: 0.5 + (keyframe.values[0] + tangent[0]) / Double(max(composition.width, 1)),
                        y: 0.5 + (keyframe.values[1] + tangent[1]) / Double(max(composition.height, 1))
                    )
                },
                outgoingHandle: keyframe.spatialOutTangent.flatMap { tangent in
                    guard tangent.count >= 2 else { return nil }
                    return CGPoint(
                        x: 0.5 + (keyframe.values[0] + tangent[0]) / Double(max(composition.width, 1)),
                        y: 0.5 + (keyframe.values[1] + tangent[1]) / Double(max(composition.height, 1))
                    )
                }
            )
        }
    }

    private var selectedMotionPathCurve: [CGPoint] {
        guard let composition = activeComposition,
              let layerID = selectedAssetID,
              let layer = composition.layers.first(where: { $0.id == layerID }) else { return [] }
        let points = layer.keyframes.filter { $0.property == "position" }.sorted { $0.frame < $1.frame }
        guard points.count > 1 else { return [] }
        var curve: [CGPoint] = []
        for pair in zip(points, points.dropFirst()) {
            let span = max(pair.1.frame - pair.0.frame, 1)
            for sample in 0...64 {
                let frame = Double(pair.0.frame) + Double(span) * Double(sample) / 64
                let position = TimelineGraphEngine.evaluate(
                    keyframes: layer.keyframes,
                    property: "position",
                    at: frame,
                    fallback: pair.0.values
                )
                guard position.count >= 2 else { continue }
                curve.append(CGPoint(
                    x: 0.5 + position[0] / Double(max(composition.width, 1)),
                    y: 0.5 + position[1] / Double(max(composition.height, 1))
                ))
            }
        }
        return curve
    }

    private var selectedMotionPathCurrentPosition: CGPoint? {
        guard let composition = activeComposition,
              let layerID = selectedAssetID,
              let layer = composition.layers.first(where: { $0.id == layerID }),
              selectedMotionPathPoints.count > 1 else { return nil }
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame)
        let position = TimelineGraphEngine.evaluate(
            keyframes: layer.keyframes,
            property: "position",
            at: localFrame,
            fallback: [layer.transform.positionX, layer.transform.positionY]
        )
        guard position.count >= 2 else { return nil }
        return CGPoint(
            x: 0.5 + position[0] / Double(max(composition.width, 1)),
            y: 0.5 + position[1] / Double(max(composition.height, 1))
        )
    }

    private func updateSelectedMotionPathHandle(
        _ id: UUID,
        kind: EditorMotionPathHandle,
        position: CGPoint
    ) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerID = selectedAssetID,
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == layerID || $0.sourceMediaID == layerID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]),
              let keyframeIndex = project.compositions[compositionIndex].layers[layerIndex].keyframes.firstIndex(where: {
                  $0.id == id && $0.property == "position"
              }) else { return }
        let composition = project.compositions[compositionIndex]
        var layer = composition.layers[layerIndex]
        var keyframe = layer.keyframes[keyframeIndex]
        guard keyframe.values.count >= 2 else { return }
        let tangent = [
            (position.x - (0.5 + keyframe.values[0] / Double(max(composition.width, 1)))) * Double(composition.width),
            (position.y - (0.5 + keyframe.values[1] / Double(max(composition.height, 1)))) * Double(composition.height)
        ]
        let previousMode = keyframe.spatialBezierMode ?? .independent
        if kind == .incoming {
            keyframe.spatialInTangent = tangent
        } else {
            keyframe.spatialOutTangent = tangent
        }
        if previousMode == .continuous {
            let opposite = kind == .incoming ? keyframe.spatialOutTangent : keyframe.spatialInTangent
            let oppositeLength = sqrt((opposite ?? []).reduce(0) { $0 + $1 * $1 })
            let editedLength = sqrt(tangent.reduce(0) { $0 + $1 * $1 })
            let linkedLength = oppositeLength > 0 ? oppositeLength : editedLength
            if editedLength > 0 {
                let linked = tangent.map { -$0 / editedLength * linkedLength }
                if kind == .incoming {
                    keyframe.spatialOutTangent = linked
                } else {
                    keyframe.spatialInTangent = linked
                }
            }
            keyframe.spatialBezierMode = .continuous
        } else {
            keyframe.spatialBezierMode = .independent
        }
        layer.keyframes[keyframeIndex] = keyframe
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func updateSelectedMotionPathPoint(_ id: UUID, position: CGPoint) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerID = selectedAssetID,
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == layerID || $0.sourceMediaID == layerID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]),
              let keyframeIndex = project.compositions[compositionIndex].layers[layerIndex].keyframes.firstIndex(where: {
                  $0.id == id && $0.property == "position"
              }) else { return }
        let composition = project.compositions[compositionIndex]
        var layer = composition.layers[layerIndex]
        var keyframe = layer.keyframes[keyframeIndex]
        if keyframe.values.count < 2 {
            keyframe.values.append(contentsOf: repeatElement(0, count: 2 - keyframe.values.count))
        }
        keyframe.values[0] = (position.x - 0.5) * Double(composition.width)
        keyframe.values[1] = (position.y - 0.5) * Double(composition.height)
        layer.keyframes[keyframeIndex] = keyframe
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }


    private var selectedLayerCanEdit: Bool {
        guard let composition = activeComposition,
              let selectedID = selectedAssetID,
              let layer = composition.layers.first(where: { $0.id == selectedID || $0.sourceMediaID == selectedID }) else { return false }
        return TimelineFrameScheduler.canEditLayer(layer.id, in: composition)
    }

    private var soloLayerID: UUID? { nil }
    private var hiddenLayerID: UUID? { layerHidden ? selectedAssetID : nil }
    private var hasMarkerAtPlayhead: Bool { project.markers.contains { $0.frame == currentFrame } }
    private var previewQualityDisplayName: String {
        if previewQuality == "Auto", let frame = previewFrameStore.frame {
            let longestEdge = max(CVPixelBufferGetWidth(frame.pixelBuffer), CVPixelBufferGetHeight(frame.pixelBuffer))
            return "AUTO · \(longestEdge)P"
        }
        return previewQuality == "1/16" ? "SIXTEENTH" : previewQuality.uppercased()
    }
    private var timelineDuration: Double {
        let minimumFrames = activeComposition?.id == project.rootCompositionID
            ? TimelineTimebase.frame(for: project.duration, frameRate: activeComposition?.frameRate ?? project.frameRate)
            : 1
        let frames = activeComposition.map {
            TimelineEngine.timelineDurationFrames(for: $0, minimumFrames: minimumFrames)
        } ?? max(project.clips.map(\.endFrame).max() ?? 0, 1)
        return TimelineTimebase.seconds(for: frames, frameRate: activeComposition?.frameRate ?? project.frameRate)
    }

    private var selectedTimelineClips: [TimelineClip] {
        guard let selectedAssetID else { return [] }
        if let layer = selectedTimelineLayer {
            return layer.clips
        }
        return project.clips.filter { $0.mediaID == selectedAssetID }
    }

    private var selectedURL: URL? {
        guard let selectedAsset else { return nil }
        switch selectedAsset.kind {
        case .video, .image, .audio:
            guard let source = project.media.first(where: { $0.id == selectedAsset.id }) else { return nil }
            return try? repository.mediaURL(for: source, projectID: project.id)
        default:
            return nil
        }
    }

    private var workspaceBase: some View {
        GeometryReader { geometry in
            AnyView(workspaceLayout(geometry: geometry))
        }
        .background(FlowTheme.background.ignoresSafeArea())
        .modifier(EditorProjectChangeObserver(project: project, action: handleProjectHistoryChange))
        .onChange(of: showingGraphEditor) { isShowing in
            if isShowing {
                beginGraphKeyframeEdit()
            } else {
                cancelGraphKeyframeEdit()
            }
        }
        .task(id: activeCompositionPreviewRequestKey) {
            scheduleActiveCompositionPreviewFrameLoad()
        }
    }

    private var workspaceSheetGroupOne: some View {
        AnyView(workspaceBase
        .fullScreenCover(isPresented: $showingFullscreenComposition, onDismiss: {
            previewFullscreenMode = .off
            requestPreviewOrientation(UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait)
        }) {
            fullscreenCompositionPreview
        }
        .sheet(isPresented: $showingSettings, onDismiss: { store.save(project) }) {
            projectSettingsSheet
        }
        .sheet(isPresented: $showingShapePicker) {
            ShapePickerPanel(onSelect: addShapeLayer)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingElementsPanel) {
            elementsSheet
        }
        .sheet(isPresented: $showingVectorDrawing) {
            vectorDrawingSheet
        }
        )
    }

    private var workspaceSheetGroupTwo: some View {
        AnyView(workspaceSheetGroupOne
.sheet(item: $mediaInformationAsset) { asset in
            MediaInformationPanel(
            asset: asset,
            url: project.media.first(where: { $0.id == asset.id })
            .flatMap { try? repository.mediaURL(for: $0, projectID: project.id) }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingPresetSettings) {
            if let layer = selectedTimelineLayer {
                LayerPresetPanel(layer: layer, onApply: applyLayerPreset)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        )
    }

    private var workspaceSheetGroupThree: some View {
        AnyView(workspaceSheetGroupTwo
.sheet(isPresented: $showingExportSheet) {
            if let composition = activeComposition {
                CompositionExportPanel(
                project: project,
                composition: composition,
                repository: repository,
                service: exportService,
                queueService: renderQueueService
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showingMore) {
            moreToolsSheet
        })
    }
    private var importStatusOverlay: some View {
        Group {
            if isImportingMedia {
                HStack(spacing: 10) {
                    ProgressView().tint(FlowTheme.accent)
                    Text(importProgress?.message ?? "Importing media…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FlowTheme.primaryText)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 14)
                .padding(.top, 8)
            } else if !failedImportURLs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(failedImportURLs, id: \.absoluteString) { url in
                        Button("Retry \(url.lastPathComponent)") { importMediaURLs([url]) }
                        .font(.system(size: 11, weight: .semibold))
                    }
                }
                .padding(10)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .padding(.top, 8)
            }
        }
    }

    var body: some View {
        AnyView(
        AnyView(workspaceSheetGroupThree
        .overlay(alignment: .top) { importStatusOverlay }
        .confirmationDialog("Duplicate media detected", isPresented: $showingDuplicateImportDialog, titleVisibility: .visible) {
            Button("Reuse existing asset") { resolveNextDuplicate(.reuse) }
            Button("Import as new copy") { resolveNextDuplicate(.importAsNew) }
            Button("Cancel", role: .cancel) {
                pendingImportDuplicates.removeAll()
                pendingReplacementAsset = nil
                replaceTargetID = nil
                if failedImportURLs.isEmpty { cleanupTemporaryImports() }
            }
        } message: {
            if let duplicate = pendingImportDuplicates.first {
                Text("\(duplicate.sourceURL.lastPathComponent) matches existing asset \(duplicate.existingAsset.originalName).")
            }
        }
        .toolbar(.hidden, for: .navigationBar))
        .onChange(of: project.markers.map(\.id)) { markerIDs in
            if let selectedTimelineMarkerID, !markerIDs.contains(selectedTimelineMarkerID) {
                self.selectedTimelineMarkerID = nil
            }
            if let editingMarker, !markerIDs.contains(editingMarker.id) {
                self.editingMarker = nil
            }
        }
        .sheet(item: $editingMarker) { marker in
            TimelineMarkerEditorPanel(
                marker: marker,
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                currentFrame: currentFrame,
                onSave: saveMarker,
                onDelete: deleteMarker,
                onCopy: { markerClipboard = $0 },
                onPaste: pasteMarker,
                canPaste: markerClipboard != nil
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }

        .alert(Text(isRenamingLayer ? "Rename Layer" : "Rename Project"), isPresented: $showingRename) {
            TextField(isRenamingLayer ? "Layer name" : "Project name", text: $renameValue)
            Button("Cancel", role: .cancel) { isRenamingLayer = false }
            Button("Save", action: saveRename)
        } message: {
            Text(isRenamingLayer ? "Choose a name for this layer." : "Choose a name for this composition.")
        }
        .alert("Flow Editor", isPresented: $showingNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice)
        }
        .tint(FlowTheme.accent)
        .buttonStyle(FlowEditorControlButtonStyle())
        )
    }


    private func workspaceLayout(geometry: GeometryProxy) -> some View {
        let panelHeight = editorPanelHeight(for: geometry)
        return ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if timelineWorkspaceMode == .fullScreen {
                    timelineHeader
                    timelinePanel
                } else {
                    header
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("editor.workspace.header")
                    GeometryReader { workspaceGeometry in
                        compactWorkspace(geometry: workspaceGeometry)
                    }
                }

                bottomDock
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .opacity(isPropertyPanelPresented ? 0 : 1)
                    .allowsHitTesting(!isPropertyPanelPresented)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("editor.bottomDock")
                    .accessibilityHidden(isPropertyPanelPresented)
            }
            .padding(.bottom, 8)

            if isPropertyPanelPresented {
                propertyPanelOverlay
                    .frame(maxWidth: min(geometry.size.width, 760))
                    .frame(maxWidth: .infinity)
                    .frame(height: panelHeight, alignment: .top)
                    .background(FlowTheme.background)
                    .clipped()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .background(FlowTheme.background)
        .animation(.easeOut(duration: 0.18), value: isPropertyPanelPresented)
        .animation(.easeInOut(duration: 0.2), value: timelineWorkspaceMode)
        .onAppear {
            prepareWorkspace()
            refreshTimelineCacheCoverage()
            if project.previewSettings.useVideoProxies { generateMissingPreviewProxies(for: project.media) }
        }
        .onChange(of: selectedAssetID, perform: handleSelectionChange)
        .onChange(of: selectedAssetIDs) { ids in
            if !ids.isEmpty { isPreviewNavigationEnabled = false }
        }
        .onChange(of: layerHidden) { _ in
            refreshCompositionPreview(idle: false)
            refreshAudioMix()
        }
        .onChange(of: project.previewSettings.quality) { previewQuality = $0 }
        .onChange(of: exportService.isExporting) { isExporting in
            if !isExporting { schedulePrecompositionPrefetch() }
        }
        .onChange(of: project.previewSettings.useVideoProxies) { enabled in
            Task {
                for asset in project.media where asset.kind == .video {
                    await previewCache.invalidateMediaFrames(projectID: project.id, mediaID: asset.id)
                }
            }
            if enabled { generateMissingPreviewProxies(for: project.media) }
            else {
                previewProxyTask?.cancel()
                previewProxyQueue.removeAll()
            }
            refreshCompositionPreview(idle: false)
        }
         .overlay(alignment: .topLeading) {
             CompositionPlaybackObserverView(
                 state: playbackDriver.state,
                 onFrame: handlePlaybackFrameChange,
                 onStateChange: handlePlaybackStateChange
             )
         }
        .onChange(of: loopEnabled) { playbackDriver.setLoopEnabled($0) }
        .onChange(of: timelineViewport.centerTime) { centerTime in
            guard !isPlaying, !isScrubbingPreview, timelineViewport.followMode == .off else { return }
            let frameRate = activeComposition?.frameRate ?? project.frameRate
            currentTime = TimelineTimebase.seconds(
                for: TimelineTimebase.frame(for: centerTime, frameRate: frameRate),
                frameRate: frameRate
            )
        }
        .onChange(of: project) { updatedProject in
            projectAutosaveTask?.cancel()
            projectAutosaveTask = Task { @MainActor in
                do {
                    try await Task.sleep(nanoseconds: 350_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                store.save(updatedProject)
                projectAutosaveTask = nil
            }
        }
        .onChange(of: project.media) { media in
            handleMediaChange(media)
            refreshAudioMix()
        }
        .onChange(of: project.compositions) { _ in
            compositionSideEffectTask?.cancel()
            compositionSideEffectTask = Task { @MainActor in
                do {
                    try await Task.sleep(nanoseconds: 180_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                refreshAudioMix()
                refreshTimelineCacheCoverage()
                compositionSideEffectTask = nil
            }
        }
        .onChange(of: playbackClockConfiguration) { _ in configurePlaybackClock() }
        .onChange(of: activeCompositionID) { _ in
            configurePlaybackClock()
            refreshAudioMix()
        }
        .onChange(of: selectedPhotoItems, perform: handleSelectedPhotoItems)
        .onDisappear(perform: closeWorkspace)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            MemoryPressureMonitor.shared.handleUIKitMemoryWarning()
        }
        .onAppear { loadAudioWaveforms() }
        .onChange(of: project.media) { _ in
            for task in waveformTasks.values { task.cancel() }
            waveformTasks.removeAll()
            waveformTaskTokens.removeAll()
            audioWaveforms.removeAll()
            loadAudioWaveforms()
        }
        .onChange(of: activeCompositionID) { _ in loadAudioWaveforms() }
        .onChange(of: scenePhase, perform: handleScenePhase)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification), perform: handleAudioSessionInterruption)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification), perform: handleAudioRouteChange)
        .onChange(of: cacheFramesWhenIdle, perform: handleCacheSettingChange)
        .onChange(of: diskCacheEnabled, perform: handleDiskCacheSettingChange)
        .photosPicker(isPresented: $showingPhotosPicker, selection: $selectedPhotoItems, maxSelectionCount: 20, matching: .any(of: [.images, .videos]))
        .confirmationDialog("Import Media From", isPresented: $showingImportSourceDialog, titleVisibility: .visible) {
            Button("Photos") { showingPhotosPicker = true }
            Button("Files") { startImport(.media) }
            Button("Cancel", role: .cancel) { replaceTargetID = nil }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: importMode == .audio ? [.audio] : [.movie, .video, .image, .audio],
            allowsMultipleSelection: replaceTargetID == nil,
            onCompletion: handleImportResult
        )
    }

    private func workspaceMetrics(for geometry: GeometryProxy) -> EditorWorkspaceLayoutMetrics {
        let workspaceHeight = max(geometry.size.height, 0)
        return EditorWorkspaceLayoutMetrics(
            workspaceHeight: workspaceHeight,
            isCompactViewport: workspaceHeight < 500,
            requestedTimelineHeight: compactTimelineHeight,
            preferredTimelineFraction: timelineWorkspaceMode == .expanded ? 0.42 : 0.40,
            targetPreviewReduction: 0.30
        )
    }

    private func compactWorkspace(geometry: GeometryProxy) -> some View {
        let metrics = workspaceMetrics(for: geometry)
        return TimelineResizableWorkspace(
            initialHeight: metrics.timelineHeight,
            minimumHeight: metrics.minimumTimelineHeight,
            maximumHeight: metrics.maximumTimelineHeight,
            previewMinimumHeight: metrics.previewMinimumHeight,
            onHeightCommit: { compactTimelineHeight = $0 }
        ) {
            preview
        } transport: {
            transport
        } header: {
            timelineHeader
        } timeline: {
            timelinePanel
        }
    }

    private func prepareWorkspace() {
        activateAudioSession()
        activeCompositionID = project.rootCompositionID
        previewCache.configure(projectID: project.id, diskCacheEnabled: diskCacheEnabled)
        registerMemoryPressureResources()
        ensureTimelineClips()
        restoreWorkspaceSession()
        configurePlayer()
        refreshAudioMix()
        inspectMediaDurations(project.media)
        schedulePrecompositionPrefetch(idle: false)
    }

    private var workspaceSessionDefaultsKey: String {
        "flow.editor.session.\(project.id.uuidString)"
    }

    private func saveWorkspaceSession() {
        let snapshot = EditorWorkspaceSessionState(
            projectID: project.id,
            activeCompositionID: activeCompositionID,
            selectedAssetID: selectedAssetID,
            selectedAssetIDs: selectedAssetIDs,
            selectedClipID: selectedTimelineClipID,
            currentTime: currentTime,
            timelineViewport: timelineViewport,
            previewScale: compositionScale,
            previewScaleMode: compositionPreviewScaleMode.rawValue,
            previewPanOffset: compositionPreviewPanOffset,
            selectedTool: selectedTool.rawValue,
            workspaceMode: timelineWorkspaceMode.rawValue,
            activePanel: activeWorkspacePanelKey
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: workspaceSessionDefaultsKey)
    }

    private var activeWorkspacePanelKey: String {
        if showingEffectsPanel { return "effects" }
        if showingGraphEditor { return "graph" }
        if showingTransformSettings { return "transform" }
        if showingShapeSettings { return "shape" }
        if showingTextSettings { return "text" }
        if showingAppearanceSettings { return "appearance" }
        if showingBlendSettings { return "blend" }
        if showingAudioSettings { return "audio" }
        if showingSpeedSettings { return "speed" }
        if showingTimeRemapEditor { return "timeRemap" }
        if showingPresetSettings { return "presets" }
        return "none"
    }

    private func restoreWorkspacePanel(_ key: String) {
        closePropertyPanels()
        guard key == "none" || key == "presets" || selectedAssetID != nil else { return }
        switch key {
        case "effects": showingEffectsPanel = true
        case "graph":
            beginGraphKeyframeEdit()
            showingGraphEditor = true
        case "transform": showingTransformSettings = true
        case "shape": showingShapeSettings = true
        case "text": showingTextSettings = true
        case "appearance": showingAppearanceSettings = true
        case "blend": showingBlendSettings = true
        case "audio": showingAudioSettings = true
        case "speed": showingSpeedSettings = true
        case "timeRemap": showingTimeRemapEditor = true
        case "presets": showingPresetSettings = true
        default: break
        }
    }

    private func restoreWorkspaceSession() {
        guard let data = UserDefaults.standard.data(forKey: workspaceSessionDefaultsKey),
              let snapshot = try? JSONDecoder().decode(EditorWorkspaceSessionState.self, from: data),
              snapshot.projectID == project.id else { return }

        let composition = project.compositions.first(where: { $0.id == snapshot.activeCompositionID })
            ?? project.compositions.first(where: { $0.id == project.rootCompositionID })
        activeCompositionID = composition?.id

        let validLayerIDs = Set((composition?.layers ?? []).flatMap { layer in
            [layer.id, layer.sourceMediaID].compactMap { $0 }
        })
        selectedAssetID = snapshot.selectedAssetID.flatMap { validLayerIDs.contains($0) ? $0 : nil }
        selectedAssetIDs = Set(snapshot.selectedAssetIDs.filter(validLayerIDs.contains))
        if let selectedAssetID, !selectedAssetIDs.isEmpty, !selectedAssetIDs.contains(selectedAssetID) {
            self.selectedAssetID = selectedAssetIDs.first
        }
        selectedTimelineClipID = snapshot.selectedClipID.flatMap { clipID in
            timelineClips.contains(where: { $0.id == clipID }) ? clipID : nil
        }

        let frameRate = activeComposition?.frameRate ?? project.frameRate
        let maximumTime = max(timelineDuration, 0)
        currentTime = min(max(snapshot.currentTime.isFinite ? snapshot.currentTime : 0, 0), maximumTime)
        timelineViewport = TimelineViewportModel(
            centerTime: snapshot.timelineOffset,
            zoomScale: snapshot.timelineZoomScale,
            playheadFrame: TimelineTimebase.frame(for: currentTime, frameRate: frameRate),
            followMode: snapshot.timelineFollowMode
        )
        compositionScale = min(max(snapshot.previewScale.isFinite ? snapshot.previewScale : 1, 0.1), 8)
        compositionPreviewScaleMode = EditorPreviewScaleMode(rawValue: snapshot.previewScaleMode) ?? .fit
        compositionPreviewPanOffset = CGSize(
            width: CGFloat(snapshot.previewPanX.isFinite ? snapshot.previewPanX : 0),
            height: CGFloat(snapshot.previewPanY.isFinite ? snapshot.previewPanY : 0)
        )
        selectedTool = EditorTool(rawValue: snapshot.selectedTool) ?? .select
        timelineWorkspaceMode = TimelineWorkspaceMode(rawValue: snapshot.workspaceMode) ?? .compact
        restoreWorkspacePanel(snapshot.activePanel)
    }

    private func registerMemoryPressureResources() {
        guard memoryPressureRegistration == nil else { return }

        let monitor = MemoryPressureMonitor.shared
        let previewFrames = previewCache
        let decodedFrames = frameCache
        let compositor = frameCompositor
        let previewPump = compositionPreviewPump

        memoryPressureRegistration = monitor.register(MemoryPressureParticipant(
            applyBudgets: { budgets in
                previewFrames.updateMemoryBudget(bytes: budgets.previewFrameBytes)
                let perDecoderBudget = max(budgets.decodedFrameBytes / 2, 1 * 1_024 * 1_024)
                decodedFrames.updateMemoryBudget(bytes: perDecoderBudget)
                Task { await compositor.videoFrameDecoder.trimMemory(to: perDecoderBudget) }
                compositor.updateMemoryBudget(metalPoolBytes: budgets.metalTextureBytes)
            },
            handleWarning: {
                previewFrames.cancelPrefetch()
                previewFrames.trimMemory(to: monitor.currentBudgets.previewFrameBytes, reason: .memoryWarning)
                let perDecoderBudget = max(monitor.currentBudgets.decodedFrameBytes / 2, 1 * 1_024 * 1_024)
                decodedFrames.trimMemory(to: perDecoderBudget)
                compositor.reduceForMemoryPressure(
                    metalPoolBytes: monitor.currentBudgets.metalTextureBytes,
                    decodedFrameBytes: perDecoderBudget
                )
            },
            handleCritical: {
                previewPump.cancelAll()
                compositor.cancelActiveRender()
                previewFrames.cancelPrefetch()
                previewFrames.trimMemory(
                    to: max(monitor.currentBudgets.previewFrameBytes / 4, 2 * 1_024 * 1_024),
                    reason: .criticalPressure
                )
                let perDecoderBudget = max(monitor.currentBudgets.decodedFrameBytes / 8, 1 * 1_024 * 1_024)
                decodedFrames.trimMemory(to: perDecoderBudget)
                compositor.reduceForMemoryPressure(
                    metalPoolBytes: max(monitor.currentBudgets.metalTextureBytes / 4, 2 * 1_024 * 1_024),
                    decodedFrameBytes: perDecoderBudget
                )
            },
            prepareForExport: {
                previewPump.cancelAll()
                compositor.cancelActiveRender()
                previewFrames.cancelPrefetch()
                previewFrames.updateMemoryBudget(bytes: 4 * 1_024 * 1_024)
                previewFrames.trimMemory(to: 4 * 1_024 * 1_024, reason: .export)
                decodedFrames.updateMemoryBudget(bytes: 2 * 1_024 * 1_024)
                decodedFrames.trimMemory(to: 2 * 1_024 * 1_024)
                Task { await compositor.videoFrameDecoder.trimMemory(to: 2 * 1_024 * 1_024) }
                compositor.updateMemoryBudget(metalPoolBytes: 4 * 1_024 * 1_024)
            },
            restoreAfterExport: {
                previewFrames.updateMemoryBudget(bytes: monitor.currentBudgets.previewFrameBytes)
                let perDecoderBudget = max(monitor.currentBudgets.decodedFrameBytes / 2, 1 * 1_024 * 1_024)
                decodedFrames.updateMemoryBudget(bytes: perDecoderBudget)
                Task { await compositor.videoFrameDecoder.trimMemory(to: perDecoderBudget) }
                compositor.updateMemoryBudget(metalPoolBytes: monitor.currentBudgets.metalTextureBytes)
            },
            purgePreviewCaches: {
                previewPump.cancelAll()
                compositor.cancelActiveRender()
                previewFrames.cancelPrefetch()
                previewFrames.clearMemory()
                decodedFrames.removeAll()
                compositor.releaseResources()
            },
            purgeAllCaches: {
                previewPump.cancelAll()
                compositor.cancelActiveRender()
                previewFrames.cancelPrefetch()
                previewFrames.clearMemory()
                decodedFrames.removeAll()
                compositor.releaseResources()
                await previewFrames.clearAll()
            },
            cacheUsage: {
                MemoryCacheUsage(
                    previewFrameBytes: previewFrames.memoryCostBytes,
                    decodedFrameBytes: decodedFrames.memoryCostBytes + PreviewPerformanceMetrics.shared.decoderRingBytes,
                    metalTextureBytes: compositor.pooledMetalTextureBytes
                )
            }
        ))
    }

    private func handleSelectionChange(_ selectedID: UUID?) {
        configurePlayer()
        isPreviewNavigationEnabled = false
        layerHidden = false
        showKeyframeTracks = false
        layerDockExpanded = false
    }

    private func updateTimelineLayer(_ id: UUID, mutation: (inout TimelineLayer) -> Void, refreshAudio: Bool = false) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        var updatedProject = project
        guard TimelineWorkspaceCommandService.updateLayer(
            project: &updatedProject,
            compositionID: compositionID,
            layerID: id,
            mutation: mutation
        ) else { return }
        project = updatedProject
        store.save(project)
        if refreshAudio { refreshAudioMix() }
        refreshCompositionPreview(idle: false)
    }

    private func setSelectedLayerVisible(_ isVisible: Bool) {
        guard let selectedAssetID else { return }
        setTimelineLayerVisible(selectedAssetID, isVisible)
    }

    private func setTimelineLayerVisible(_ id: UUID, _ isVisible: Bool) {
        updateTimelineLayer(id, mutation: { $0.isVisible = isVisible }, refreshAudio: true)
    }

    private func setSelectedLayerSolo(_ isSolo: Bool) {
        guard let selectedAssetID else { return }
        setTimelineLayerSolo(selectedAssetID, isSolo)
    }

    private func setTimelineLayerSolo(_ id: UUID, _ isSolo: Bool) {
        updateTimelineLayer(id, mutation: { $0.isSolo = isSolo ? true : nil }, refreshAudio: true)
    }

    private func setSelectedLayerLocked(_ isLocked: Bool) {
        guard let selectedAssetID else { return }
        setTimelineLayerLocked(selectedAssetID, isLocked)
    }

    private func setTimelineLayerLocked(_ id: UUID, _ isLocked: Bool) {
        updateTimelineLayer(id) { $0.isLocked = isLocked }
    }

    private func setTimelineAudioMuted(_ id: UUID, _ isMuted: Bool) {
        updateTimelineLayer(id, mutation: {
            var settings = $0.audioSettings ?? TimelineAudioSettings()
            settings.isMuted = isMuted
            $0.audioSettings = settings
        }, refreshAudio: true)
    }

    private func handleMediaChange(_ media: [MediaAsset]) {
        ensureTimelineClips()
        let availableIDs = Set(timelineMedia.map(\.id))
        selectedAssetIDs = Set(selectedAssetIDs.filter { availableIDs.contains($0) })
        if let selectedAssetID = selectedAssetID, !availableIDs.contains(selectedAssetID) {
            self.selectedAssetID = primarySelectedAssetID
        }
        inspectMediaDurations(media)
    }

    private func handleSelectedPhotoItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        importPhotos(items)
    }

    private func closeWorkspace() {
        saveWorkspaceSession()
        projectAutosaveTask?.cancel()
        commitPendingHistoryTransaction()
        historyCommitTask?.cancel()
        projectAutosaveTask = nil
        compositionSideEffectTask?.cancel()
        compositionSideEffectTask = nil
        store.save(project)
        MemoryPressureMonitor.shared.unregister(memoryPressureRegistration)
        memoryPressureRegistration = nil
        Task { await store.flushPendingSaves(project) }
        playbackDriver.stop()
        audioMixTask?.cancel()
        audioMixTask = nil
        audioExtractionTask?.cancel()
        audioExtractionTask = nil
        audioExtractionGeneration = UUID()
        for task in waveformTasks.values { task.cancel() }
        waveformTasks.removeAll()
        waveformTaskTokens.removeAll()
        audioWaveforms.removeAll()
        audioMixGeneration = UUID()
        audioMixSignature = nil
        audioMixPendingSignature = nil
        audioMixPlayer?.pause()
        audioMixPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        videoOutput = nil
        playerGeneration = UUID()
        compositionPreviewPump.cancelAll()
        previewProxyTask?.cancel()
        previewProxyTask = nil
        previewProxyTaskID = nil
        previewProxyQueue.removeAll()
        generatingPreviewProxyIDs.removeAll()
        frameCompositor.releaseResources()
        player?.pause()
        removeLoopObserver()
        cancelCompositionPrefetch()
        frameCache.removeAll()
        previewCache.close(projectID: project.id)
    }

    private func activateAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            notice = "Audio session could not be activated: \(error.localizedDescription)"
            showingNotice = true
        }
    }

    private func handleAudioSessionInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        switch type {
        case .began:
            shouldResumeAfterAudioInterruption = playbackDriver.isPlaying
            playbackDriver.pause()
        case .ended:
            let rawOptions = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            if shouldResumeAfterAudioInterruption && options.contains(.shouldResume) {
                activateAudioSession()
                playbackDriver.play()
            }
            shouldResumeAfterAudioInterruption = false
        @unknown default:
            shouldResumeAfterAudioInterruption = false
        }
    }

    private func handleAudioRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let rawReason = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
        if reason == .oldDeviceUnavailable && playbackDriver.isPlaying {
            playbackDriver.pause()
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        if phase == .inactive {
            if isTimelineGestureTransactionActive {
                cancelPendingHistoryTransaction()
            } else {
                commitPendingHistoryTransaction()
            }
            saveWorkspaceSession()
            projectAutosaveTask?.cancel()
            projectAutosaveTask = nil
            compositionSideEffectTask?.cancel()
            compositionSideEffectTask = nil
            store.save(project)
            Task { @MainActor in
                await store.flushPendingSaves(project)
            }
        } else if phase == .background {
            if isTimelineGestureTransactionActive {
                cancelPendingHistoryTransaction()
            } else {
                commitPendingHistoryTransaction()
            }
            saveWorkspaceSession()
            projectAutosaveTask?.cancel()
            projectAutosaveTask = nil
            compositionSideEffectTask?.cancel()
            compositionSideEffectTask = nil
            store.save(project)
            let backgroundTaskID = UIApplication.shared.beginBackgroundTask(
                withName: "FlowProjectAutosave",
                expirationHandler: nil
            )
            Task { @MainActor in
                await store.flushPendingSaves(project)
                if backgroundTaskID != .invalid {
                    UIApplication.shared.endBackgroundTask(backgroundTaskID)
                }
            }
            playbackDriver.pause()
            compositionPreviewPump.cancelAll()
            frameCompositor.cancelActiveRender()
            audioMixPlayer?.pause()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            frameCompositor.releaseResources()
            compositionPrefetchTask?.cancel()
            compositionPrefetchTask = nil
            pendingCompositionPrefetchFrame = nil
            frameCache.removeAll()
            previewCache.clearMemory()
            for task in waveformTasks.values { task.cancel() }
            waveformTasks.removeAll()
            waveformTaskTokens.removeAll()
        } else if phase == .active {
            activateAudioSession()
            loadAudioWaveforms()
            schedulePrecompositionPrefetch()
        }
    }

    private func handleCacheSettingChange(_ enabled: Bool) {
        cancelCompositionPrefetch()
        if !enabled {
            previewCache.cancelPrefetch()
            scheduleActiveCompositionPreviewFrameLoad()
            return
        }
        schedulePrecompositionPrefetch(idle: true)
    }

    private func handleDiskCacheSettingChange(_ enabled: Bool) {
        previewCache.setDiskCacheEnabled(enabled)
        refreshTimelineCacheCoverage()
        if enabled && !playbackDriver.isPlaying {
            schedulePrecompositionPrefetch(idle: true)
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let targetID = replaceTargetID,
               let url = urls.first,
               let oldAsset = project.media.first(where: { $0.id == targetID }) {
                importMediaURLs([url], replacing: oldAsset)
            } else {
                importMediaURLs(urls)
            }
        case .failure(let error):
            replaceTargetID = nil
            store.lastError = "Import failed: \(error.localizedDescription)"
        }
    }

    private func importMediaURLs(_ urls: [URL], decisions: [URL: MediaImportDuplicateChoice] = [:], replacing oldAsset: MediaAsset? = nil, temporaryDirectories: [URL] = []) {
        guard !urls.isEmpty else { return }
        isImportingMedia = true
        failedImportURLs.removeAll(where: { urls.contains($0) })
        temporaryImportDirectories.append(contentsOf: temporaryDirectories)
        let replacementTarget = oldAsset ?? pendingReplacementAsset
        if let replacementTarget { pendingReplacementAsset = replacementTarget }
        Task { @MainActor in
            let targetCompositionID = activeCompositionID ?? project.rootCompositionID
            let result = await store.importMedia(
                from: urls,
                into: project,
                duplicateDecisions: decisions,
                startFrame: currentFrame,
                compositionID: targetCompositionID
            ) { progress in
                importProgress = progress
            }
            if let replacementTarget {
                await previewCache.invalidateMediaFrames(projectID: project.id, mediaID: replacementTarget.id)
                frameCompositor.invalidateMediaDimensions(for: replacementTarget.id)
                frameCache.removeAll()
            }
            project = result.project
            if project.previewSettings.useVideoProxies { generateMissingPreviewProxies(for: result.importedAssets + result.reusedAssets) }
            if let replacementTarget, let replacement = result.importedAssets.first ?? result.reusedAssets.first {
                if replacement.id != replacementTarget.id {
                    if copiedAsset?.relativePath == replacementTarget.relativePath { copiedAsset = nil }
                    project = store.removeMedia(replacementTarget, from: project)
                }
                selectedAssetID = replacement.id
                pendingReplacementAsset = nil
                replaceTargetID = nil
            } else if selectedAssetID == nil {
                selectedAssetID = result.importedAssets.first?.id ?? result.reusedAssets.first?.id
            }
            failedImportURLs = Array(result.failures.keys)
            if !result.failures.isEmpty {
                store.lastError = result.failures.map { "\($0.key.lastPathComponent): \($0.value)" }.sorted().joined(separator: "\n")
            }
            if !result.duplicates.isEmpty {
                pendingImportDuplicates.append(contentsOf: result.duplicates)
                showingDuplicateImportDialog = true
            }
            isImportingMedia = false
            importProgress = nil
            if pendingImportDuplicates.isEmpty && failedImportURLs.isEmpty { cleanupTemporaryImports() }
            refreshCompositionPreview(idle: false)
        }
    }


    private func generateMissingPreviewProxies(for assets: [MediaAsset]) {
        guard project.previewSettings.useVideoProxies else { return }
        let known = Set(previewProxyQueue.map(\.id)).union(generatingPreviewProxyIDs)
        previewProxyQueue.append(contentsOf: assets.filter { $0.kind == .video && $0.previewProxyPath == nil && !known.contains($0.id) })
        guard previewProxyTask == nil, !previewProxyQueue.isEmpty else { return }
        let projectID = project.id
        let taskID = UUID()
        previewProxyTaskID = taskID
        previewProxyTask = Task { @MainActor in
            defer {
                if previewProxyTaskID == taskID {
                    previewProxyTask = nil
                    previewProxyTaskID = nil
                    generatingPreviewProxyIDs.removeAll()
                    if project.previewSettings.useVideoProxies && !previewProxyQueue.isEmpty {
                        generateMissingPreviewProxies(for: previewProxyQueue)
                    }
                }
            }
            while !Task.isCancelled && !previewProxyQueue.isEmpty {
                let asset = previewProxyQueue.removeFirst()
                guard project.previewSettings.useVideoProxies, project.id == projectID,
                      project.media.contains(where: { $0.id == asset.id && $0.previewProxyPath == nil }) else { continue }
                generatingPreviewProxyIDs.insert(asset.id)
                do {
                    if let path = try await previewProxyService.makeProxy(for: asset, projectID: projectID, repository: repository),
                       !Task.isCancelled, let index = project.media.firstIndex(where: { $0.id == asset.id }) {
                        project.media[index].previewProxyPath = path
                        await previewCache.invalidateMediaFrames(projectID: projectID, mediaID: asset.id)
                        store.save(project)
                        refreshCompositionPreview(idle: false)
                    }
                } catch {
                    // Proxy creation is optional; original media remains the preview fallback.
                }
                generatingPreviewProxyIDs.remove(asset.id)
            }
        }
    }

    private func resolveNextDuplicate(_ choice: MediaImportDuplicateChoice) {
        guard !pendingImportDuplicates.isEmpty else { return }
        let duplicate = pendingImportDuplicates.removeFirst()
        importMediaURLs([duplicate.sourceURL], decisions: [duplicate.sourceURL: choice], replacing: pendingReplacementAsset)
        if !pendingImportDuplicates.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                showingDuplicateImportDialog = true
            }
        }
    }

    private func cleanupTemporaryImports() {
        for directory in temporaryImportDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryImportDirectories.removeAll()
    }

    private func setPreviewFullscreenMode(_ mode: CompositionPreviewFullscreenMode) {
        previewFullscreenMode = mode
        showingFullscreenComposition = mode != .off
        let targetMask = mode.orientationMask ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait)
        requestPreviewOrientation(targetMask)
    }

    private func requestPreviewOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }

    private var fullscreenCompositionPreview: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button { setPreviewFullscreenMode(.off) } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.white.opacity(0.10), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        Text("COMPOSITION PREVIEW").font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1.2).foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                    Menu {
                        ForEach(["Auto", "Full", "Half", "Quarter", "Eighth", "Sixteenth"], id: \.self) { quality in
                            Button(quality) {
                                previewQuality = quality
                                project.previewSettings.quality = quality
                                store.save(project)
                            }
                        }
                    } label: {
                        Text(previewQualityDisplayName)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(FlowTheme.accent)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(FlowTheme.accent.opacity(0.12), in: Capsule())
                    }
                }
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)

                Spacer(minLength: 8)
                EditorPreviewCanvas(
                    project: project,
                    selectedAsset: layerHidden ? nil : selectedAsset,
                    mediaURL: selectedURL,
                    player: player,
                    previewFrameStore: previewFrameStore,
                    compositionPreviewIdentityKey: activeCompositionPreviewIdentityKey,
                    frameRate: activeComposition?.frameRate ?? project.frameRate,
                    jitterScenario: activeCompositionPreviewJitterScenario,
                    cachedFrame: frameCache.pixelBuffer(for: frameCache.latestFrameIndex ?? currentFrame),
                    textStyle: selectedTimelineLayer?.textStyle,
                    isIsolatedLayerMode: false,
                    isolatedLayerName: selectedAsset?.originalName,
                    isCompositionRendering: activeComposition?.layers.isEmpty == false,
                    compositionWidth: activeComposition?.width ?? project.width,
                    compositionHeight: activeComposition?.height ?? project.height,
                    fitScale: 1,
                    scale: $compositionScale,
                    scaleMode: $compositionPreviewScaleMode,
                    panOffset: $compositionPreviewPanOffset,
                    isNavigationEnabled: isPreviewNavigationEnabled && selectedAssetID == nil && selectedAssetIDs.isEmpty,
                    isScaleLocked: project.previewSettings.lockCompositionScale,
                    showGrid: showGrid,
                    anchorPointCrosshair: anchorPointCrosshair,
                    transformOverlay: previewTransformOverlay,
                    onTransformOverlayChange: updateTransformFromPreviewOverlay,
                    motionPathPoints: selectedMotionPathPoints,
                    motionPathCurve: selectedMotionPathCurve,
                    motionPathCurrentPosition: selectedMotionPathCurrentPosition,
                    onMoveMotionPathPoint: updateSelectedMotionPathPoint,
                    onMoveMotionPathHandle: updateSelectedMotionPathHandle
                )
                .padding(.horizontal, 18)
                .frame(maxHeight: .infinity)
                Spacer(minLength: 12)

                VStack(spacing: 18) {
                    HStack(spacing: 28) {
                        Button { seekTimeline(to: max(playheadSeconds - 1, 0)) } label: {
                            Image(systemName: "gobackward.10").font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.82))
                        }
                        Button {
                            togglePlayback()
                        } label: {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 62, height: 62)
                                .background(FlowTheme.accent, in: Circle())
                                .shadow(color: FlowTheme.accent.opacity(0.28), radius: 18, y: 5)
                        }
                        .disabled(activeComposition == nil)
                        Button { seekTimeline(to: min(currentTime + 1, timelineDuration)) } label: {
                            Image(systemName: "goforward.10").font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.82))
                        }
                    }
                    VStack(spacing: 8) {
                        PlaybackScrubber(
                            currentTime: $currentTime,
                            playbackState: playbackDriver.state,
                            frameRate: activeComposition?.frameRate ?? project.frameRate,
                            duration: timelineDuration,
                            onEditingChanged: { editing in
                                if !editing { seekTimeline(to: currentTime) }
                            }
                        )
                        .tint(FlowTheme.accent)
                        HStack {
                            PlaybackTimecodeView(currentTime: currentTime, playbackState: playbackDriver.state, frameRate: activeComposition?.frameRate ?? project.frameRate)
                            Spacer()
                            Text(timecode(timelineDuration))
                        }
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.52))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .gesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if value.translation.height > 90 {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                            setPreviewFullscreenMode(.off)
                        }
                    }
                }
        )
    }

    private var projectSettingsSheet: some View {
        ProjectSettingsPanel(project: $project)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private var elementsSheet: some View {
        ElementsPanel(currentProjectID: project.id, onAdd: { source, name in
            guard let id = TimelineGraphEngine.addElement(to: &project, source: source, name: name, compositionID: activeCompositionID, atFrame: currentFrame) else { return }
            store.save(project)
            selectedAssetID = id
            selectedAssetIDs = [id]
            isSelectionMode = false
            refreshCompositionPreview(idle: false)
        }, onImportProject: { source, includeMedia in
            project = store.mergeProject(source, into: project, includeMedia: includeMedia, compositionID: activeCompositionID)
            selectedAssetID = nil
            selectedAssetIDs.removeAll()
            refreshCompositionPreview(idle: false)
        })
        .environmentObject(store)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var vectorDrawingSheet: some View {
        VectorDrawingPanel { points in
            guard let id = TimelineGraphEngine.addVectorPath(to: &project, points: points, compositionID: activeCompositionID, atFrame: currentFrame) else { return }
            store.save(project)
            selectedAssetID = id
            selectedAssetIDs = [id]
            isSelectionMode = false
            refreshCompositionPreview(idle: false)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var effectsSheet: some View {
        GeometryReader { geometry in
            ZStack {
                if let layer = selectedTimelineLayer {
                    EffectsPanel(
                        effects: layer.effects ?? [],
                        packageEffects: layer.packageEffects ?? [],
                        currentFrame: currentFrame,
                        frameRate: activeComposition?.frameRate ?? project.frameRate,
                        layerStartFrame: layer.startFrame,
                        viewport: $timelineViewport,
                        autoKeyframeEnabled: autoKeyframeEnabled,
                        onSeekFrame: { localFrame in
                            let fps = activeComposition?.frameRate ?? project.frameRate
                            seekTimeline(to: TimelineTimebase.seconds(for: TimelineKeyframeEditing.compositionFrame(localFrame: localFrame, layerStartFrame: layer.startFrame), frameRate: fps))
                        },
                        availableLayers: activeComposition?.layers ?? [],
                        project: project,
                        onChange: updateSelectedLayerEffects,
                        onPackageChange: updateSelectedLayerPackageEffects,
                        onPackageLibraryChanged: { frameCompositor.reloadInstalledEffectPackages() },
                        onAnchorPointChange: { anchorPointCrosshair = $0 },
                        onClose: {
                            showingEffectsPanel = false
                            anchorPointCrosshair = nil
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text("Select a layer to edit its effects.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                }
            }
            .frame(width: min(max(geometry.size.width - 24, 280), 560), height: geometry.size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FlowTheme.background.opacity(0.96))
        }
    }

    private var moreToolsSheet: some View {
        MoreEditorToolsPanel(
            onDrawPath: {
                showingMore = false
                showingVectorDrawing = true
            },
            onAddShape: { kind in
                addShapeLayer(kind)
                showingMore = false
            }
        )
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func saveRename() {
        let name = renameValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            if isRenamingLayer, let id = selectedAssetID,
               let index = project.media.firstIndex(where: { $0.id == id }) {
                project.media[index].originalName = name
            } else if !isRenamingLayer {
                project.name = name
            }
            store.save(project)
        }
        isRenamingLayer = false
    }

    @ViewBuilder
    private var header: some View {
        if selectedAssetIDs.count > 1 || isSelectionMode { multiSelectionHeader }
        else if selectedAsset == nil { compositionHeader }
        else { layerHeader }
    }


    private var multiSelectionHeader: some View {
        HStack(spacing: 8) {
            FlowCompactIconButton(symbol: "chevron.left", accessibilityLabel: "Back to composition", size: 36) {
                selectedAssetIDs.removeAll()
                selectedAssetID = nil
                isSelectionMode = false
            }
            Text("\(selectedAssetIDs.count) selected")
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            multiHeaderButton("square.stack.3d.up", "Precompose") {
                precomposeSelected(matteMode: nil, excludeTopLayer: false)
            }
            multiHeaderButton("trash", "Delete selected layers", destructive: true) {
                deleteSelectedLayers()
            }
            Menu {
                Button { duplicateSelectedLayers() } label: { Label("Duplicate Selected", systemImage: "plus.square.on.square") }
                Button { copySelectedLayer() } label: { Label("Copy Primary Layer", systemImage: "doc.on.doc") }
                Button { precomposeSelected(matteMode: .alpha, excludeTopLayer: false) } label: { Label("Precompose with Mask", systemImage: "rectangle.on.rectangle") }
                Button { precomposeSelected(matteMode: nil, excludeTopLayer: true) } label: { Label("Precompose Excluding Top Matte", systemImage: "rectangle.on.rectangle.slash") }
                Button { parentSelectedLayers() } label: { Label("Parent Selected Layers", systemImage: "point.3.connected.trianglepath.dotted") }
                Button { selectAllLayers() } label: { Label("Select All", systemImage: "checkmark.circle") }
                Button { invertLayerSelection() } label: { Label("Invert Selection", systemImage: "arrow.triangle.2.circlepath") }
                Button { clearLayerSelection() } label: { Label("Clear Selection", systemImage: "xmark.circle") }
                Button { groupSelectedLayers() } label: { Label("Group Selected Layers", systemImage: "folder.badge.plus") }
                Divider()
                Button { alignSelectedClips(edge: .left) } label: { Label("Align Left", systemImage: "align.horizontal.left") }
                Button { alignSelectedClips(edge: .center) } label: { Label("Align Center", systemImage: "align.horizontal.center") }
                Button { alignSelectedClips(edge: .right) } label: { Label("Align Right", systemImage: "align.horizontal.right") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 36)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("More multi-layer actions")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(FlowTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
    }

    private func multiHeaderButton(_ symbol: String, _ accessibility: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        FlowCompactIconButton(
            symbol: symbol,
            accessibilityLabel: accessibility,
            isDestructive: destructive,
            size: 36,
            action: action
        )
    }

    private var compositionHeader: some View {
        HStack(spacing: 7) {
            FlowCompactIconButton(symbol: "chevron.left", accessibilityLabel: "Back") {
                dismiss()
            }
            Button {
                renameValue = project.name
                showingRename = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .accessibilityIdentifier("editor.header.projectTitle")
                    ViewThatFits(in: .horizontal) {
                        Text("\(project.width) × \(project.height) · \(project.frameRate) FPS")
                        Text("\(project.width) × \(project.height)")
                        Text("\(project.frameRate) FPS")
                    }
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("editor.header.projectMetadata")
                }
                .foregroundStyle(FlowTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("Rename composition")
            .accessibilityIdentifier("editor.header.renameProject")
            Menu {
                Button {
                    renameValue = project.name
                    showingRename = true
                } label: {
                    Label("Rename Project", systemImage: "pencil")
                }
                Button {
                    compositionPreviewScaleMode = .fit
                    compositionScale = 1
                    compositionPreviewPanOffset = .zero
                    isPreviewNavigationEnabled = false
                } label: {
                    Label("Reset Preview to Fit", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .disabled(project.previewSettings.lockCompositionScale)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                    .frame(width: 36, height: 40)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Project actions")
            .accessibilityIdentifier("editor.header.projectActions")
            FlowCompactIconButton(symbol: "gearshape", accessibilityLabel: "Project settings") {
                showingSettings = true
            }
            .accessibilityIdentifier("editor.header.projectSettings")
            FlowCompactIconButton(symbol: "square.and.arrow.up", accessibilityLabel: "Render", isEmphasized: true) {
                showingExportSheet = true
            }
            .accessibilityIdentifier("editor.header.export")
        }
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, EditorWorkspaceLayoutMetrics.editorHeaderHorizontalPadding)
        .padding(.vertical, EditorWorkspaceLayoutMetrics.editorHeaderVerticalPadding)
        .frame(height: EditorWorkspaceLayoutMetrics.editorHeaderHeight)
        .background(FlowTheme.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(FlowTheme.separator).frame(height: 0.8)
        }
    }

    private var layerHeader: some View {
        HStack(spacing: 7) {
            FlowCompactIconButton(symbol: "chevron.left", accessibilityLabel: "Back to composition", size: 36) {
                selectedAssetID = nil
            }
            Button {
                renameValue = selectedAsset?.originalName ?? ""
                isRenamingLayer = true
                showingRename = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedAsset?.originalName ?? "Layer")
                        .font(.system(size: 11, weight: .bold)).lineLimit(1)
                    Text((selectedAsset?.kind.rawValue ?? "media").uppercased())
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("Rename layer")
            FlowCompactIconButton(symbol: "plus.circle", accessibilityLabel: "Select multiple layers", size: 36) {
                isSelectionMode = true
            }
            Menu {
                Button { createNullParentForSelectedLayer() } label: { Label("Create Null and Parent", systemImage: "point.3.connected.trianglepath.dotted") }
                Button { unparentSelectedLayers() } label: { Label("Unparent Layer", systemImage: "arrow.uturn.backward") }
                Button { ungroupSelectedLayers() } label: { Label("Ungroup", systemImage: "square.stack.3d.down.right") }
                    .disabled(selectedTimelineLayer?.source != .group)
            } label: {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .accessibilityLabel("Parenting")
            FlowCompactIconButton(symbol: "trash", accessibilityLabel: "Delete layer", isDestructive: true, size: 36) {
                deleteSelectedLayer()
            }
            Menu {
                Toggle("Lock Layer", isOn: Binding(
                    get: { selectedTimelineLayer?.isLocked ?? false },
                    set: setSelectedLayerLocked
                ))
                Toggle("Layer Visible", isOn: Binding(
                    get: { selectedTimelineLayer?.isVisible ?? true },
                    set: setSelectedLayerVisible
                ))
                Toggle("Preview Isolation", isOn: $layerHidden)
                Toggle("Solo", isOn: Binding(
                    get: { selectedTimelineLayer?.isSolo == true },
                    set: setSelectedLayerSolo
                ))
                Toggle("Show Keyframe Tracks", isOn: $showKeyframeTracks)
                Button {
                    closePropertyPanels()
                    beginGraphKeyframeEdit()
                    showingGraphEditor = true
                } label: {
                    Label("Graph Editor", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
                .disabled(selectedTimelineLayer?.displayKeyframes.isEmpty != false)
                Button {
                    closePropertyPanels()
                    showingTimeRemapEditor = true
                } label: { Label("Time Remapping", systemImage: "clock.arrow.2.circlepath") }
                    .disabled(selectedTimelineLayer?.source != .media)
                Divider()
                Button { duplicateSelectedLayer() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button { copySelectedLayer() } label: { Label("Copy Layer", systemImage: "doc.on.doc") }
                Button { pasteLayer() } label: { Label("Paste Layer", systemImage: "doc.on.clipboard") }.disabled(copiedAsset == nil)
                Button { copyStyle() } label: { Label("Copy Style", systemImage: "paintbrush.pointed") }
                Button { pasteStyle() } label: { Label("Paste Style", systemImage: "paintbrush") }.disabled(copiedStyleColor == nil)
                Divider()
                Button { moveSelectedLayer(by: 1) } label: { Label("Bring Forward", systemImage: "arrow.up") }
                Button { moveSelectedLayer(by: -1) } label: { Label("Bring Downward", systemImage: "arrow.down") }
                Menu {
                    ForEach(["Green", "Blue", "Purple", "Orange", "Red", "Yellow", "Grey"], id: \.self) { color in
                        Button {
                            if let id = selectedAssetID, let index = project.media.firstIndex(where: { $0.id == id }) {
                                project.media[index].labelColor = color
                                store.save(project)
                            }
                        } label: {
                            if selectedAsset?.labelColor == color { Label(color, systemImage: "checkmark") } else { Text(color) }
                        }
                    }
                } label: { Label("Label", systemImage: "tag") }
                Divider()
                Button { replaceSelectedMedia() } label: { Label("Replace Media", systemImage: "arrow.triangle.2.circlepath") }
                Button { showMediaInformation() } label: { Label("Media Information", systemImage: "info.circle") }
                Button {
                    if let selectedAsset { extractAudioFromSelectedVideo(selectedAsset) }
                } label: {
                    Label("Extract Audio", systemImage: "waveform.badge.plus")
                }
                .disabled(selectedAsset?.kind != .video)
                Button { pullSelectedClipsToPlayhead(preserveSpacing: false) } label: { Label("Pull Layer to Playhead", systemImage: "arrow.down.to.line") }
                Divider()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 36)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("Layer actions and settings")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(FlowTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
    }

    private var isPropertyPanelPresented: Bool {
        showingEffectsPanel || showingTransformSettings || showingShapeSettings || showingTextSettings ||
        showingAppearanceSettings || showingBlendSettings || showingGraphEditor ||
        showingAudioSettings || showingSpeedSettings || showingTimeRemapEditor
    }

    private func editorPanelHeight(for geometry: GeometryProxy) -> CGFloat {
        let hasSelectedLayer = selectedAssetID.flatMap { id in
            activeComposition?.layers.first(where: { $0.id == id })
        } != nil
        if !hasSelectedLayer {
            return min(max(geometry.size.height * 0.2, 140), 180)
        }
        if showingGraphEditor || showingEffectsPanel || showingTransformSettings {
            return min(max(geometry.size.height * 0.60, 320), min(520, geometry.size.height * 0.72))
        }
        return min(max(geometry.size.height * 0.42, 240), min(380, geometry.size.height * 0.58))
    }

    private var propertyInspectorTitle: String {
        if showingEffectsPanel { return "Effects" }
        if showingTransformSettings { return "Transform" }
        if showingShapeSettings { return "Shape" }
        if showingTextSettings { return "Text" }
        if showingAppearanceSettings || showingBlendSettings { return "Appearance" }
        if showingAudioSettings { return "Audio" }
        if showingSpeedSettings { return "Speed" }
        if showingTimeRemapEditor { return "Time Remapping" }
        if showingGraphEditor { return "Easing Curve" }
        return "Inspector"
    }

    private var propertyPanelOverlay: some View {
        VStack(spacing: 0) {
            if !showingGraphEditor {
                HStack(spacing: 8) {
                    Text(propertyInspectorTitle.uppercased())
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(FlowTheme.secondaryText)
                    Spacer()
                    Button(action: closePropertyPanels) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 28, height: 28)
                            .background(FlowTheme.elevated, in: Circle())
                    }
                    .accessibilityLabel("Close inspector")
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(FlowTheme.surface)
            }
            AnyView(propertyPanelContent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(FlowTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: showingGraphEditor ? 18 : 0, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            showingGraphEditor
                ? "editor.workspace.graphPanelHost"
                : showingTransformSettings
                    ? "editor.workspace.transformPanelHost"
                    : "editor.workspace.propertyPanelHost"
        )
    }

    @ViewBuilder
    private var propertyPanelContent: some View {
        if showingEffectsPanel {
            effectsSheet
        } else if showingAudioSettings {
            AudioLayerSettingsPanel(
                settings: selectedTimelineLayer?.audioSettings ?? TimelineAudioSettings(),
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                currentFrame: TimelineKeyframeEditing.localFrame(
                    compositionFrame: currentFrame,
                    layerStartFrame: selectedTimelineLayer?.startFrame ?? 0
                ),
                layerStartFrame: selectedTimelineLayer?.startFrame ?? 0,
                viewport: $timelineViewport,
                onSeekFrame: { localFrame in
                    let layerStart = selectedTimelineLayer?.startFrame ?? 0
                    let fps = activeComposition?.frameRate ?? project.frameRate
                    seekTimeline(to: TimelineTimebase.seconds(for: layerStart + localFrame, frameRate: fps))
                },
                onChange: updateSelectedLayerAudioSettings
            )
        } else if showingSpeedSettings {
            if let clip = selectedTimelineClips.first(where: { currentFrame >= $0.startFrame && currentFrame < $0.endFrame })
                ?? selectedTimelineClips.first {
                TimelineClipSpeedPanel(initialRate: clip.playbackRate, onChange: updateSelectedClipSpeed)
            } else {
                Text("Select a clip to edit playback speed.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if showingTimeRemapEditor, let layer = selectedTimelineLayer {
            let orderedClips = layer.clips.sorted { $0.startFrame < $1.startFrame }
            let firstClip = orderedClips.first
            let lastClip = orderedClips.last
            let sourceDuration = orderedClips.compactMap(\.sourceDurationFrames).max() ?? layer.durationFrames
            let startOffset = max(layer.startFrame - (firstClip?.startFrame ?? layer.startFrame), 0)
            let endOffset = lastClip.map { clip in
                let finalFrame = min(max(layer.endFrame - 1, clip.startFrame), clip.endFrame - 1)
                return max(finalFrame - clip.startFrame, 0)
            } ?? max(layer.durationFrames - 1, 0)
            TimelineTimeRemapPanel(
                durationFrames: max(layer.endFrame - layer.startFrame, layer.durationFrames),
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                layerStartFrame: layer.startFrame,
                viewport: $timelineViewport,
                onSeekFrame: { localFrame in
                    let fps = activeComposition?.frameRate ?? project.frameRate
                    seekTimeline(to: TimelineTimebase.seconds(for: TimelineKeyframeEditing.compositionFrame(localFrame: localFrame, layerStartFrame: layer.startFrame), frameRate: fps))
                },
                currentOutputFrame: TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame),
                currentSourceFrame: TimelineFrameScheduler.sourceFrame(for: layer, at: currentFrame) ?? 0,
                sourceDurationFrames: sourceDuration,
                defaultStartSourceFrame: firstClip?.sourceFrame(atDestinationOffset: startOffset) ?? 0,
                defaultEndSourceFrame: lastClip?.sourceFrame(atDestinationOffset: endOffset) ?? max(sourceDuration - 1, 0),
                keyframes: layer.timeRemapKeyframes,
                interpolation: layer.timeRemapInterpolation,
                onApply: updateSelectedTimeRemap
            )
        } else if showingTransformSettings,
           let layer = selectedTimelineLayer,
           let composition = activeComposition {
            LayerTransformPanel(
                transform: layer.transform,
                keyframes: layer.keyframes,
                currentFrame: TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame),
                frameRate: composition.frameRate,
                layerStartFrame: layer.startFrame,
                viewport: $timelineViewport,
                graphViewportState: $graphViewportState,
                onSeekFrame: { compositionFrame in
                    seekTimeline(to: TimelineTimebase.seconds(for: compositionFrame, frameRate: composition.frameRate))
                },
                compositionSize: CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height)),
                layerName: layer.name,
                sourceSize: layer.shape.map { CGSize(width: CGFloat($0.width), height: CGFloat($0.height)) }
                    ?? frameCompositor.sourceSize(for: layer, project: project, repository: repository)
                    ?? CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height)),
                onPreviewChange: { updatedTransform, updatedKeyframes in
                    previewSelectedLayerTransform(updatedTransform, keyframes: updatedKeyframes)
                },
                onAnchorPointChange: { anchorPointCrosshair = $0 },
                anchorPointResolver: { updatedTransform, updatedKeyframes in
                    var previewLayer = layer
                    previewLayer.transform = updatedTransform
                    previewLayer.keyframes = updatedKeyframes
                    let resolved = frameCompositor.resolvedTransform(
                        for: previewLayer,
                        composition: composition,
                        frame: currentFrame
                    )
                    return TimelineTransformOverlayGeometry.normalizedAnchorPoint(
                        for: resolved,
                        compositionSize: CGSize(width: CGFloat(composition.width), height: CGFloat(composition.height))
                    )
                },
                onClose: { showingTransformSettings = false },
                onHistoryTransactionChanged: { editing in
                    if editing {
                        beginTimelineHistoryTransaction()
                    } else {
                        commitPendingHistoryTransaction()
                    }
                },
                onApply: { updatedTransform, editedKeyframes in
                    updateSelectedLayerTransform(updatedTransform, editedKeyframes)
                }
            )
        } else if showingShapeSettings,
                  let layer = selectedTimelineLayer,
                  let shape = layer.shape {
            ShapeSettingsPanel(
                shape: shape,
                currentFrame: TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame),
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                layerStartFrame: layer.startFrame,
                viewport: $timelineViewport,
                onSeekFrame: { localFrame in
                    let fps = activeComposition?.frameRate ?? project.frameRate
                    seekTimeline(to: TimelineTimebase.seconds(for: TimelineKeyframeEditing.compositionFrame(localFrame: localFrame, layerStartFrame: layer.startFrame), frameRate: fps))
                },
                onPreviewChange: previewSelectedShape,
                onCancel: { previewSelectedShape(shape) },
                onClose: { showingShapeSettings = false },
                onApply: { updateSelectedShape($0, baseline: shape) }
            )
        } else if showingTextSettings,
                  let layer = selectedTimelineLayer {
            TextLayerSettingsPanel(
                text: layer.text ?? layer.name,
                style: layer.textStyle ?? TimelineTextStyle(),
                animators: layer.textAnimators ?? [],
                currentFrame: TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame),
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                layerStartFrame: layer.startFrame,
                viewport: $timelineViewport,
                onSeekFrame: { localFrame in
                    let fps = activeComposition?.frameRate ?? project.frameRate
                    seekTimeline(to: TimelineTimebase.seconds(for: TimelineKeyframeEditing.compositionFrame(localFrame: localFrame, layerStartFrame: layer.startFrame), frameRate: fps))
                },
                onPreviewChange: previewSelectedTextSettings,
                onCancel: {
                    previewSelectedTextSettings(layer.text ?? layer.name, layer.textStyle ?? TimelineTextStyle(), layer.textAnimators ?? [])
                },
                onClose: { showingTextSettings = false },
                onApply: { updatedText, updatedStyle, updatedAnimators in
                    updateSelectedTextSettings(updatedText, updatedStyle, updatedAnimators, baselineAnimators: layer.textAnimators ?? [])
                }
            )
        } else if (showingAppearanceSettings || showingBlendSettings),
                  let layer = selectedTimelineLayer {
            LayerAppearancePanel(
                border: layer.border,
                shadow: layer.shadow,
                blendMode: layer.blendMode ?? .normal,
                opacity: layer.transform.opacity,
                initialSelectedTab: showingBlendSettings ? "blend" : "border",
                onPreviewChange: previewSelectedLayerAppearance,
                onCancel: {
                    previewSelectedLayerAppearance(layer.border, layer.shadow, layer.blendMode ?? .normal, layer.transform.opacity)
                },
                onClose: {
                    showingAppearanceSettings = false
                    showingBlendSettings = false
                },
                onApply: updateSelectedLayerAppearance
            )
        } else if showingGraphEditor,
                  let layer = selectedTimelineLayer {
            AnyView(TimelineGraphEditorPanel(
                keyframes: Binding(
                    get: { selectedTimelineLayer?.displayKeyframes ?? layer.displayKeyframes },
                    set: { previewSelectedKeyframes($0) }
                ),
                currentFrame: currentFrame,
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                compositionDurationFrames: activeComposition.map { TimelineEngine.timelineDurationFrames(for: $0) } ?? 0,
                initialProperty: selectedTimelineKeyframeProperty.isEmpty ? nil : selectedTimelineKeyframeProperty,
                initialSelectedKeyframeIDs: selectedTimelineKeyframeIDs,
                layerStartFrame: layer.startFrame,
                viewport: $timelineViewport,
                curveViewportState: $graphViewportState,
                backButtonTitle: "Back to Editor",
                onSeekFrame: { compositionFrame in
                    let frameRate = activeComposition?.frameRate ?? project.frameRate
                    seekTimeline(to: TimelineTimebase.seconds(for: compositionFrame, frameRate: frameRate))
                },
                onSelectionChange: { property, ids in
                    selectedTimelineKeyframeProperty = property
                    selectedTimelineKeyframeIDs = ids
                },
                onClose: { showingGraphEditor = false },
                onApply: commitGraphKeyframeEdit
            ))
        } else {
            VStack(spacing: 9) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                Text(selectedAssetID == nil
                    ? "Select a layer to edit its properties."
                    : "This panel is unavailable for the selected layer.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Button("Close Panel", action: closePropertyPanels)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FlowTheme.background)
        }
    }

    private func closePropertyPanels() {
        if isPropertyPanelPresented {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            store.save(project)
        }
        showingEffectsPanel = false
        showingTransformSettings = false
        showingShapeSettings = false
        showingTextSettings = false
        showingAppearanceSettings = false
        showingBlendSettings = false
        showingGraphEditor = false
        showingAudioSettings = false
        showingSpeedSettings = false
        showingTimeRemapEditor = false
        anchorPointCrosshair = nil
    }

    @ViewBuilder
    private var bottomDock: some View {
        if selectedAssetIDs.count > 1 || isSelectionMode {
            MultiSelectionDock(
                selectedCount: selectedAssetIDs.count,
                onSelectAll: selectAllLayers,
                onClear: clearLayerSelection,
                onDone: {
                    isSelectionMode = false
                    if selectedAssetIDs.count == 1 { selectedAssetID = primarySelectedAssetID }
                },
                onPullTogether: { pullSelectedClipsToPlayhead(preserveSpacing: false) },
                onPullPreservingSpacing: { pullSelectedClipsToPlayhead(preserveSpacing: true) },
                onAlignLeft: { alignSelectedClips(edge: .left) },
                onAlignCenter: { alignSelectedClips(edge: .center) },
                onAlignRight: { alignSelectedClips(edge: .right) },
                onPrecompose: precomposeSelectedLayers
            )
        } else if let selectedAsset = selectedAsset {
            LayerActionPanel(asset: selectedAsset, isLocked: layerLocked, hasAudio: selectedAssetHasAudio, isExpanded: $layerDockExpanded) { action in
                handleLayerAction(action)
            }
        } else {
            EditorToolDock(
                selection: $selectedTool,
                onImportMedia: { startImport(.media) },
                onImportPhotosAction: { showingPhotosPicker = true },
                onImportPhotos: { showingPhotosPicker = true },
                onImportAudio: { startImport(.audio) },
                onMore: { showingMore = true },
                onSelectTool: chooseTool
            )
        }
    }

    private var timelinePanel: some View {
        return AnyView(TimelinePanel(
            media: timelineMedia,
            clips: timelineClips,
            selectedAssetID: $selectedAssetID,
            selectedClipID: $selectedTimelineClipID,
            selectedKeyframeIDs: $selectedTimelineKeyframeIDs,
            selectedKeyframeProperty: $selectedTimelineKeyframeProperty,
            copiedTimelineKeyframes: $copiedTimelineKeyframes,
            selectedAssetIDs: $selectedAssetIDs,
            isSelectionMode: $isSelectionMode,
            isSelectedLayerLocked: layerLocked,
            lockedAssetIDs: timelineLockedAssetIDs,
            visibleAssetIDs: timelineVisibleAssetIDs,
            soloAssetIDs: timelineSoloAssetIDs,
            mutedAudioAssetIDs: timelineMutedAudioAssetIDs,
            onSetLayerVisible: setTimelineLayerVisible,
            onSetLayerSolo: setTimelineLayerSolo,
            onSetLayerLocked: setTimelineLayerLocked,
            onSetAudioMuted: setTimelineAudioMuted,
            layerStartFrames: timelineLayerStartFrames,
            layerParentIDs: timelineLayerParentIDs,
            onSelectMarker: { marker in
                selectedTimelineMarkerID = marker.id
                editingMarker = marker
            },
            onMoveMarker: { id, frame in
                selectedTimelineMarkerID = id
                moveTimelineMarker(id, to: frame)
            },
            onCommitMarkerMove: {
                commitPendingHistoryTransaction()
                store.save(project)
            },
            clipSnappingEnabled: project.editingSettings.clipSnapping,
            magneticTimelineEnabled: project.editingSettings.magneticTimeline,
            showKeyframeTracks: showKeyframeTracks,
            markers: project.markers,
            selectedMarkerID: selectedTimelineMarkerID,
            keyframes: selectedTimelineLayer?.displayKeyframes ?? [],
            layerKeyframes: (activeComposition?.layers ?? []).reduce(into: [:]) { result, layer in
                result[layer.id] = layer.displayKeyframes
                result[layer.sourceMediaID ?? layer.id] = layer.displayKeyframes
            },
            waveforms: audioWaveforms,
            cacheCoverageStore: timelineCacheCoverageStore,
            currentTime: $currentTime,
            playbackState: playbackDriver.state,
            viewport: $timelineViewport,
            duration: timelineDuration,
            compositionName: activeComposition?.name ?? project.name,
            frameRate: activeComposition?.frameRate ?? project.frameRate,
            onSeek: { seekTimeline(to: $0) },
            onScrub: scrubTimeline,
            onMoveClip: moveTimelineClip,
            onTrimClip: trimTimelineClip,
            onReorderLayer: reorderTimelineLayer,
            onEditLayerKeyframes: updateTimelineLayerKeyframes,
            onOpenGraphEditor: { property, ids in
                guard selectedTimelineLayer != nil else { return }
                closePropertyPanels()
                selectedTimelineKeyframeProperty = property
                selectedTimelineKeyframeIDs = ids
                beginGraphKeyframeEdit()
                showingGraphEditor = true
            },
            onBeginEditTransaction: beginTimelineHistoryTransaction,
            onCommitEditTransaction: commitPendingHistoryTransaction,
            onCancelEditTransaction: cancelPendingHistoryTransaction
        ))
    }

    private var activeCompositionPreviewJitterScenario: String {
        if previewScrubDirection == "backward-scrub" { return "backward-scrub" }
        let hasStaticShapeOrText = activeComposition?.layers.contains(where: { layer in
            (layer.source == .shape || layer.source == .text)
                && layer.keyframes.isEmpty
                && (layer.textAnimators?.isEmpty ?? true)
                && (layer.shape?.operators?.allSatisfy { $0.keyframes?.isEmpty != false } ?? true)
        }) == true
        if (activeComposition?.layers.count ?? 0) > 1 && hasStaticShapeOrText {
            return "multi-layer-static-overlays"
        }
        if playbackDriver.isPlaying { return "sustained-playback" }
        return previewScrubDirection
    }

    private var activeCompositionPreviewRequestKey: String {
        guard activeComposition != nil else { return "none" }
        return "\(activeCompositionPreviewIdentityKey):\(currentFrame):\(project.previewSettings.quality)"
    }

    private var activeCompositionPreviewIdentityKey: String {
        guard let composition = activeComposition else { return "none" }
        return "\(project.id.uuidString):\(composition.id.uuidString):\(composition.revision):\(soloLayerID?.uuidString ?? "all"):\(hiddenLayerID?.uuidString ?? "none"):\(project.previewSettings.quality)"
    }

    private var hasActiveCompositionFrame: Bool {
        previewFrameStore.frame?.identityKey == activeCompositionPreviewIdentityKey
    }

    private func scheduleActiveCompositionPreviewFrameLoad() {
        compositionPreviewPump.setMaximumConcurrentRequests(
            playbackDriver.isPlaying ? 1 : CompositionPreviewFramePump.maxInFlight
        )
        guard let initialComposition = activeComposition else {
            previewFrameStore.clear()
            compositionPreviewPump.cancelAll()
            return
        }
        let displayedFrame = previewFrameStore.frame?.identityKey == activeCompositionPreviewIdentityKey
            ? (previewFrameStore.frame?.frameIndex ?? -1)
            : -1
        let isolatedSourceVisible = soloLayerID != nil
            && !hasActiveCompositionFrame
            && selectedAsset != nil
            && selectedURL != nil
        os_signpost(
            .event,
            log: Self.previewDisplayLog,
            name: "CompositionPreviewRequested",
            "requestedFrame=%d displayedFrame=%d rawSourceVisible=%d isolated=%d",
            currentFrame,
            displayedFrame,
            isolatedSourceVisible ? 1 : 0,
            soloLayerID == nil ? 0 : 1
        )

        let projectID = project.id
        let compositionID = initialComposition.id
        let revision = initialComposition.revision
        var projectSnapshot = project
        prepareCompositionDurations(in: &projectSnapshot, startingAt: initialComposition.id, includeAncestors: false)
        var snapshot = initialComposition
        if let compositionIndex = projectSnapshot.compositions.firstIndex(where: { $0.id == snapshot.id }) {
            snapshot.durationFrames = projectSnapshot.compositions[compositionIndex].durationFrames
        }
        let identityKey = activeCompositionPreviewIdentityKey
        let solo = soloLayerID
        let hidden = hiddenLayerID
        compositionPreviewPump.submit(frame: currentFrame) { frameToLoad, generation, sequence in
            await self.loadCompositionPreviewFrame(
                frameToLoad,
                generation: generation,
                requestSequence: sequence,
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                composition: snapshot,
                projectSnapshot: projectSnapshot,
                identityKey: identityKey,
                soloLayerID: solo,
                hiddenLayerID: hidden
            )
        }
    }

    private func loadCompositionPreviewFrame(
        _ frameToLoad: Int,
        generation: UUID,
        requestSequence: UInt64,
        projectID: UUID,
        compositionID: UUID,
        revision: Int,
        composition snapshot: TimelineComposition,
        projectSnapshot: EditorProject,
        identityKey: String,
        soloLayerID solo: UUID?,
        hiddenLayerID hidden: UUID?
    ) async {
        guard compositionPreviewPump.isCurrent(generation), !Task.isCancelled else { return }
        let cacheVariant = frameCompositor.activeCacheVariant(
            for: snapshot,
            project: projectSnapshot,
            soloLayerID: solo,
            hiddenLayerID: hidden
        )
        var result: (frame: Int, pixelBuffer: CVPixelBuffer)?
        if let cachedBuffer = previewCache.cachedPrecompositionPixelBuffer(
            projectID: projectID,
            compositionID: compositionID,
            revision: revision,
            frame: frameToLoad,
            cacheVariant: cacheVariant
        ) {
            result = (frameToLoad, cachedBuffer)
        } else {
            let exactCachedFrame: UIImage?
            if playbackDriver.isPlaying {
                exactCachedFrame = previewCache.cachedPrecompositionFrame(
                    projectID: projectID,
                    compositionID: compositionID,
                    revision: revision,
                    frame: frameToLoad,
                    cacheVariant: cacheVariant
                )
            } else {
                exactCachedFrame = await previewCache.precompositionFrame(
                    projectID: projectID,
                    compositionID: compositionID,
                    revision: revision,
                    frame: frameToLoad,
                    cacheVariant: cacheVariant
                )
            }
            if let exact = exactCachedFrame,
               let cachedImage = CIImage(image: exact) ?? exact.cgImage.map({ CIImage(cgImage: $0) }),
               let cachedPixelBuffer = await frameCompositor.previewPixelBuffer(from: cachedImage) {
                result = (frameToLoad, cachedPixelBuffer.pixelBuffer)
                previewCache.cachePrecompositionPixelBuffer(
                    cachedPixelBuffer.pixelBuffer,
                    projectID: projectID,
                    compositionID: compositionID,
                    revision: revision,
                    frame: frameToLoad,
                    cacheVariant: cacheVariant
                )
            } else {
                let renderScale = frameCompositor.previewRenderScale(
                    for: snapshot,
                    project: projectSnapshot,
                    soloLayerID: solo,
                    hiddenLayerID: hidden
                )
                let renderStartedAt = ProcessInfo.processInfo.systemUptime
                let rendered = await frameCompositor.renderPreviewCIImage(
                    composition: snapshot,
                    project: projectSnapshot,
                    repository: repository,
                    cache: previewCache,
                    frame: frameToLoad,
                    depth: 0,
                    outputSize: CGSize(
                        width: CGFloat(snapshot.width) * renderScale,
                        height: CGFloat(snapshot.height) * renderScale
                    ),
                    renderScaleOverride: renderScale,
                    soloLayerID: solo,
                    hiddenLayerID: hidden,
                    isRealTimePlayback: playbackDriver.isPlaying
                )
                PreviewPerformanceMetrics.shared.recordRenderedFrame(
                    duration: ProcessInfo.processInfo.systemUptime - renderStartedAt
                )
                if let rendered, compositionPreviewPump.isCurrent(generation), !Task.isCancelled,
                   let pixelBuffer = await frameCompositor.previewPixelBuffer(from: rendered) {
                    result = (frameToLoad, pixelBuffer.pixelBuffer)
                    if !playbackDriver.isPlaying, !isScrubbingPreview,
                       let cachedStill = frameCompositor.previewCacheImage(from: rendered) {
                        await previewCache.cachePrecompositionFrame(
                            cachedStill,
                            projectID: projectID,
                            compositionID: compositionID,
                            revision: revision,
                            frame: frameToLoad,
                            cacheVariant: cacheVariant,
                            persistToDisk: true
                        )
                    }
                    previewCache.cachePrecompositionPixelBuffer(
                        pixelBuffer.pixelBuffer,
                        projectID: projectID,
                        compositionID: compositionID,
                        revision: revision,
                        frame: frameToLoad,
                        cacheVariant: cacheVariant
                    )
                }
            }
        }

        guard compositionPreviewPump.isCurrent(generation),
              !Task.isCancelled,
              project.id == projectID,
              activeComposition?.id == compositionID,
              activeComposition?.revision == revision,
              identityKey == activeCompositionPreviewIdentityKey else { return }
        if let result,
           requestSequence >= previewFrameStore.sequence,
           TimelineEngine.isPreviewFrameFresh(
            renderedFrame: result.frame,
            playheadFrame: currentFrame,
            frameRate: activeComposition?.frameRate ?? project.frameRate
           ) {
            previewFrameStore.publish(
                result.pixelBuffer,
                frameIndex: result.frame,
                identityKey: identityKey,
                sequence: requestSequence
            )
            os_signpost(
                .event,
                log: Self.previewDisplayLog,
                name: "CompositionPreviewPublished",
                "requestedFrame=%d displayedFrame=%d staleFrames=%d isolated=%d",
                frameToLoad,
                result.frame,
                max(currentFrame - result.frame, 0),
                solo == nil ? 0 : 1
            )
        }
        if !playbackDriver.isPlaying {
            refreshTimelineCacheCoverage()
        }
    }

    private var previewQualityControl: some View {
        Menu {
            Toggle("Preview diagnostics", isOn: $previewDebugHUDEnabled)
            Button("Reset preview metrics") {
                PreviewPerformanceMetrics.shared.reset()
            }
            Divider()
            ForEach(["Auto", "Full", "Half", "Quarter", "Eighth", "Sixteenth"], id: \.self) { quality in
                Button {
                    previewQuality = quality
                    project.previewSettings.quality = quality
                    store.save(project)
                } label: {
                    if previewQuality == quality || (quality == "Sixteenth" && previewQuality == "1/16") {
                        Label(quality, systemImage: "checkmark")
                    } else {
                        Text(quality)
                    }
                }
            }
        } label: {
            Text(previewQualityDisplayName)
                .font(.system(size: 7, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .foregroundStyle(FlowTheme.accent)
                .padding(.horizontal, 7)
                .frame(height: 23)
                .background(FlowTheme.background.opacity(0.86), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(FlowTheme.accent.opacity(0.45), lineWidth: 0.8))
        }
        .accessibilityLabel("Preview quality currently \(previewQualityDisplayName)")
    }

    private var preview: some View {
        HStack(spacing: 5) {
            Spacer(minLength: 0)
            EditorPreviewCanvas(
                project: project,
                selectedAsset: layerHidden ? nil : selectedAsset,
                mediaURL: selectedURL,
                player: player,
                previewFrameStore: previewFrameStore,
                compositionPreviewIdentityKey: activeCompositionPreviewIdentityKey,
                frameRate: activeComposition?.frameRate ?? project.frameRate,
                jitterScenario: activeCompositionPreviewJitterScenario,
                cachedFrame: frameCache.pixelBuffer(for: frameCache.latestFrameIndex ?? currentFrame),
                cachedImage: selectedAsset?.kind == .precomposition
                    ? selectedAsset?.compositionID.flatMap { id in
                        project.compositions.first(where: { $0.id == id }).flatMap {
                            previewCache.cachedPrecompositionFrame(
                                projectID: project.id,
                                compositionID: id,
                                revision: $0.revision,
                                frame: TimelineKeyframeEditing.localFrame(
                                    compositionFrame: currentFrame,
                                    layerStartFrame: selectedTimelineLayer?.startFrame ?? 0
                                ),
                                cacheVariant: frameCompositor.activeCacheVariant(for: $0, project: project)
                            )
                        }
                    }
                    : nil,
                textStyle: selectedTimelineLayer?.textStyle,
                isIsolatedLayerMode: false,
                isolatedLayerName: selectedAsset?.originalName,
                isCompositionRendering: activeComposition?.layers.isEmpty == false,
                scale: $compositionScale,
                scaleMode: $compositionPreviewScaleMode,
                panOffset: $compositionPreviewPanOffset,
                isNavigationEnabled: isPreviewNavigationEnabled && selectedAssetID == nil && selectedAssetIDs.isEmpty,
                isScaleLocked: project.previewSettings.lockCompositionScale,
                showGrid: showGrid,
                anchorPointCrosshair: anchorPointCrosshair,
                transformOverlay: previewTransformOverlay,
                onTransformOverlayChange: updateTransformFromPreviewOverlay
            )
            .frame(maxWidth: 560, maxHeight: .infinity)
            .padding(.horizontal, EditorWorkspaceLayoutMetrics.previewHorizontalInset)

            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottomLeading) {
            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(FlowTheme.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
                    .padding(8)
            }
        }
        .overlay(alignment: .topTrailing) {
            previewQualityControl
                .padding(.top, 7)
                .padding(.trailing, 12)
        }
        .overlay(alignment: .topLeading) {
            if previewDebugHUDEnabled {
                PreviewCacheDebugHUD()
                    .padding(7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FlowTheme.background)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            HStack(spacing: EditorWorkspaceLayoutMetrics.transportUndoRedoSpacing) {
                Button(action: undoTimelineEdit) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(timelineHistory.canUndo ? FlowTheme.primaryText : FlowTheme.subtleText)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportButtonSize, height: EditorWorkspaceLayoutMetrics.transportButtonSize)

                }
                .disabled(!timelineHistory.canUndo)
                .accessibilityLabel("Undo")
                .accessibilityIdentifier("editor.undo")
                .buttonStyle(FlowEditorControlButtonStyle())
                Button(action: redoTimelineEdit) {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(timelineHistory.canRedo ? FlowTheme.primaryText : FlowTheme.subtleText)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportButtonSize, height: EditorWorkspaceLayoutMetrics.transportButtonSize)

                }
                .disabled(!timelineHistory.canRedo)
                .accessibilityLabel("Redo")
                .accessibilityIdentifier("editor.redo")
                .buttonStyle(FlowEditorControlButtonStyle())
            }
            .frame(width: EditorWorkspaceLayoutMetrics.transportUndoRedoWidth, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: EditorWorkspaceLayoutMetrics.transportStepSpacing) {
                Button { stepFrame(-1) } label: {
                    Image(systemName: "backward.frame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportButtonSize, height: EditorWorkspaceLayoutMetrics.transportButtonSize)

                }
                .accessibilityLabel("Previous frame")
                .accessibilityIdentifier("editor.previousFrame")
                .buttonStyle(FlowEditorControlButtonStyle())

                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FlowTheme.accent)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportPlayButtonSize, height: EditorWorkspaceLayoutMetrics.transportPlayButtonSize)
                        .background(FlowTheme.accent.opacity(0.13), in: Circle())
                }
                .disabled(activeComposition == nil)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("editor.playPause")
                .onLongPressGesture(minimumDuration: 0.45) {
                    loopEnabled.toggle()
                    playbackDriver.setLoopEnabled(loopEnabled)
                    if loopEnabled {
                        playbackDriver.seek(to: 0)
                        playbackDriver.play()
                    }
                }

                Button { stepFrame(1) } label: {
                    Image(systemName: "forward.frame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportButtonSize, height: EditorWorkspaceLayoutMetrics.transportButtonSize)

                }
                .accessibilityLabel("Next frame")
                .accessibilityIdentifier("editor.nextFrame")
                .buttonStyle(FlowEditorControlButtonStyle())
            }
            .frame(width: EditorWorkspaceLayoutMetrics.transportPlaybackWidth)

            Spacer(minLength: 0)

            HStack(spacing: EditorWorkspaceLayoutMetrics.transportUtilitySpacing) {
                Button { addMarker() } label: {
                    Image(systemName: hasMarkerAtPlayhead ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(hasMarkerAtPlayhead ? FlowTheme.accent : FlowTheme.primaryText)
                        .frame(width: EditorWorkspaceLayoutMetrics.transportUtilityButtonWidth, height: EditorWorkspaceLayoutMetrics.transportUtilityButtonHeight)
                }
                .buttonStyle(FlowEditorControlButtonStyle())
                .accessibilityLabel(hasMarkerAtPlayhead ? "Remove marker at frame \(currentFrame)" : "Add marker at frame \(currentFrame)")
                .accessibilityIdentifier("editor.addMarker")

                Menu {
                    Button { selectedAssetID = project.media.first?.id; selectedAssetIDs = Set(project.media.first.map { [$0.id] } ?? []) } label: { Label("Select First Layer", systemImage: "square.stack") }
                    Button { duplicateSelectedLayer() } label: { Label("Duplicate Layer", systemImage: "plus.square.on.square") }.disabled(selectedAsset == nil)
                    Button { copySelectedLayer() } label: { Label("Copy Layer", systemImage: "doc.on.doc") }.disabled(selectedAsset == nil)
                    Button { pasteLayer() } label: { Label("Paste Layer", systemImage: "doc.on.clipboard") }.disabled(copiedAsset == nil)
                    Button { copyStyle() } label: { Label("Copy Style", systemImage: "paintbrush.pointed") }.disabled(selectedAsset == nil)
                    Button { pasteStyle() } label: { Label("Paste Style", systemImage: "paintbrush") }.disabled(copiedStyleColor == nil || selectedAsset == nil)
                } label: {
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: EditorWorkspaceLayoutMetrics.transportUtilityButtonWidth, height: EditorWorkspaceLayoutMetrics.transportUtilityButtonHeight)
                }
                .accessibilityLabel("Layer clipboard")
                .accessibilityIdentifier("editor.layerClipboard")

                Menu {
                    Picker("Canvas Scale", selection: $compositionPreviewScaleMode) {
                        Text("Fit").tag(EditorPreviewScaleMode.fit)
                        Text("Fill").tag(EditorPreviewScaleMode.fill)
                        Text("100%").tag(EditorPreviewScaleMode.actual)
                    }
                    .disabled(project.previewSettings.lockCompositionScale)
                    .accessibilityIdentifier("editor.preview.scaleMode")
                    Toggle("Preview Navigation", isOn: $isPreviewNavigationEnabled)
                        .accessibilityIdentifier("editor.preview.navigationToggle")
                        .disabled(selectedAssetID != nil || !selectedAssetIDs.isEmpty || project.previewSettings.lockCompositionScale)
                    Button("Reset Preview Position") { compositionPreviewPanOffset = .zero }
                        .accessibilityIdentifier("editor.preview.resetPosition")
                    Picker("Preview Zoom", selection: $compositionScale) {
                        Text("25%").tag(0.25)
                        Text("50%").tag(0.50)
                        Text("75%").tag(0.75)
                        Text("100%").tag(1.0)
                        Text("200%").tag(2.0)
                    }
                    .disabled(project.previewSettings.lockCompositionScale)
                    .accessibilityIdentifier("editor.preview.zoom")
                    Button("Reset to 100%") {
                        compositionPreviewScaleMode = .actual
                        compositionScale = 1.0
                        compositionPreviewPanOffset = .zero
                    }
                    .disabled(project.previewSettings.lockCompositionScale)
                    Button("Fit Canvas") {
                        compositionPreviewScaleMode = .fit
                        compositionScale = 1.0
                        compositionPreviewPanOffset = .zero
                    }
                    .disabled(project.previewSettings.lockCompositionScale)
                    Divider()
                    Toggle("Grid", isOn: $showGrid)
                    Toggle("Loop Preview", isOn: $loopEnabled)
                    Divider()
                    Button("Full Screen: Off") { setPreviewFullscreenMode(.off) }
                    Button("Full Screen: Landscape") { setPreviewFullscreenMode(.landscape) }
                    Button("Full Screen: Portrait") { setPreviewFullscreenMode(.portrait) }
                } label: {
                    Image(systemName: "square.dashed")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: EditorWorkspaceLayoutMetrics.transportUtilityButtonWidth, height: EditorWorkspaceLayoutMetrics.transportUtilityButtonHeight)
                }
                .accessibilityLabel("Composition view")
                .accessibilityIdentifier("editor.compositionView")
            }
            .frame(width: EditorWorkspaceLayoutMetrics.transportUtilityWidth, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(FlowTheme.primaryText)
        .padding(.horizontal, 7)
        .frame(height: EditorWorkspaceLayoutMetrics.transportHeight)
        .background(FlowTheme.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(FlowTheme.separator).frame(height: 0.8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.transport")
    }

    private var timelineHeader: some View {
        HStack(spacing: 8) {
            if (activeCompositionID ?? project.rootCompositionID) != project.rootCompositionID {
                Button {
                    returnToParentComposition()
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        .frame(width: 24, height: 24).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                }
                .accessibilityLabel("Return to parent composition")
            }
            Text(activeComposition?.name.uppercased() ?? "TIMELINE").font(.system(size: 9, weight: .bold)).tracking(1.3)
                .foregroundStyle(FlowTheme.secondaryText)
            Text("\(timelineMedia.count) LAYERS").font(.system(size: 8, weight: .semibold))
                .foregroundStyle(FlowTheme.subtleText)
            Spacer()
            PlaybackTimecodeView(currentTime: currentTime, playbackState: playbackDriver.state, frameRate: activeComposition?.frameRate ?? project.frameRate)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .accessibilityIdentifier("editor.timeline.timecode")
            Menu {
                ForEach(TimelineWorkspaceMode.allCases, id: \.self) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            compactTimelineHeight = nil
                            timelineWorkspaceMode = mode
                        }
                    } label: {
                        if timelineWorkspaceMode == mode {
                            Label(mode.rawValue, systemImage: "checkmark")
                        } else {
                            Text(mode.rawValue)
                        }
                    }
                }
            } label: {
                Image(systemName: timelineWorkspaceMode == .fullScreen
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            }
            .accessibilityLabel("Timeline size: \(timelineWorkspaceMode.rawValue)")
            .accessibilityIdentifier("editor.timeline.sizeMode")
        }
        .padding(.horizontal, 13).padding(.vertical, 6)
        .frame(height: EditorWorkspaceLayoutMetrics.timelineHeaderHeight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.timeline.header")
        .overlay(alignment: .top) { Capsule().fill(FlowTheme.secondaryText.opacity(0.32)).frame(width: 34, height: 3).padding(.top, 2) }
        .background(FlowTheme.surface)
        .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
    }


    private enum ClipAlignment { case left, center, right }

    private func selectAllLayers() {
        selectedAssetIDs = Set(timelineMedia.map(\.id))
        selectedAssetID = timelineMedia.first?.id
        isSelectionMode = true
    }

    private func clearLayerSelection() {
        selectedAssetIDs.removeAll()
        selectedAssetID = nil
        isSelectionMode = false
    }

    private func invertLayerSelection() {
        let current = selectedAssetIDs
        selectedAssetIDs = Set(timelineMedia.map(\.id).filter { !current.contains($0) })
        selectedAssetID = primarySelectedAssetID
        isSelectionMode = true
    }

    private func deleteSelectedLayers() {
        guard !selectedAssetIDs.isEmpty else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let composition = project.compositions.first(where: { $0.id == compositionID }) else { return }
        let editableIDs = Set(composition.layers
            .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
            .filter { TimelineFrameScheduler.canEditLayer($0.id, in: composition) }
            .map(\.id))
        guard !editableIDs.isEmpty else { return }
        project = store.removeTimelineLayers(editableIDs, from: project, compositionID: compositionID)
        clearLayerSelection()
    }

    private func duplicateSelectedLayers() {
        let historySnapshot = beginExplicitTimelineTransaction()
        let compositionID = activeCompositionID ?? project.rootCompositionID
        var updatedProject = project
        let duplicatedIDs = TimelineWorkspaceCommandService.duplicateLayers(
            project: &updatedProject,
            assets: selectedAssets,
            compositionID: compositionID
        )
        guard !duplicatedIDs.isEmpty else {
            commitExplicitTimelineTransaction(from: historySnapshot)
            return
        }
        project = updatedProject
        persistTimelineEdit(in: compositionID)
        commitExplicitTimelineTransaction(from: historySnapshot)
        selectedAssetIDs = Set(duplicatedIDs)
        selectedAssetID = duplicatedIDs.first
        isSelectionMode = duplicatedIDs.count > 1
        refreshCompositionPreview(idle: false)
    }

    private func applySelectedTimelineClips(_ operation: ([TimelineClip]) -> [TimelineClip]) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        let historySnapshot = beginExplicitTimelineTransaction()
        var updatedProject = project
        guard TimelineWorkspaceCommandService.applyClipOperation(
            project: &updatedProject,
            assetIDs: selectedAssetIDs,
            compositionID: compositionID,
            operation: operation
        ) else {
            commitExplicitTimelineTransaction(from: historySnapshot)
            return
        }
        project = updatedProject
        persistTimelineEdit(in: compositionID)
        commitExplicitTimelineTransaction(from: historySnapshot)
        refreshCompositionPreview(idle: false)
    }

    private func pullSelectedClipsToPlayhead(preserveSpacing: Bool) {
        let playhead = TimelineTimebase.frame(for: currentTime, frameRate: activeComposition?.frameRate ?? project.frameRate)
        applySelectedTimelineClips { clips in
            TimelineEngine.pullToPlayhead(clips, frame: playhead, preserveSpacing: preserveSpacing)
        }
    }

    private func alignSelectedClips(edge: ClipAlignment) {
        let alignment: String
        switch edge {
        case .left: alignment = "left"
        case .center: alignment = "center"
        case .right: alignment = "right"
        }
        applySelectedTimelineClips { clips in
            TimelineEngine.align(clips, edge: alignment)
        }
    }

    private func timecode(_ seconds: Double) -> String {
        TimelineTimebase.timecode(for: frameCache.latestFrameIndex ?? TimelineTimebase.frame(for: seconds, frameRate: project.frameRate), frameRate: project.frameRate)
    }

    private func inspectMediaDurations(_ assets: [MediaAsset]) {
        let inspectedProjectID = project.id
        Task { @MainActor in
            for asset in assets where asset.kind == .video || asset.kind == .audio {
                guard let url = try? repository.mediaURL(for: asset, projectID: inspectedProjectID) else { continue }
                do {
                    let source = AVURLAsset(url: url)
                    let assetDuration = try await source.load(.duration)
                    let duration = assetDuration.seconds
                    guard duration.isFinite, duration > 0, project.id == inspectedProjectID else { continue }
                    let rootMeasuredFrames = max(TimelineTimebase.frame(for: duration, frameRate: project.frameRate), 1)
                    var changed = false
                    let rootDefaultDurationFrames = TimelineTimebase.frame(for: project.duration, frameRate: project.frameRate)
                    let rootClips = project.clips.indices.filter { project.clips[$0].mediaID == asset.id }
                    for index in rootClips {
                        var clip = project.clips[index]
                        clip.sourceDurationFrames = rootMeasuredFrames
                        if clip.sourceFrame(atDestinationOffset: 0) == nil {
                            clip.sourceStartFrame = min(max(clip.sourceStartFrame, 0), rootMeasuredFrames - 1)
                            clip.sourceFramePhase = 0
                        }
                        let availableDuration = clip.maximumSourceBoundedDurationFrames
                        if clip.durationFrames == rootDefaultDurationFrames || clip.durationFrames > availableDuration {
                            clip.durationFrames = availableDuration
                        } else {
                            clip.durationFrames = min(clip.durationFrames, availableDuration)
                        }
                        if clip != project.clips[index] {
                            project.clips[index] = clip
                            changed = true
                        }
                    }

                    var changedCompositionIDs: [UUID] = []
                    for compositionIndex in project.compositions.indices {
                        let compositionFrameDuration = max(
                            TimelineTimebase.frame(for: duration, frameRate: project.compositions[compositionIndex].frameRate),
                            1
                        )
                        let compositionDefaultDuration = TimelineTimebase.frame(
                            for: project.duration,
                            frameRate: project.compositions[compositionIndex].frameRate
                        )
                        var compositionChanged = false
                        for layerIndex in project.compositions[compositionIndex].layers.indices
                        where project.compositions[compositionIndex].layers[layerIndex].sourceMediaID == asset.id {
                            let layer = project.compositions[compositionIndex].layers[layerIndex]
                            for clipIndex in project.compositions[compositionIndex].layers[layerIndex].clips.indices {
                                var clip = project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex]
                                clip.sourceDurationFrames = compositionFrameDuration
                                if clip.sourceFrame(atDestinationOffset: 0) == nil {
                                    clip.sourceStartFrame = min(max(clip.sourceStartFrame, 0), compositionFrameDuration - 1)
                                    clip.sourceFramePhase = 0
                                }
                                let availableDuration = clip.maximumSourceBoundedDurationFrames
                                if clip.durationFrames == compositionDefaultDuration || clip.durationFrames > availableDuration {
                                    clip.durationFrames = availableDuration
                                } else {
                                    clip.durationFrames = min(clip.durationFrames, availableDuration)
                                }
                                if clip != project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex] {
                                    project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex] = clip
                                    compositionChanged = true
                                }
                            }

                            let updatedClips = project.compositions[compositionIndex].layers[layerIndex].clips
                            if !updatedClips.isEmpty {
                                let end = updatedClips.map(\.endFrame).max() ?? layer.startFrame
                                let layerDuration = max(end - layer.startFrame, 1)
                                if project.compositions[compositionIndex].layers[layerIndex].durationFrames != layerDuration {
                                    project.compositions[compositionIndex].layers[layerIndex].durationFrames = layerDuration
                                    compositionChanged = true
                                }
                            }
                        }
                        if compositionChanged {
                            changedCompositionIDs.append(project.compositions[compositionIndex].id)
                            changed = true
                        }
                    }

                    guard changed else { continue }
                    let rootBeforeSynchronization = project.compositions.first(where: { $0.id == project.rootCompositionID })
                    TimelineGraphEngine.synchronizeRoot(project: &project, incrementRevision: false)
                    var invalidatedIDs = Set(changedCompositionIDs)
                    let rootAfterSynchronization = project.compositions.first(where: { $0.id == project.rootCompositionID })
                    if rootBeforeSynchronization != rootAfterSynchronization {
                        invalidatedIDs.insert(project.rootCompositionID)
                    }
                    TimelineGraphEngine.invalidateCompositionsAndAncestors(project: &project, compositionIDs: invalidatedIDs)
                    store.save(project)
                } catch {
                    continue
                }
            }
        }
    }

    private func ensureTimelineClips() {
        let isLegacyTimeline = project.timelineSchemaVersion < 1
        let root = project.compositions.first(where: { $0.id == project.rootCompositionID })
        let nestedMediaIDs = Set(project.compositions
            .filter { $0.id != project.rootCompositionID }
            .flatMap { $0.layers.compactMap(\.sourceMediaID) })
        let representedMediaIDs = Set(project.clips.map(\.mediaID))
            .union(root?.layers.compactMap(\.sourceMediaID) ?? [])
        let rootMedia = project.media.filter { asset in
            if isLegacyTimeline {
                return !nestedMediaIDs.contains(asset.id)
            }
            return representedMediaIDs.contains(asset.id)
        }
        var authoritativeRootClips = project.clips
        for layer in root?.layers ?? [] where layer.source == .media {
            guard let mediaID = layer.sourceMediaID, !layer.clips.isEmpty else { continue }
            authoritativeRootClips.removeAll { $0.mediaID == mediaID }
            authoritativeRootClips.append(contentsOf: layer.clips)
        }
        let clips = TimelineEngine.ensureClips(
            media: rootMedia,
            existing: authoritativeRootClips,
            frameRate: project.frameRate,
            defaultDurationFrames: TimelineTimebase.frame(for: project.duration, frameRate: project.frameRate),
            startFrame: currentFrame,
            reservedTrackIndices: Set(root?.layers.map(\.trackIndex) ?? [])
        )
        let previousClips = project.clips
        let previousCompositions = project.compositions
        let previousSchemaVersion = project.timelineSchemaVersion
        project.clips = clips
        project.timelineSchemaVersion = 1
        TimelineGraphEngine.synchronizeRoot(project: &project)
        guard previousClips != project.clips ||
            previousCompositions != project.compositions ||
            previousSchemaVersion != project.timelineSchemaVersion else { return }
        store.save(project)
    }

    private func persistTimelineEdit(in compositionID: UUID) {
        if compositionID == project.rootCompositionID {
            TimelineGraphEngine.synchronizeRoot(project: &project, incrementRevision: false)
        }
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
    }


    private func importPhotos(_ items: [PhotosPickerItem]) {
        Task { @MainActor in
            var temporaryURLs: [URL] = []
            var failures: [String] = []

            for item in items {
                let contentType = item.supportedContentTypes.first
                if contentType?.conforms(to: .movie) == true || contentType?.conforms(to: .video) == true {
                    do {
                        if let movie = try await item.loadTransferable(type: ImportedPhotoVideo.self) {
                            temporaryURLs.append(movie.url)
                        } else {
                            failures.append("A selected video could not be loaded from Photos.")
                        }
                    } catch {
                        failures.append(error.localizedDescription)
                    }
                } else if contentType?.conforms(to: .image) == true {
                    do {
                        if let image = try await item.loadTransferable(type: ImportedPhotoImage.self) {
                            temporaryURLs.append(image.url)
                        } else {
                            failures.append("A selected image could not be loaded from Photos.")
                        }
                    } catch {
                        failures.append(error.localizedDescription)
                    }
                } else {
                    failures.append("A selected Photos item is not an image or video.")
                }
            }

            let previousAsset = replaceTargetID.flatMap { targetID in project.media.first(where: { $0.id == targetID }) }
            if !temporaryURLs.isEmpty {
                importMediaURLs(temporaryURLs, replacing: previousAsset, temporaryDirectories: temporaryURLs.map { $0.deletingLastPathComponent() })
            }
            selectedPhotoItems = []
            if !failures.isEmpty {
                store.lastError = failures.joined(separator: "\n")
            } else if temporaryURLs.isEmpty {
                store.lastError = "No supported photos or videos were imported."
            }
        }
    }

    private func startImport(_ mode: ImportMode) {
        importMode = mode
        showingImporter = true
    }

    private func seekSelectedMedia(to frame: Int, resumePlayback: Bool) {
        let activeClip = selectedTimelineClips.first { frame >= $0.startFrame && frame < $0.endFrame }
        let sourceFrame: Int?
        if let layer = selectedTimelineLayer {
            sourceFrame = TimelineFrameScheduler.sourceFrame(for: layer, at: frame)
        } else if let activeClip {
            let offset = max(frame - activeClip.startFrame, 0)
            sourceFrame = activeClip.sourceStartFrame + Int((Double(offset) * activeClip.playbackRate).rounded())
        } else if selectedTimelineClips.isEmpty {
            sourceFrame = frame
        } else {
            sourceFrame = nil
        }
        guard let sourceFrame else {
            playbackClipID = nil
            player?.pause()
            return
        }
        let sourceTime = TimelineTimebase.seconds(for: sourceFrame, frameRate: project.frameRate)
        player?.seek(to: CMTime(seconds: sourceTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        playbackClipID = activeClip?.id
        guard resumePlayback else { return }
        if let activeClip {
            player?.playImmediately(atRate: Float(activeClip.playbackRate))
        } else if selectedTimelineClips.isEmpty {
            player?.play()
        }
    }

    private func refreshAudioMix() {
        guard let composition = activeComposition else {
            audioMixTask?.cancel()
            audioMixGeneration = UUID()
            audioMixPendingSignature = nil
            audioMixSignature = nil
            audioMixPlayer?.pause()
            audioMixPlayer = nil
            player?.isMuted = false
            return
        }
        let unsupportedAudio = TimelineAudioScheduler.unsupportedAudioClipDescriptions(
            in: composition,
            project: project
        )
        let warningSignature = unsupportedAudio.joined(separator: "|")
        if warningSignature != audioUnsupportedWarningSignature {
            audioUnsupportedWarningSignature = warningSignature
            if !unsupportedAudio.isEmpty {
                notice = "Some clip audio is unavailable. " + unsupportedAudio.joined(separator: " ")
                showingNotice = true
            }
        }
        audioMixTask?.cancel()
        let generation = UUID()
        audioMixGeneration = generation
        audioMixPendingSignature = "pending:\(generation.uuidString)"
        let projectSnapshot = project
        let compositionSnapshot = composition
        let repositorySnapshot = repository
        let soloSnapshot = soloLayerID
        let hiddenSnapshot = hiddenLayerID
        audioMixTask = Task { @MainActor in
            do {
                let signature = await Task.detached(priority: .utility) {
                    TimelineAudioScheduler.signature(
                        in: compositionSnapshot,
                        project: projectSnapshot,
                        soloLayerID: soloSnapshot,
                        hiddenLayerID: hiddenSnapshot
                    )
                }.value
                guard !Task.isCancelled, audioMixGeneration == generation else { return }
                if signature == audioMixSignature {
                    audioMixPendingSignature = nil
                    return
                }
                audioMixPendingSignature = signature
                let item = try await TimelineAudioMixer().makePlayerItem(
                    project: projectSnapshot,
                    composition: compositionSnapshot,
                    repository: repositorySnapshot,
                    soloLayerID: soloSnapshot,
                    hiddenLayerID: hiddenSnapshot
                )
                guard !Task.isCancelled, audioMixGeneration == generation else { return }
                audioMixSignature = signature
                audioMixPendingSignature = nil
                audioMixPlayer?.pause()
                guard let item else {
                    audioMixPlayer = nil
                    player?.isMuted = false
                    return
                }
                let mixedPlayer = AVPlayer(playerItem: item)
                mixedPlayer.actionAtItemEnd = .pause
                await mixedPlayer.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600))
                audioMixPlayer = mixedPlayer
                player?.isMuted = true
                if playbackDriver.isPlaying { mixedPlayer.play() }
            } catch is CancellationError {
                if audioMixGeneration == generation { audioMixPendingSignature = nil }
            } catch {
                guard audioMixGeneration == generation else { return }
                audioMixPendingSignature = nil
                audioMixSignature = nil
                audioMixPlayer?.pause()
                audioMixPlayer = nil
                player?.isMuted = false
                notice = "Audio mix could not be prepared: \(error.localizedDescription)"
                showingNotice = true
            }
        }
    }

    @MainActor
    private func handlePlayerTime(_ time: CMTime, frameRate: Int, generation: UUID) {
        guard generation == playerGeneration, let activePlayer = player else { return }
        let seconds = time.seconds
        let sourceFrame = seconds.isFinite ? TimelineTimebase.frame(for: seconds, frameRate: frameRate) : 0
        let activeClip = selectedTimelineClips.first(where: {
            playbackDriver.frame >= $0.startFrame && playbackDriver.frame < $0.endFrame
        }) ?? selectedTimelineClips.first
        if seconds.isFinite {
            let localFrames = max(sourceFrame - (activeClip?.sourceStartFrame ?? 0), 0)
            let compositionFrame = (activeClip?.startFrame ?? 0) + Int((Double(localFrames) / (activeClip?.playbackRate ?? 1)).rounded())
            if !playbackDriver.isPlaying {
                currentTime = TimelineTimebase.seconds(for: compositionFrame, frameRate: frameRate)
            }
        }
        if cacheFramesWhenIdle, sourceFrame.isMultiple(of: 12) {
            schedulePrecompositionPrefetch(idle: false)
        }
        if let output = videoOutput {
            let outputTime = output.itemTime(forHostTime: CACurrentMediaTime())
            if output.hasNewPixelBuffer(forItemTime: outputTime) {
                var displayTime = CMTime.zero
                if let pixelBuffer = output.copyPixelBuffer(forItemTime: outputTime, itemTimeForDisplay: &displayTime) {
                    let decodedSourceFrame = TimelineTimebase.frame(for: displayTime.seconds, frameRate: frameRate)
                    let decodedLocalFrames = max(decodedSourceFrame - (activeClip?.sourceStartFrame ?? 0), 0)
                    let decodedCompositionFrame = (activeClip?.startFrame ?? 0) + Int((Double(decodedLocalFrames) / (activeClip?.playbackRate ?? 1)).rounded())
                    frameCache.insert(pixelBuffer, for: decodedCompositionFrame)
                }
            }
        }
        guard loopEnabled, let duration = activePlayer.currentItem?.duration.seconds,
              duration.isFinite, duration > 0, seconds >= duration else { return }
        let sourceStart = selectedTimelineClips.first?.sourceStartFrame ?? 0
        activePlayer.seek(
            to: CMTime(seconds: TimelineTimebase.seconds(for: sourceStart, frameRate: frameRate), preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        if let firstClip = selectedTimelineClips.first {
            activePlayer.playImmediately(atRate: Float(firstClip.playbackRate))
        } else {
            activePlayer.play()
        }
    }

    private func configurePlaybackClock() {
        guard let composition = activeComposition else { playbackDriver.stop(); return }
        let durationFrames = TimelineEngine.timelineDurationFrames(for: composition)
        playbackDriver.configure(frameRate: composition.frameRate, durationFrames: durationFrames, initialFrame: currentFrame, loopEnabled: loopEnabled)
    }

    private func togglePlayback() {
        if playbackDriver.isPlaying {
            playbackDriver.pause()
        } else {
            playbackDriver.play()
        }
    }

    private func handlePlaybackFrameChange(_ frame: Int) {
        guard let composition = activeComposition else { return }
        if !playbackDriver.isPlaying {
            currentTime = TimelineTimebase.seconds(for: frame, frameRate: composition.frameRate)
        }
        let activeClip = selectedTimelineClips.first { frame >= $0.startFrame && frame < $0.endFrame }
        if activeClip?.id != playbackClipID {
            seekSelectedMedia(to: frame, resumePlayback: playbackDriver.isPlaying)
        }
        if frame == 0 && loopEnabled && playbackDriver.isPlaying {
            audioMixPlayer?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            audioMixPlayer?.play()
        }
        scheduleActiveCompositionPreviewFrameLoad()
        let cacheCoverageStride = max(composition.frameRate / 4, 1)
        if frame.isMultiple(of: cacheCoverageStride) {
            refreshTimelineCacheCoverage()
        }
    }

    private func handlePlaybackStateChange(_ playing: Bool) {
        isPlaying = playing
        compositionPreviewPump.setMaximumConcurrentRequests(
            playing ? 1 : CompositionPreviewFramePump.maxInFlight
        )
        if playing {
            cancelCompositionPrefetch()
            schedulePrecompositionPrefetch(idle: false)
            let frameRate = activeComposition?.frameRate ?? project.frameRate
            timelineViewport.setFollowMode(.centered, frameRate: frameRate)
            scheduleActiveCompositionPreviewFrameLoad()
            audioMixPlayer?.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            audioMixPlayer?.play()
            player?.isMuted = audioMixPlayer != nil
            if let clip = selectedTimelineClips.first(where: { playbackDriver.frame >= $0.startFrame && playbackDriver.frame < $0.endFrame }) {
                player?.playImmediately(atRate: Float(clip.playbackRate))
            } else if selectedTimelineClips.isEmpty {
                player?.play()
            } else {
                player?.pause()
            }
        } else {
            cancelCompositionPrefetch()
            if let composition = activeComposition {
                currentTime = TimelineTimebase.seconds(for: playbackDriver.frame, frameRate: composition.frameRate)
            }
            audioMixPlayer?.pause()
            player?.pause()
            schedulePrecompositionPrefetch(idle: true)
        }
    }

    private func scrubTimeline(to seconds: Double) {
        if !isScrubbingPreview {
            compositionPreviewPump.cancelAll()
            frameCompositor.cancelActiveRender()
            playbackDriver.pause()
            player?.pause()
            isPlaying = false
        }
        isScrubbingPreview = true
        let frameRate = activeComposition?.frameRate ?? project.frameRate
        let maxFrame = max(TimelineTimebase.frame(for: timelineDuration, frameRate: frameRate) - 1, 0)
        let frame = min(max(TimelineTimebase.frame(for: seconds, frameRate: frameRate), 0), maxFrame)
        let boundedTime = TimelineTimebase.seconds(for: frame, frameRate: frameRate)
        if let previousPreviewScrubFrame {
            previewScrubDirection = frame < previousPreviewScrubFrame ? "backward-scrub" : "forward-scrub"
        } else {
            previewScrubDirection = "forward-scrub"
        }
        previousPreviewScrubFrame = frame
        currentTime = boundedTime
        playbackDriver.seek(to: frame)
    }

    private func stepFrame(_ delta: Int) {
        let frameRate = max(activeComposition?.frameRate ?? project.frameRate, 1)
        let targetFrame = max(currentFrame + delta, 0)
        seekTimeline(to: TimelineTimebase.seconds(for: targetFrame, frameRate: frameRate))
    }

    private func seekTimeline(to seconds: Double) {
        isScrubbingPreview = false
        previousPreviewScrubFrame = nil
        previewScrubDirection = "forward-scrub"
        compositionPreviewPump.cancelAll()
        frameCompositor.cancelActiveRender()
        playbackDriver.pause()
        let frameRate = activeComposition?.frameRate ?? project.frameRate
        let frame = TimelineTimebase.frame(for: seconds, frameRate: frameRate)
        let boundedFrame = min(frame, max(TimelineTimebase.frame(for: timelineDuration, frameRate: frameRate) - 1, 0))
        let bounded = TimelineTimebase.seconds(for: boundedFrame, frameRate: frameRate)
        timelineViewport.seek(to: boundedFrame)
        if timelineViewport.isConfigured {
            if timelineViewport.followMode == .off {
                let horizontalDelta = (timelineViewport.centerTime - bounded) * timelineViewport.pointsPerSecond
                timelineViewport.pan(horizontalPoints: horizontalDelta)
            } else {
                timelineViewport.setFollowMode(timelineViewport.followMode, frameRate: frameRate)
            }
        }
        currentTime = bounded
        playbackDriver.seek(to: boundedFrame)
        audioMixPlayer?.seek(to: CMTime(seconds: bounded, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        frameCache.removeAll()
        previewCache.cancelPrefetch()
        cancelCompositionPrefetch()
        player?.pause()
        isPlaying = false
        seekSelectedMedia(to: boundedFrame, resumePlayback: false)
        schedulePrecompositionPrefetch(idle: false)
    }

    private func configurePlayer() {
        compositionPreviewPump.cancelAll()
        playbackDriver.pause()
        isPlaying = false
        frameCompositor.cancelActiveRender()
        removeLoopObserver()
        previewCache.cancelPrefetch()
        cancelCompositionPrefetch()
        frameCache.removeAll()
        guard let selectedAsset,
              selectedAsset.kind == .video || selectedAsset.kind == .audio,
              let url = try? repository.mediaURL(for: selectedAsset, projectID: project.id) else {
            selectedAssetHasAudio = false
            player?.pause()
            player = nil
            videoOutput = nil
            playerGeneration = UUID()
            playbackClipID = nil
            isPlaying = false
            configurePlaybackClock()
            schedulePrecompositionPrefetch()
            return
        }
        selectedAssetHasAudio = selectedAsset.kind == .audio
        if selectedAsset.kind == .video {
            let source = AVURLAsset(url: url)
            let inspectedAssetID = selectedAsset.id
            Task { @MainActor in
                do {
                    let audioTracks = try await source.loadTracks(withMediaType: .audio)
                    guard selectedAssetID == inspectedAssetID else { return }
                    selectedAssetHasAudio = !audioTracks.isEmpty
                } catch {
                    guard selectedAssetID == inspectedAssetID else { return }
                    selectedAssetHasAudio = false
                }
            }
        }
        player?.pause()
        let playerItem = AVPlayerItem(url: url)
        let output = selectedAsset.kind == .video ? AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]) : nil
        if let output { playerItem.add(output) }
        videoOutput = output
        let newPlayer = AVPlayer(playerItem: playerItem)
        player = newPlayer
        let frameRate = project.frameRate
        let generation = UUID()
        playerGeneration = generation
        loopObserver = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1.0 / Double(max(frameRate, 1)), preferredTimescale: 600), queue: .main) { time in
            MainActor.assumeIsolated {
                handlePlayerTime(time, frameRate: frameRate, generation: generation)
            }
        }
        if let selectedClip = selectedTimelineClips.first {
            playbackClipID = selectedClip.id
            currentTime = TimelineTimebase.seconds(for: selectedClip.startFrame, frameRate: frameRate)
            let sourceStart = TimelineTimebase.seconds(for: selectedClip.sourceStartFrame, frameRate: frameRate)
            newPlayer.seek(to: CMTime(seconds: sourceStart, preferredTimescale: 600))
        } else {
            playbackClipID = nil
            currentTime = 0
        }
        isPlaying = false
        configurePlaybackClock()
        schedulePrecompositionPrefetch()
    }

    private func removeLoopObserver() {
        if let loopObserver, let player { player.removeTimeObserver(loopObserver) }
        loopObserver = nil
    }


    private func trimTimelineClip(_ id: UUID, edge: TimelineTrimEdge, to frame: Int, commit: Bool) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        var updatedProject = project
        let didApply = TimelineWorkspaceCommandService.trimClip(
            project: &updatedProject,
            compositionID: compositionID,
            id: id,
            edge: edge,
            to: frame
        )
        if didApply {
            project = updatedProject
        }
        if commit {
            persistTimelineEdit(in: compositionID)
            refreshAudioMix()
        }
        if didApply || commit {
            refreshCompositionPreview(idle: false)
        }
    }

    private func moveTimelineClip(_ id: UUID, to startFrame: Int, commit: Bool) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        var updatedProject = project
        let didApply = TimelineWorkspaceCommandService.moveClip(
            project: &updatedProject,
            compositionID: compositionID,
            id: id,
            to: startFrame
        )
        if didApply {
            project = updatedProject
        }
        if commit {
            persistTimelineEdit(in: compositionID)
            refreshAudioMix()
        }
        if didApply || commit {
            refreshCompositionPreview(idle: false)
        }
    }

    private func reorderTimelineLayer(_ sourceID: UUID, before targetID: UUID) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        var updatedProject = project
        guard TimelineWorkspaceCommandService.reorderLayer(
            project: &updatedProject,
            compositionID: compositionID,
            sourceID: sourceID,
            before: targetID
        ) else { return }
        project = updatedProject
        persistTimelineEdit(in: compositionID)
        refreshCompositionPreview(idle: false)
    }

    private func returnToParentComposition() {
        guard let childID = activeCompositionID,
              let parent = project.compositions.first(where: { composition in
                  composition.layers.contains(where: { $0.precompositionID == childID })
              }),
              let parentLayer = parent.layers.first(where: { $0.precompositionID == childID }) else {
            activeCompositionID = project.rootCompositionID
            return
        }
        activeCompositionID = parent.id
        currentTime = TimelineTimebase.seconds(for: parentLayer.startFrame + currentFrame, frameRate: parent.frameRate)
        selectedAssetID = nil
        selectedAssetIDs.removeAll()
        configurePlayer()
    }


    private func parentSelectedLayers() {
        guard let composition = activeComposition,
              let selectedParentID = selectedAssetID,
              let parentLayer = composition.layers.first(where: { $0.id == selectedParentID || $0.sourceMediaID == selectedParentID }),
              selectedAssetIDs.count > 1 else {
            showNotice("Select at least two layers. The primary selected layer becomes the parent.")
            return
        }
        let children = Set(composition.layers
            .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
            .map(\.id)
            .filter { $0 != parentLayer.id })
        guard TimelineWorkspaceCommandService.parentLayers(project: &project, childLayerIDs: children, parentLayerID: parentLayer.id, compositionID: activeCompositionID) else {
            showNotice("Parenting failed: check locks, parent type and hierarchy validity.")
            return
        }
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func createNullParentForSelectedLayer() {
        guard let childID = selectedAssetID,
              let active = activeComposition,
              TimelineFrameScheduler.canEditLayer(childID, in: active),
              let nullID = TimelineWorkspaceCommandService.addElement(project: &project, source: .null, name: "Null Object", compositionID: activeCompositionID, atFrame: currentFrame),
              TimelineWorkspaceCommandService.parentLayers(project: &project, childLayerIDs: [childID], parentLayerID: nullID, compositionID: activeCompositionID) else { return }
        store.save(project)
        selectedAssetID = nullID
        selectedAssetIDs = [nullID]
        refreshCompositionPreview(idle: false)
    }

    private func unparentSelectedLayers() {
        guard !selectedAssetIDs.isEmpty, let active = activeComposition else { return }
        let selectedLayerIDs = Set(active.layers
            .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
            .map(\.id))
        guard TimelineFrameScheduler.canEditLayers(selectedLayerIDs, in: active) else { return }
        TimelineWorkspaceCommandService.unparentLayers(project: &project, layerIDs: selectedLayerIDs, compositionID: activeCompositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func ungroupSelectedLayers() {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let selectedID = selectedAssetID,
              TimelineWorkspaceCommandService.ungroupLayer(project: &project, layerID: selectedID, compositionID: compositionID) else {
            showNotice("Select an editable group to ungroup.")
            return
        }
        store.save(project)
        selectedAssetID = nil
        selectedAssetIDs.removeAll()
        refreshCompositionPreview(idle: false)
    }

    private func groupSelectedLayers() {
        let layerIDs = Set((activeComposition?.layers ?? [])
            .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
            .map(\.id))
        let historySnapshot = beginExplicitTimelineTransaction()
        guard let groupID = TimelineWorkspaceCommandService.groupLayers(project: &project, layerIDs: layerIDs, compositionID: activeCompositionID) else {
            showNotice("Select at least two layers to create a group.")
            return
        }
        commitExplicitTimelineTransaction(from: historySnapshot)
        store.save(project)
        selectedAssetID = groupID
        selectedAssetIDs = [groupID]
        isSelectionMode = false
        refreshCompositionPreview(idle: false)
    }

    private func precomposeSelected(matteMode: TimelineMatteMode?, excludeTopLayer: Bool) {
        guard let composition = activeComposition,
              TimelineFrameScheduler.canEditLayers(
                Set(composition.layers.filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }.map(\.id)),
                in: composition
              ) else {
            showNotice("Unlock the selected layers before precomposing.")
            return
        }
        guard selectedAssetIDs.count >= 2 else {
            showNotice("Select at least two layers to precompose.")
            return
        }
        let name = "Precomp \(project.compositions.count)"
        let historySnapshot = beginExplicitTimelineTransaction()
        guard let compositionID = TimelineWorkspaceCommandService.precomposeLayers(
            project: &project,
            layerIDs: Set((activeComposition?.layers ?? [])
                .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
                .map(\.id)),
            name: name,
            compositionID: activeCompositionID,
            matteMode: matteMode,
            excludeTopLayer: excludeTopLayer
        ) else {
            showNotice("The selected layers could not be precomposed.")
            return
        }
        commitExplicitTimelineTransaction(from: historySnapshot)
        store.save(project)
        let parentID = activeCompositionID ?? project.rootCompositionID
        selectedAssetIDs = Set(project.compositions.first(where: { $0.id == parentID })?.layers.filter { $0.precompositionID == compositionID }.map(\.id) ?? [])
        selectedAssetID = primarySelectedAssetID
        isSelectionMode = false
        refreshCompositionPreview(idle: false)
    }

    private func removeGraphLayer(_ id: UUID) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let composition = project.compositions.first(where: { $0.id == compositionID }),
              let layer = composition.layers.first(where: { $0.id == id || $0.sourceMediaID == id }),
              TimelineFrameScheduler.canEditLayer(layer.id, in: composition) else { return }
        project = store.removeTimelineLayers([id], from: project, compositionID: compositionID)
        refreshCompositionPreview(idle: false)
    }


    private func refreshCompositionPreview(idle: Bool = true) {
        os_signpost(
            .event,
            log: Self.previewDisplayLog,
            name: "CompositionPreviewRefreshRequested",
            "idle=%d frame=%d revision=%d",
            idle ? 1 : 0,
            currentFrame,
            activeComposition?.revision ?? -1
        )
        let revisionChanges = collectPreviewCompositionRevisionChanges()
        compositionPreviewPump.cancelAll()
        frameCompositor.cancelActiveRender()
        cancelCompositionPrefetch()
        scheduleActiveCompositionPreviewFrameLoad()
        schedulePreviewRevisionChanges(revisionChanges, idle: idle)
    }

    private func collectPreviewCompositionRevisionChanges() -> [PreviewCompositionRevisionChange] {
        let current = Dictionary(uniqueKeysWithValues: project.compositions.map { ($0.id, PreviewCompositionSnapshot($0)) })
        guard previousPreviewProjectID == project.id else {
            previousPreviewProjectID = project.id
            previousPreviewCompositions = current
            return []
        }
        let changes = PreviewCompositionDiff.revisionChanges(
            from: previousPreviewCompositions,
            to: current
        )
        previousPreviewCompositions = current
        return changes
    }

    private func schedulePreviewRevisionChanges(
        _ changes: [PreviewCompositionRevisionChange],
        idle: Bool
    ) {
        let projectID = project.id
        let generation = compositionPrefetchGeneration
        let previousTask = previewRevisionAdvanceTask
        if changes.isEmpty && previousTask == nil {
            schedulePrecompositionPrefetch(idle: idle)
            return
        }
        previewRevisionAdvanceTask = Task(priority: .utility) { @MainActor in
            await previousTask?.value
            guard project.id == projectID else { return }
            for change in changes {
                await previewCache.advancePrecompositionRevision(
                    projectID: projectID,
                    compositionID: change.compositionID,
                    fromRevision: change.fromRevision,
                    toRevision: change.toRevision,
                    dirtyRanges: change.dirtyRanges
                )
            }
            guard project.id == projectID,
                  compositionPrefetchGeneration == generation else { return }
            previewRevisionAdvanceTask = nil
            schedulePrecompositionPrefetch(idle: idle)
        }
    }

    private func cancelCompositionPrefetch() {
        compositionPrefetchGeneration = UUID()
        previewPlaybackProducer.reset()
        compositionPrefetchTask?.cancel()
        compositionPrefetchTask = nil
        pendingCompositionPrefetchFrame = nil
    }

    private func refreshLiveCompositionPreview() {
        os_signpost(
            .event,
            log: Self.previewDisplayLog,
            name: "CompositionPreviewLiveEditRefresh",
            "frame=%d revision=%d",
            currentFrame,
            activeComposition?.revision ?? -1
        )
        let revisionChanges = collectPreviewCompositionRevisionChanges()
        compositionPreviewPump.cancelAll()
        frameCompositor.cancelActiveRender()
        cancelCompositionPrefetch()
        pendingCompositionPrefetchFrame = currentFrame
        scheduleActiveCompositionPreviewFrameLoad()
        schedulePreviewRevisionChanges(revisionChanges, idle: false)
    }



    private func prepareCompositionDurations(
        in snapshot: inout EditorProject,
        startingAt compositionID: UUID,
        includeAncestors: Bool
    ) {
        var requiredIDs: Set<UUID> = [compositionID]
        if includeAncestors {
            var childID = compositionID
            while childID != snapshot.rootCompositionID {
                guard let parent = snapshot.compositions.first(where: { composition in
                    composition.layers.contains(where: { $0.precompositionID == childID })
                }), requiredIDs.insert(parent.id).inserted else { break }
                childID = parent.id
            }
        }

        var queue = Array(requiredIDs)
        while let requiredID = queue.popLast() {
            guard let index = snapshot.compositions.firstIndex(where: { $0.id == requiredID }) else { continue }
            let composition = snapshot.compositions[index]
            for nestedID in composition.layers.compactMap(\.precompositionID) {
                if requiredIDs.insert(nestedID).inserted {
                    queue.append(nestedID)
                }
            }
        }

        for index in snapshot.compositions.indices where requiredIDs.contains(snapshot.compositions[index].id) {
            let composition = snapshot.compositions[index]
            snapshot.compositions[index].durationFrames = TimelineEngine.timelineDurationFrames(for: composition)
        }
    }

    private func schedulePrecompositionPrefetch(idle: Bool = true) {
        if let revisionTask = previewRevisionAdvanceTask {
            let generation = compositionPrefetchGeneration
            Task { @MainActor in
                await revisionTask.value
                guard compositionPrefetchGeneration == generation else { return }
                schedulePrecompositionPrefetch(idle: idle)
            }
            return
        }
        guard let active = activeComposition else { return }
        guard compositionPrefetchTask == nil else {
            pendingCompositionPrefetchFrame = currentFrame
            return
        }
        let cacheEnabled = cacheFramesWhenIdle
        let isIdleFill = idle && !playbackDriver.isPlaying
        if !cacheEnabled && isIdleFill {
            if !playbackDriver.isPlaying { scheduleActiveCompositionPreviewFrameLoad() }
            return
        }
        var snapshot = project
        prepareCompositionDurations(in: &snapshot, startingAt: active.id, includeAncestors: true)
        guard let active = snapshot.compositions.first(where: { $0.id == active.id }) else { return }
        let projectID = project.id
        let rootID = project.rootCompositionID
        let activeID = active.id
        let activeFrame = pendingCompositionPrefetchFrame ?? currentFrame
        pendingCompositionPrefetchFrame = nil
        let soloLayerID = self.soloLayerID
        let hiddenLayerID = self.hiddenLayerID
        let prefetchGeneration = UUID()
        compositionPrefetchGeneration = prefetchGeneration

        compositionPrefetchTask = Task(priority: isIdleFill ? .utility : .userInitiated) { @MainActor in
            let coalescingDelay = isIdleFill && cacheEnabled ? PreviewIdleCacheFiller.startDelayNanoseconds : 0
            try? await Task.sleep(nanoseconds: coalescingDelay)
            guard !Task.isCancelled, compositionPrefetchGeneration == prefetchGeneration, project.id == projectID else {
                if compositionPrefetchGeneration == prefetchGeneration { compositionPrefetchTask = nil }
                return
            }
            if isIdleFill && cacheEnabled && !previewIdleCacheFiller.canFill(
                isPlaying: playbackDriver.isPlaying,
                isExporting: exportService.isExporting,
                sceneIsActive: scenePhase == .active,
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
            ) {
                compositionPrefetchTask = nil
                return
            }

            var targets: [UUID: (TimelineComposition, Int, UUID?, UUID?)] = [
                active.id: (active, activeFrame, soloLayerID, hiddenLayerID)
            ]
            let hiddenLayerIDs = hiddenLayerID.map {
                TimelineFrameScheduler.descendantLayerIDs(in: active, of: [$0])
            } ?? []
            for layer in active.layers where
                (TimelineFrameScheduler.soloIncludedLayerIDs(in: active, soloLayerID: soloLayerID)?.contains(layer.id) ?? true) &&
                !hiddenLayerIDs.contains(layer.id) {
                guard let childID = layer.precompositionID,
                      let child = snapshot.compositions.first(where: { $0.id == childID }) else { continue }
                let parentLocalFrame = max(activeFrame - layer.startFrame, 0)
                let childFrame = TimelineFrameScheduler.nestedCompositionFrame(
                    parentLocalFrame: parentLocalFrame,
                    parentFrameRate: active.frameRate,
                    nestedFrameRate: child.frameRate,
                    nestedDurationFrames: TimelineEngine.timelineDurationFrames(for: child)
                )
                targets[childID] = (child, childFrame, nil, nil)
            }

            var childID = activeID
            var childComposition = active
            var frameInChild = activeFrame
            while childID != rootID {
                guard let parent = snapshot.compositions.first(where: { composition in
                    composition.layers.contains(where: { $0.precompositionID == childID })
                }), let parentLayer = parent.layers.first(where: { $0.precompositionID == childID }) else { break }
                let parentLocalFrame = TimelineFrameScheduler.parentCompositionFrame(
                    nestedFrame: frameInChild,
                    parentFrameRate: parent.frameRate,
                    nestedFrameRate: childComposition.frameRate
                )
                let frameInParent = parentLayer.startFrame + parentLocalFrame
                if parent.id != rootID {
                    targets[parent.id] = (parent, frameInParent, nil, nil)
                }
                frameInChild = frameInParent
                childComposition = parent
                childID = parent.id
            }

            let orderedTargets = targets.values.sorted {
                if $0.0.id == active.id { return true }
                if $1.0.id == active.id { return false }
                return $0.0.id.uuidString < $1.0.id.uuidString
            }
            let compositor = frameCompositor
            for target in orderedTargets {
                if Task.isCancelled { break }
                let composition = target.0
                let startFrame = min(max(target.1, 0), max(composition.durationFrames - 1, 0))
                await previewCache.invalidatePrecomposition(projectID: projectID, compositionID: composition.id, keeping: composition.revision)
                if composition.id == active.id && playbackDriver.isPlaying {
                    let physicalMemory = ProcessInfo.processInfo.physicalMemory
                    let maximumCount = PreviewPlaybackBufferPolicy.frameCount(
                        frameRate: composition.frameRate,
                        physicalMemory: physicalMemory
                    )
                    let maximumLead = PreviewPlaybackBufferPolicy.maximumLeadFrames(
                        frameRate: composition.frameRate,
                        physicalMemory: physicalMemory
                    )
                    while playbackDriver.isPlaying,
                          !Task.isCancelled,
                          compositionPrefetchGeneration == prefetchGeneration,
                          pendingCompositionPrefetchFrame == nil {
                        guard let range = previewPlaybackProducer.nextRange(
                            compositionID: composition.id,
                            revision: composition.revision,
                            playheadFrame: playbackDriver.frame,
                            durationFrames: composition.durationFrames,
                            maximumFrameCount: maximumCount,
                            maximumLeadFrames: maximumLead,
                            loopEnabled: loopEnabled
                        ) else {
                            if previewPlaybackProducer.isFinished(
                                durationFrames: composition.durationFrames,
                                loopEnabled: loopEnabled
                            ) {
                                break
                            }
                            try? await Task.sleep(nanoseconds: 8_000_000)
                            continue
                        }
                        await compositor.preRender(
                            composition: composition,
                            project: snapshot,
                            repository: repository,
                            cache: previewCache,
                            startFrame: range.lowerBound,
                            frameCount: range.count,
                            soloLayerID: target.2,
                            hiddenLayerID: target.3,
                            isRealTimePlayback: true
                        )
                    }
                } else if composition.id == active.id && cacheEnabled && isIdleFill {
                    let chunkSize = max(min(composition.frameRate, 120) * 2, 24)
                    let ranges = previewIdleCacheFiller.ranges(
                        startingAt: startFrame,
                        durationFrames: composition.durationFrames,
                        chunkSize: chunkSize
                    )
                    for range in ranges {
                        guard !Task.isCancelled,
                              compositionPrefetchGeneration == prefetchGeneration,
                              previewIdleCacheFiller.canFill(
                                isPlaying: playbackDriver.isPlaying,
                                isExporting: exportService.isExporting,
                                sceneIsActive: scenePhase == .active,
                                thermalState: ProcessInfo.processInfo.thermalState,
                                isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
                              ) else { break }
                        await compositor.preRender(
                            composition: composition,
                            project: snapshot,
                            repository: repository,
                            cache: previewCache,
                            startFrame: range.lowerBound,
                            frameCount: range.count,
                            soloLayerID: target.2,
                            hiddenLayerID: target.3,
                            isRealTimePlayback: false
                        )
                        try? await Task.sleep(nanoseconds: 20_000_000)
                    }
                    guard !Task.isCancelled,
                          compositionPrefetchGeneration == prefetchGeneration,
                          previewIdleCacheFiller.canFill(
                            isPlaying: playbackDriver.isPlaying,
                            isExporting: exportService.isExporting,
                            sceneIsActive: scenePhase == .active,
                            thermalState: ProcessInfo.processInfo.thermalState,
                            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
                          ) else { break }
                    await previewCache.waitForPendingWrites()
                } else {
                    let frameCount = composition.id == active.id
                        ? 1
                        : (cacheEnabled ? (isIdleFill ? 8 : 2) : 1)
                    await compositor.preRender(
                        composition: composition,
                        project: snapshot,
                        repository: repository,
                        cache: previewCache,
                        startFrame: startFrame,
                        frameCount: frameCount,
                        soloLayerID: target.2,
                        hiddenLayerID: target.3,
                        isRealTimePlayback: playbackDriver.isPlaying
                    )
                }
                if pendingCompositionPrefetchFrame != nil {
                    break
                }
            }
            guard compositionPrefetchGeneration == prefetchGeneration else { return }
            refreshTimelineCacheCoverage()
            scheduleActiveCompositionPreviewFrameLoad()
            compositionPrefetchTask = nil
            if pendingCompositionPrefetchFrame != nil {
                schedulePrecompositionPrefetch(idle: false)
            }
        }
    }

    private func refreshTimelineCacheCoverage() {
        let refreshID = UUID()
        cacheCoverageRefreshID = refreshID
        guard let composition = activeComposition else {
            timelineCacheCoverageStore.ranges = []
            return
        }
        let projectID = project.id
        let compositionID = composition.id
        let revision = composition.revision
        let frameCount = TimelineEngine.timelineDurationFrames(for: composition)
        let snapshot = project
        let variant = frameCompositor.activeCacheVariant(
            for: composition,
            project: snapshot,
            soloLayerID: soloLayerID,
            hiddenLayerID: hiddenLayerID
        )
        let previewIdentity = activeCompositionPreviewIdentityKey
        Task { @MainActor in
            let ranges = await previewCache.cacheCoverage(
                projectID: projectID,
                compositionID: compositionID,
                revision: revision,
                frameCount: frameCount,
                cacheVariant: variant,
                includeDisk: !playbackDriver.isPlaying
            )
            guard cacheCoverageRefreshID == refreshID,
                  project.id == projectID,
                  activeComposition?.id == compositionID,
                  activeComposition?.revision == revision,
                  TimelineEngine.timelineDurationFrames(for: activeComposition ?? composition) == frameCount,
                  activeCompositionPreviewIdentityKey == previewIdentity,
                  let currentComposition = activeComposition,
                  frameCompositor.activeCacheVariant(
                    for: currentComposition,
                    project: project,
                    soloLayerID: soloLayerID,
                    hiddenLayerID: hiddenLayerID
                  ) == variant else { return }
            timelineCacheCoverageStore.ranges = ranges
        }
    }

    private func handleProjectHistoryChange(_ updatedProject: EditorProject) {
        if updatedProject == lastHistoryProject {
            isApplyingHistory = false
            return
        }
        if isApplyingHistory {
            isApplyingHistory = false
        } else if !isPreviewingGraphKeyframeEdit {
            if pendingHistorySnapshot == nil {
                pendingHistorySnapshot = lastHistoryProject
            }
            if !isTimelineGestureTransactionActive {
                historyCommitTask?.cancel()
                historyCommitTask = Task { @MainActor in
                    do {
                        try await Task.sleep(nanoseconds: 400_000_000)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    commitPendingHistoryTransaction()
                }
            }
        }
        lastHistoryProject = updatedProject
    }

    private func beginTimelineHistoryTransaction() {
        historyCommitTask?.cancel()
        historyCommitTask = nil
        if pendingHistorySnapshot == nil {
            pendingHistorySnapshot = project
        }
        isTimelineGestureTransactionActive = true
    }

    private func beginExplicitTimelineTransaction() -> EditorProject {
        commitPendingHistoryTransaction()
        return project
    }

    private func commitExplicitTimelineTransaction(from snapshot: EditorProject) {
        guard snapshot != project else { return }
        historyCommitTask?.cancel()
        historyCommitTask = nil
        pendingHistorySnapshot = nil
        timelineHistory.recordTransaction(before: snapshot, after: project)
        lastHistoryProject = project
        isApplyingHistory = false
    }

    private func commitPendingHistoryTransaction() {
        historyCommitTask?.cancel()
        historyCommitTask = nil
        isTimelineGestureTransactionActive = false
        guard let snapshot = pendingHistorySnapshot else { return }
        pendingHistorySnapshot = nil
        timelineHistory.recordTransaction(before: snapshot, after: project)
        lastHistoryProject = project
        isApplyingHistory = false
    }

    private func cancelPendingHistoryTransaction() {
        historyCommitTask?.cancel()
        historyCommitTask = nil
        isTimelineGestureTransactionActive = false
        guard let snapshot = pendingHistorySnapshot else {
            saveWorkspaceSession()
            return
        }
        pendingHistorySnapshot = nil
        let projectChanged = project != snapshot
        project = snapshot
        lastHistoryProject = snapshot
        isApplyingHistory = false
        store.save(snapshot)
        saveWorkspaceSession()
        if projectChanged {
            refreshAudioMix()
            refreshCompositionPreview(idle: false)
        }
    }

    private func reconcileSelectionAfterHistoryRestore() {
        let layers = activeComposition?.layers ?? []
        let validAssetIDs = Set(layers.flatMap { layer in
            [layer.id, layer.sourceMediaID].compactMap { $0 }
        })
        let validClipIDs = Set(layers.flatMap { $0.clips.map(\.id) })
        let validKeyframeIDs = Set(layers.flatMap { $0.displayKeyframes.map(\.id) })

        selectedAssetIDs.formIntersection(validAssetIDs)
        if let selectedAssetID, !validAssetIDs.contains(selectedAssetID) {
            self.selectedAssetID = selectedAssetIDs.first
        }
        if selectedAssetIDs.isEmpty {
            isSelectionMode = false
        }
        selectedTimelineKeyframeIDs.formIntersection(validKeyframeIDs)
        if selectedTimelineKeyframeIDs.isEmpty {
            selectedTimelineKeyframeProperty = ""
        }
        if let selectedTimelineClipID, !validClipIDs.contains(selectedTimelineClipID) {
            self.selectedTimelineClipID = nil
        }
    }

    private func beginGraphKeyframeEdit() {
        guard graphKeyframeEditSnapshot == nil else { return }
        commitPendingHistoryTransaction()
        graphKeyframeEditSnapshot = project
        isPreviewingGraphKeyframeEdit = true
    }

    private func cancelGraphKeyframeEdit() {
        guard let snapshot = graphKeyframeEditSnapshot else {
            isPreviewingGraphKeyframeEdit = false
            return
        }
        graphKeyframeEditSnapshot = nil
        isPreviewingGraphKeyframeEdit = false
        if project != snapshot {
            isApplyingHistory = true
            project = snapshot
            store.save(project)
            refreshAudioMix()
            refreshCompositionPreview(idle: false)
        } else {
            lastHistoryProject = snapshot
        }
    }

    private func commitGraphKeyframeEdit(_ keyframes: [TimelineKeyframe]) {
        let canonicalKeyframes = TimelineKeyframeEditing.canonicalized(
            keyframes,
            preferring: selectedTimelineKeyframeIDs
        )
        if let currentKeyframes = selectedTimelineLayer?.displayKeyframes,
           currentKeyframes != canonicalKeyframes {
            isApplyingHistory = true
            updateSelectedKeyframes(canonicalKeyframes)
        }
        if let snapshot = graphKeyframeEditSnapshot, snapshot != project {
            timelineHistory.recordTransaction(before: snapshot, after: project)
        }
        graphKeyframeEditSnapshot = nil
        isPreviewingGraphKeyframeEdit = false
        lastHistoryProject = project
        store.save(project)
        showingGraphEditor = false
        refreshCompositionPreview(idle: false)
    }

    private func undoTimelineEdit() {
        commitPendingHistoryTransaction()
        guard let snapshot = timelineHistory.undo(current: project) else { return }
        isApplyingHistory = true
        project = snapshot
        reconcileSelectionAfterHistoryRestore()
        lastHistoryProject = snapshot
        store.save(project)
        refreshAudioMix()
        refreshCompositionPreview(idle: false)
    }

    private func redoTimelineEdit() {
        commitPendingHistoryTransaction()
        guard let snapshot = timelineHistory.redo(current: project) else { return }
        isApplyingHistory = true
        project = snapshot
        reconcileSelectionAfterHistoryRestore()
        lastHistoryProject = snapshot
        store.save(project)
        refreshAudioMix()
        refreshCompositionPreview(idle: false)
    }

    private func editSelectedClip(_ action: String) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]),
              let clipIndex = project.compositions[compositionIndex].layers[layerIndex].clips.firstIndex(where: {
                  currentFrame >= $0.startFrame && currentFrame <= $0.endFrame
              }) else {
            showNotice("Move the playhead onto the selected clip before trimming or splitting.")
            return
        }

        let historySnapshot = beginExplicitTimelineTransaction()
        let layerClips = project.compositions[compositionIndex].layers[layerIndex].clips
        let clip = layerClips[clipIndex]
        switch action {
        case "Cut From Left":
            guard let trimmed = TimelineEngine.trimStart(clip, to: currentFrame, adjacentClips: layerClips) else {
                showNotice("The playhead must be inside the clip to trim its start.")
                return
            }
            project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex] = trimmed
        case "Cut From Right":
            guard let trimmed = TimelineEngine.trimEnd(clip, to: currentFrame, adjacentClips: layerClips) else {
                showNotice("The playhead must be after the clip's first frame.")
                return
            }
            project.compositions[compositionIndex].layers[layerIndex].clips[clipIndex] = trimmed
        case "Split From Center":
            guard let splitLayerID = TimelineEngine.splitClipIntoNewLayer(
                clip.id,
                at: currentFrame,
                in: &project.compositions[compositionIndex]
            ) else {
                showNotice("The playhead must be inside the clip to split it.")
                return
            }
            let originalMediaID = project.compositions[compositionIndex].layers[layerIndex].sourceMediaID
            if let splitMediaID = project.compositions[compositionIndex].layers
                .first(where: { $0.id == splitLayerID })?.sourceMediaID,
               let originalMediaID,
               let sourceAsset = project.media.first(where: { $0.id == originalMediaID }) {
                var splitAsset = sourceAsset
                splitAsset.id = splitMediaID
                splitAsset.originalName = "\(sourceAsset.originalName) Split"
                project.media.append(splitAsset)
            }
            if compositionID == project.rootCompositionID {
                project.clips = project.compositions[compositionIndex].layers.flatMap(\.clips)
            }
            selectedAssetID = splitLayerID
            selectedAssetIDs = [splitLayerID]
            isSelectionMode = false
            persistTimelineEdit(in: compositionID)
            commitExplicitTimelineTransaction(from: historySnapshot)
            refreshAudioMix()
            refreshCompositionPreview(idle: false)
            return
        default:
            return
        }

        var updatedLayer = project.compositions[compositionIndex].layers[layerIndex]
        let oldStartFrame = updatedLayer.startFrame
        let clips = updatedLayer.clips
        let first = clips.map(\.startFrame).min() ?? 0
        let last = clips.map(\.endFrame).max() ?? first + 1
        updatedLayer.rebaseKeyframes(from: oldStartFrame, to: first)
        updatedLayer.startFrame = first
        updatedLayer.durationFrames = max(last - first, 1)
        project.compositions[compositionIndex].layers[layerIndex] = updatedLayer
        if compositionID == project.rootCompositionID {
            let updatedByID = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0) })
            project.clips.removeAll { $0.mediaID == project.compositions[compositionIndex].layers[layerIndex].sourceMediaID && !updatedByID.keys.contains($0.id) }
            project.clips = project.clips.map { updatedByID[$0.id] ?? $0 }
            project.clips.append(contentsOf: clips.filter { clip in !project.clips.contains(where: { $0.id == clip.id }) })
        }
        persistTimelineEdit(in: compositionID)
        refreshCompositionPreview(idle: false)
    }


    private func addCurrentKeyframe(interpolation: TimelineInterpolation = .easeInOut) {
        guard let layerID = selectedAssetID,
              let compositionIndex = project.compositions.firstIndex(where: { $0.id == (activeCompositionID ?? project.rootCompositionID) }) else { return }
        var composition = project.compositions[compositionIndex]
        let compositionFrame = TimelineTimebase.frame(for: currentTime, frameRate: composition.frameRate)
        let targetLayerIDs: Set<UUID>
        if project.editingSettings.keyframeAllLayers {
            targetLayerIDs = Set(composition.layers
                .filter { TimelineFrameScheduler.canEditLayer($0.id, in: composition) }
                .map(\.id))
        } else {
            guard let selectedLayer = composition.layers.first(where: { $0.id == layerID || $0.sourceMediaID == layerID }),
                  TimelineFrameScheduler.canEditLayer(selectedLayer.id, in: composition) else {
                showNotice("Unlock the selected layer before adding keyframes.")
                return
            }
            targetLayerIDs = [selectedLayer.id]
        }
        guard !targetLayerIDs.isEmpty else {
            showNotice("There are no unlocked layers to keyframe.")
            return
        }
        for index in composition.layers.indices where targetLayerIDs.contains(composition.layers[index].id) {
            let localFrame = TimelineKeyframeEditing.localFrame(
                compositionFrame: compositionFrame,
                layerStartFrame: composition.layers[index].startFrame
            )
            composition.layers[index] = TimelineEngine.addTransformKeyframes(
                to: composition.layers[index],
                at: localFrame,
                interpolation: interpolation
            )
        }
        project.compositions[compositionIndex] = composition
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: composition.id)
        store.save(project)
        showKeyframeTracks = true
        refreshCompositionPreview(idle: false)
    }

    private func addMarker() {
        beginTimelineHistoryTransaction()
        let markersAtPlayhead = project.markers.filter { $0.frame == currentFrame }
        if !markersAtPlayhead.isEmpty {
            let removedIDs = Set(markersAtPlayhead.map(\.id))
            project.markers.removeAll { removedIDs.contains($0.id) }
            if let selectedTimelineMarkerID, removedIDs.contains(selectedTimelineMarkerID) {
                self.selectedTimelineMarkerID = nil
            }
        } else {
            let marker = TimelineMarker(
                frame: currentFrame,
                title: "Marker \(project.markers.count + 1)",
                color: "Orange"
            )
            project.markers.append(marker)
            project.markers.sort { $0.frame < $1.frame }
            selectedTimelineMarkerID = marker.id
        }
        commitPendingHistoryTransaction()
        store.save(project)
    }

    private func saveMarker(_ marker: TimelineMarker) {
        guard let index = project.markers.firstIndex(where: { $0.id == marker.id }) else { return }
        beginTimelineHistoryTransaction()
        project.markers[index] = marker
        project.markers.sort { $0.frame < $1.frame }
        commitPendingHistoryTransaction()
        store.save(project)
    }

    private func deleteMarker(_ id: UUID) {
        guard project.markers.contains(where: { $0.id == id }) else { return }
        beginTimelineHistoryTransaction()
        project.markers.removeAll { $0.id == id }
        if selectedTimelineMarkerID == id { selectedTimelineMarkerID = nil }
        commitPendingHistoryTransaction()
        store.save(project)
    }

    private func moveTimelineMarker(_ id: UUID, to frame: Int) {
        guard let index = project.markers.firstIndex(where: { $0.id == id }) else { return }
        let boundedFrame = max(frame, 0)
        guard project.markers[index].frame != boundedFrame else { return }
        project.markers[index].frame = boundedFrame
        project.markers.sort { $0.frame < $1.frame }
    }

    private func pasteMarker() {
        guard let copied = markerClipboard else { return }
        var pasted = copied
        pasted.id = UUID()
        pasted.frame = currentFrame
        beginTimelineHistoryTransaction()
        project.markers.append(pasted)
        project.markers.sort { $0.frame < $1.frame }
        selectedTimelineMarkerID = pasted.id
        commitPendingHistoryTransaction()
        store.save(project)
        editingMarker = pasted
    }

    private func jumpToMarker(_ direction: Int) {
        let frames = project.markers.map(\.frame).sorted()
        let target = direction < 0 ? frames.last(where: { $0 < currentFrame }) : frames.first(where: { $0 > currentFrame })
        if let target { seekTimeline(to: TimelineTimebase.seconds(for: target, frameRate: project.frameRate)) }
        else if direction < 0 { seekTimeline(to: 0) }
    }

    private func handleLayerAction(_ action: String) {
        closePropertyPanels()
        switch action {
        case "Speed":
            showingSpeedSettings = true
        case "Edit Text":
            showingTextSettings = true
        case "Move and Transform":
            showingTransformSettings = true
        case "Volume":
            showingAudioSettings = true
        case "Cut From Left", "Split From Center", "Cut From Right":
            editSelectedClip(action)
        case "Open Precomposition":
            guard let compositionID = selectedAsset?.compositionID else { return }
            activeCompositionID = compositionID
            selectedAssetID = nil
            selectedAssetIDs.removeAll()
            currentTime = 0
            configurePlayer()
            schedulePrecompositionPrefetch()
        case "Add Keyframe":
            addCurrentKeyframe()
        case "Effects":
            showingEffectsPanel = true
        case "Blending and Opacity":
            showingBlendSettings = true
        case "Edit Shape":
            showingShapeSettings = true
        case "Border and Shadow":
            showingAppearanceSettings = true
        case "Presets":
            showingPresetSettings = true
        default:
            showNotice("\(action) is not available yet.")
        }
    }

    private func precomposeSelectedLayers() {
        guard selectedAssetIDs.count >= 2 else {
            showNotice("Select at least two layers to create a precomposition.")
            return
        }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        let selectedNames = activeComposition?.layers.enumerated()
            .filter { selectedAssetIDs.contains($0.element.id) || $0.element.sourceMediaID.map(selectedAssetIDs.contains) == true }
            .sorted {
                if $0.element.trackIndex != $1.element.trackIndex {
                    return $0.element.trackIndex < $1.element.trackIndex
                }
                return $0.offset < $1.offset
            }
            .map { $0.element.name } ?? []
        let name = selectedNames.first.map { "\($0) Precomp" } ?? "Precomposition"
        let historySnapshot = beginExplicitTimelineTransaction()
        guard let composition = activeComposition,
              TimelineFrameScheduler.canEditLayers(
                Set(composition.layers.filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }.map(\.id)),
                in: composition
              ),
              let nestedID = TimelineWorkspaceCommandService.precomposeLayers(
            project: &project,
            layerIDs: Set(composition.layers
                .filter { selectedAssetIDs.contains($0.id) || $0.sourceMediaID.map(selectedAssetIDs.contains) == true }
                .map(\.id)),
            name: name,
            compositionID: compositionID
        ) else {
            showNotice("The selected layers could not be precomposed.")
            return
        }
        guard let replacement = project.compositions.first(where: { $0.id == compositionID })?
            .layers.first(where: { $0.precompositionID == nestedID }) else {
            commitExplicitTimelineTransaction(from: historySnapshot)
            store.save(project)
            showNotice("The precomposition was created, but its parent layer could not be selected.")
            return
        }
        selectedAssetID = replacement.id
        selectedAssetIDs = [replacement.id]
        isSelectionMode = false
        commitExplicitTimelineTransaction(from: historySnapshot)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func duplicateSelectedLayer() {
        guard let selectedAssetID else { return }
        selectedAssetIDs = [selectedAssetID]
        duplicateSelectedLayers()
    }

    private func copySelectedLayer() {
        copiedAsset = selectedAsset
        if copiedAsset != nil { showNotice("Layer copied. Use Paste Layer to create another layer referencing the same imported media.") }
    }

    private func pasteLayer() {
        guard var copy = copiedAsset else { return }
        copy.id = UUID()
        copy.originalName = "\(copy.originalName) Copy"
        project.media.append(copy)
        store.save(project)
        selectedAssetID = copy.id
    }

    private func copyStyle() {
        copiedStyleColor = selectedAsset?.labelColor
        showNotice("Layer label style copied.")
    }

    private func pasteStyle() {
        guard let copiedStyleColor = copiedStyleColor else { return }
        guard let selectedAssetID = selectedAssetID else { return }
        guard let index = project.media.firstIndex(where: { $0.id == selectedAssetID }) else { return }
        project.media[index].labelColor = copiedStyleColor
        store.save(project)
        showNotice("Copied layer label style applied.")
    }

    private func moveSelectedLayer(by direction: Int) {
        guard let id = selectedAssetID,
              let composition = activeComposition else { return }
        let orderedLayers = composition.layers.enumerated().sorted {
            if $0.element.trackIndex != $1.element.trackIndex {
                return $0.element.trackIndex > $1.element.trackIndex
            }
            return $0.offset < $1.offset
        }.map(\.element)
        guard let index = orderedLayers.firstIndex(where: { $0.id == id || $0.sourceMediaID == id }) else { return }
        let sourceLayerID = orderedLayers[index].id
        let targetIndex = direction > 0 ? index - 1 : index + 1
        guard orderedLayers.indices.contains(targetIndex) else { return }
        if direction > 0 {
            reorderTimelineLayer(sourceLayerID, before: orderedLayers[targetIndex].id)
        } else {
            reorderTimelineLayer(orderedLayers[targetIndex].id, before: sourceLayerID)
        }
    }

    private func deleteSelectedLayer() {
        guard let asset = selectedAsset, !layerLocked else { return }
        if [.precomposition, .shape, .text].contains(asset.kind) {
            removeGraphLayer(asset.id)
        } else if let source = project.media.first(where: { $0.id == asset.id }) {
            if copiedAsset?.relativePath == source.relativePath { copiedAsset = nil }
            project = store.removeMedia(source, from: project)
        }
        selectedAssetID = nil
        layerHidden = false
    }

    private func replaceSelectedMedia() {
        guard let selectedAsset, [.video, .image, .audio].contains(selectedAsset.kind) else { return }
        replaceTargetID = selectedAssetID
        showingImportSourceDialog = true
    }

    private func loadAudioWaveforms() {
        let activeAudioIDs = Set((activeComposition?.layers ?? []).compactMap { layer -> UUID? in
            guard layer.source == .media,
                  let mediaID = layer.sourceMediaID,
                  project.media.first(where: { $0.id == mediaID })?.kind == .audio else { return nil }
            return mediaID
        })

        for id in Array(waveformTasks.keys) where !activeAudioIDs.contains(id) {
            waveformTasks[id]?.cancel()
            waveformTasks[id] = nil
            waveformTaskTokens[id] = nil
            audioWaveforms[id] = nil
        }

        for mediaID in activeAudioIDs where audioWaveforms[mediaID] == nil && waveformTasks[mediaID] == nil {
            guard let asset = project.media.first(where: { $0.id == mediaID }),
                  let url = try? repository.mediaURL(for: asset, projectID: project.id) else { continue }
            let token = UUID()
            waveformTaskTokens[mediaID] = token
            waveformTasks[mediaID] = Task { @MainActor in
                defer {
                    if waveformTaskTokens[mediaID] == token {
                        waveformTasks[mediaID] = nil
                        waveformTaskTokens[mediaID] = nil
                    }
                }
                do {
                    let waveform = try await AudioWaveformService().waveform(for: url)
                    guard !Task.isCancelled, waveformTaskTokens[mediaID] == token else { return }
                    audioWaveforms[mediaID] = waveform
                } catch {
                    if !Task.isCancelled, waveformTaskTokens[mediaID] == token {
                        audioWaveforms[mediaID] = nil
                    }
                }
            }
        }
    }

    private func extractAudioFromSelectedVideo(_ videoAsset: MediaAsset) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let videoLayerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.sourceMediaID == videoAsset.id }) else { return }
        let videoLayer = project.compositions[compositionIndex].layers[videoLayerIndex]

        let originalAudioSettings = videoLayer.audioSettings ?? TimelineAudioSettings()
        var mutedVideo = project.compositions[compositionIndex].layers[videoLayerIndex]
        mutedVideo.audioSettings = originalAudioSettings
        mutedVideo.audioSettings?.isMuted = true
        project.compositions[compositionIndex].layers[videoLayerIndex] = mutedVideo

        var audioAsset = videoAsset
        audioAsset.id = UUID()
        audioAsset.originalName = (videoAsset.originalName as NSString).deletingPathExtension + " Audio.m4a"
        audioAsset.kind = .audio
        audioAsset.relativePath = videoAsset.relativePath
        project.media.append(audioAsset)

        let sourceClips = videoLayer.clips.isEmpty
            ? [TimelineClip(mediaID: videoAsset.id, trackIndex: videoLayer.trackIndex, startFrame: videoLayer.startFrame, durationFrames: videoLayer.durationFrames)]
            : videoLayer.clips
        for sourceClip in sourceClips {
            var audioClip = sourceClip
            audioClip.id = UUID()
            audioClip.mediaID = audioAsset.id
            audioClip.trackIndex = 0
            guard TimelineGraphEngine.insertMediaClip(
                audioClip,
                for: audioAsset,
                into: &project,
                compositionID: compositionID
            ) else {
                project.media.removeAll { $0.id == audioAsset.id }
                return
            }
        }

        if let audioLayerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.sourceMediaID == audioAsset.id }) {
            project.compositions[compositionIndex].layers[audioLayerIndex].audioSettings = originalAudioSettings
        }
        persistTimelineEdit(in: compositionID)
        selectedAssetID = audioAsset.id
        refreshAudioMix()
    }

    private func showMediaInformation() {
        guard let asset = selectedAsset else { return }
        mediaInformationAsset = asset
    }

    private func chooseTool(_ tool: EditorTool) {
        selectedTool = tool
        switch tool {
        case .shape:
            showingShapePicker = true
        case .text:
            addTextLayer()
        case .media, .audio, .select:
            break
        case .elements:
            showingElementsPanel = true
        case .presets:
            if selectedTimelineLayer != nil {
                showingPresetSettings = true
            } else {
                showNotice("Select a layer before opening presets.")
            }
        case .vector:
            showingMore = true
        case .captions, .threeD, .drawing:
            showNotice("\(tool.title) is unavailable because its engine is not implemented.")
        }
    }

    private func updateSelectedLayerBlendSettings(_ mode: TimelineBlendMode, _ opacity: Double) {
        guard selectedLayerCanEdit else { return }
        guard let id = selectedAssetID else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[index].layers.firstIndex(where: { $0.id == id || $0.sourceMediaID == id }) else { return }
        project.compositions[index].layers[layerIndex].blendMode = mode
        project.compositions[index].layers[layerIndex].transform.opacity = min(max(opacity.isFinite ? opacity : 100, 0), 100)
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func updateSelectedClipSpeed(_ requestedRate: Double) {
        guard selectedLayerCanEdit else { return }
        let rate = min(max(requestedRate.isFinite ? requestedRate : 1, 0.25), 4)
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerID = selectedAssetID,
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == layerID || $0.sourceMediaID == layerID }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        guard let clipIndex = layer.clips.firstIndex(where: { currentFrame >= $0.startFrame && currentFrame < $0.endFrame })
                ?? layer.clips.indices.first else { return }
        var clip = layer.clips[clipIndex]
        let oldSourceFrameSpan = max(
            Int((Double(max(clip.durationFrames - 1, 0)) * clip.playbackRate).rounded()) + 1,
            1
        )
        let destinationDuration = max(
            Int(ceil((Double(oldSourceFrameSpan) - 0.5) / rate)),
            1
        )
        clip.playbackRate = rate
        clip.durationFrames = destinationDuration
        clip.durationFrames = min(clip.durationFrames, clip.maximumPlayableDurationFrames)
        guard clip.durationFrames > 0 else { return }
        layer.clips[clipIndex] = clip
        let firstFrame = layer.clips.map(\.startFrame).min() ?? clip.startFrame
        let lastFrame = layer.clips.map(\.endFrame).max() ?? clip.endFrame
        layer.startFrame = firstFrame
        layer.durationFrames = max(lastFrame - firstFrame, 1)
        project.compositions[compositionIndex].layers[layerIndex] = layer
        if compositionID == project.rootCompositionID, let mediaID = layer.sourceMediaID {
            let updatedByID = Dictionary(uniqueKeysWithValues: layer.clips.map { ($0.id, $0) })
            project.clips.removeAll { $0.mediaID == mediaID && !updatedByID.keys.contains($0.id) }
            project.clips = project.clips.map { updatedByID[$0.id] ?? $0 }
            project.clips.append(contentsOf: layer.clips.filter { clip in !project.clips.contains(where: { $0.id == clip.id }) })
        }
        persistTimelineEdit(in: compositionID)
        refreshAudioMix()
        refreshCompositionPreview(idle: false)
        if playbackDriver.isPlaying {
            player?.playImmediately(atRate: Float(rate))
        }
    }

    private func updateSelectedLayerAudioSettings(_ settings: TimelineAudioSettings) {
        guard selectedLayerCanEdit else { return }
        guard let id = selectedAssetID else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[index].layers.firstIndex(where: { $0.id == id || $0.sourceMediaID == id }) else { return }
        var layer = project.compositions[index].layers[layerIndex]
        let previous = layer.audioSettings ?? TimelineAudioSettings()
        var updated = settings
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame)
        if previous.volume != settings.volume,
           autoKeyframeEnabled || (updated.volumeKeyframes ?? []).contains(where: { $0.property == "audioVolume" }) {
            updated.volumeKeyframes = TimelineGraphEngine.addKeyframe(
                updated.volumeKeyframes ?? [],
                property: "audioVolume",
                frame: localFrame,
                values: [settings.volume],
                interpolation: .easeInOut
            )
        }
        layer.audioSettings = updated
        project.compositions[index].layers[layerIndex] = layer
        store.save(project)
        refreshAudioMix()
    }

    private func updateSelectedLayerPackageEffects(_ effects: [TimelinePackageEffect]) {
        guard let id = selectedAssetID else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let index = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[index].layers.firstIndex(where: { $0.id == id || $0.sourceMediaID == id }),
              TimelineFrameScheduler.canEditLayer(project.compositions[index].layers[layerIndex].id, in: project.compositions[index]) else { return }
        var layer = project.compositions[index].layers[layerIndex]
        let previousEffects = layer.packageEffects ?? []
        var updatedEffects = effects
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame)
        for effectIndex in updatedEffects.indices {
            guard let previous = previousEffects.first(where: { $0.id == updatedEffects[effectIndex].id }) else { continue }
            let changedParameters = updatedEffects[effectIndex].parameters.filter { name, value in
                previous.parameters[name] != value
            }
            guard !changedParameters.isEmpty else { continue }
            var keyframes = updatedEffects[effectIndex].keyframes ?? []
            for (name, value) in changedParameters where autoKeyframeEnabled || keyframes.contains(where: { $0.property == name }) {
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: name,
                    frame: localFrame,
                    values: [value],
                    interpolation: .easeInOut
                )
            }
            updatedEffects[effectIndex].keyframes = keyframes.isEmpty ? nil : keyframes
        }
        layer.packageEffects = updatedEffects
        project.compositions[index].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedLayerEffects(_ effects: [TimelineEffect]) {
        guard let id = selectedAssetID else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard
              let index = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[index].layers.firstIndex(where: { $0.id == id || $0.sourceMediaID == id }),
              TimelineFrameScheduler.canEditLayer(project.compositions[index].layers[layerIndex].id, in: project.compositions[index]) else { return }
        project.compositions[index].layers[layerIndex].effects = effects
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func addShapeLayer(_ kind: TimelineShapeKind) {
        guard let id = TimelineGraphEngine.addShape(to: &project, kind: kind, name: kind.title, compositionID: activeCompositionID, atFrame: currentFrame) else { return }
        store.save(project)
        selectedAssetID = id
        selectedAssetIDs = [id]
        isSelectionMode = false
        refreshCompositionPreview(idle: false)
        layerHidden = false
    }

    private func addTextLayer() {
        guard let id = TimelineGraphEngine.addTextLayer(to: &project, text: "Text", compositionID: activeCompositionID, atFrame: currentFrame) else { return }
        store.save(project)
        selectedAssetID = id
        selectedAssetIDs = [id]
        isSelectionMode = false
        closePropertyPanels()
        showingTextSettings = true
    }

    private func applyLayerPreset(_ preset: TimelineLayerPreset) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        layer.transform = preset.transform
        layer.border = preset.border
        layer.shadow = preset.shadow
        layer.blendMode = preset.blendMode
        layer.effects = preset.effects
        layer.packageEffects = preset.packageEffects
        if layer.source == .shape, let shape = preset.shape {
            layer.shape = shape
        }
        if layer.source == .text, let textStyle = preset.textStyle {
            layer.textStyle = textStyle
        }
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshAudioMix()
        refreshCompositionPreview(idle: false)
    }

    private func previewSelectedLayerAppearance(
        _ border: TimelineLayerBorder?,
        _ shadow: TimelineLayerShadow?,
        _ blendMode: TimelineBlendMode,
        _ opacity: Double
    ) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        project.compositions[compositionIndex].layers[layerIndex].border = border
        project.compositions[compositionIndex].layers[layerIndex].shadow = shadow
        project.compositions[compositionIndex].layers[layerIndex].blendMode = blendMode
        project.compositions[compositionIndex].layers[layerIndex].transform.opacity = min(max(opacity.isFinite ? opacity : 100, 0), 100)
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedLayerAppearance(
        _ border: TimelineLayerBorder?,
        _ shadow: TimelineLayerShadow?,
        _ blendMode: TimelineBlendMode,
        _ opacity: Double
    ) {
        previewSelectedLayerAppearance(border, shadow, blendMode, opacity)
        store.save(project)
    }

    private func previewSelectedShape(_ shape: TimelineShape) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        project.compositions[compositionIndex].layers[layerIndex].shape = shape
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedShape(_ shape: TimelineShape, baseline: TimelineShape? = nil) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        var updatedShape = shape
        let previousOperators = baseline?.operators ?? layer.shape?.operators ?? []
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame)
        if var operators = updatedShape.operators {
            for operatorIndex in operators.indices {
                guard let previous = previousOperators.first(where: { $0.id == operators[operatorIndex].id }) else { continue }
                let current = operators[operatorIndex]
                var keyframes = current.keyframes ?? []
                if previous.startPercent != current.startPercent,
                   autoKeyframeEnabled || keyframes.contains(where: { $0.property == "trimStart" }) {
                    keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "trimStart", frame: localFrame, values: [current.startPercent], interpolation: .easeInOut)
                }
                if previous.endPercent != current.endPercent,
                   autoKeyframeEnabled || keyframes.contains(where: { $0.property == "trimEnd" }) {
                    keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "trimEnd", frame: localFrame, values: [current.endPercent], interpolation: .easeInOut)
                }
                if previous.offsetPercent != current.offsetPercent,
                   autoKeyframeEnabled || keyframes.contains(where: { $0.property == "trimOffset" }) {
                    keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "trimOffset", frame: localFrame, values: [current.offsetPercent], interpolation: .easeInOut)
                }
                operators[operatorIndex].keyframes = keyframes.isEmpty ? nil : keyframes
            }
            updatedShape.operators = operators
        }
        layer.shape = updatedShape
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func updateSelectedTimeRemap(
        _ keyframes: [TimelineKeyframe]?,
        _ interpolation: TimelineTimeRemapInterpolation
    ) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        let normalized = keyframes?.map { keyframe -> TimelineKeyframe in
            var updated = keyframe
            updated.property = "timeRemap"
            return updated
        }.sorted { $0.frame < $1.frame }
        project.compositions[compositionIndex].layers[layerIndex].timeRemapKeyframes = normalized?.isEmpty == false ? normalized : nil
        project.compositions[compositionIndex].layers[layerIndex].timeRemapInterpolation = normalized?.isEmpty == false ? interpolation : nil
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func updateTimelineLayerKeyframes(_ assetID: UUID, _ keyframes: [TimelineKeyframe]) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                  $0.id == assetID || $0.sourceMediaID == assetID
              }) else { return }
        let layerID = project.compositions[compositionIndex].layers[layerIndex].id
        guard TimelineFrameScheduler.canEditLayer(layerID, in: project.compositions[compositionIndex]) else { return }

        let preferredIDs = Set(keyframes.map(\.id))
        project.compositions[compositionIndex].layers[layerIndex].applyDisplayKeyframes(
            TimelineKeyframeEditing.canonicalized(keyframes, preferring: preferredIDs)
        )
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func previewSelectedKeyframes(_ keyframes: [TimelineKeyframe]) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]) else { return }
        project.compositions[compositionIndex].layers[layerIndex].applyDisplayKeyframes(keyframes)
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedKeyframes(_ keyframes: [TimelineKeyframe]) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]) else { return }
        project.compositions[compositionIndex].layers[layerIndex].applyDisplayKeyframes(
            TimelineKeyframeEditing.canonicalized(keyframes, preferring: Set(keyframes.map(\.id)))
        )
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func updateTransformFromPreviewOverlay(_ transform: TimelineTransform, isEditing: Bool) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: {
                  $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID
              }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        guard TimelineFrameScheduler.canEditLayer(layer.id, in: project.compositions[compositionIndex]) else { return }
        if isEditing, pendingHistorySnapshot == nil {
            beginTimelineHistoryTransaction()
        }

        let composition = project.compositions[compositionIndex]
        let previousLocal = frameCompositor.evaluatedTransform(for: layer, composition: composition, frame: currentFrame)
        guard let updatedLocal = frameCompositor.localTransform(
            fromResolvedTransform: transform,
            for: layer,
            composition: composition,
            frame: currentFrame
        ) else { return }
        let localFrame = TimelineKeyframeEditing.localFrame(
            compositionFrame: currentFrame,
            layerStartFrame: layer.startFrame
        )
        let mutation = TimelineTransformMutation.applying(
            updated: updatedLocal,
            baseline: previousLocal,
            baseTransform: layer.transform,
            keyframes: layer.keyframes,
            frame: localFrame,
            autoKeyframeEnabled: autoKeyframeEnabled
        )

        let didChange = layer.transform != mutation.baseTransform || layer.keyframes != mutation.keyframes
        if didChange {
            layer.transform = mutation.baseTransform
            layer.keyframes = mutation.keyframes
            project.compositions[compositionIndex].layers[layerIndex] = layer
            TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
            refreshLiveCompositionPreview()
        }

        if !isEditing {
            commitPendingHistoryTransaction()
            store.save(project)
            refreshCompositionPreview(idle: false)
        }
    }

    private func previewSelectedLayerTransform(_ transform: TimelineTransform, keyframes: [TimelineKeyframe]) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        let normalizedKeyframes = TimelineKeyframeEditing.canonicalized(keyframes)
        guard layer.transform != transform || layer.keyframes != normalizedKeyframes else { return }
        layer.transform = transform
        layer.keyframes = normalizedKeyframes
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedLayerTransform(
        _ transform: TimelineTransform,
        _ editedKeyframes: [TimelineKeyframe]
    ) {
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }),
              TimelineFrameScheduler.canEditLayer(project.compositions[compositionIndex].layers[layerIndex].id, in: project.compositions[compositionIndex]) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        let sortedKeyframes = TimelineKeyframeEditing.canonicalized(editedKeyframes)
        guard layer.transform != transform || layer.keyframes != sortedKeyframes else {
            store.save(project)
            return
        }
        layer.transform = transform
        layer.keyframes = sortedKeyframes
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func previewSelectedTextSettings(_ text: String, _ style: TimelineTextStyle, _ animators: [TimelineTextAnimator]) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        let value = text.trimmingCharacters(in: .newlines)
        layer.text = value
        layer.name = value.isEmpty ? "Text" : String(value.prefix(32))
        layer.textStyle = style
        layer.textAnimators = animators.isEmpty ? nil : animators
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        refreshLiveCompositionPreview()
    }

    private func updateSelectedTextSettings(
        _ text: String,
        _ style: TimelineTextStyle,
        _ animators: [TimelineTextAnimator],
        baselineAnimators: [TimelineTextAnimator]? = nil
    ) {
        guard selectedLayerCanEdit else { return }
        let compositionID = activeCompositionID ?? project.rootCompositionID
        guard let compositionIndex = project.compositions.firstIndex(where: { $0.id == compositionID }),
              let layerIndex = project.compositions[compositionIndex].layers.firstIndex(where: { $0.id == selectedAssetID || $0.sourceMediaID == selectedAssetID }) else { return }
        var layer = project.compositions[compositionIndex].layers[layerIndex]
        let value = text.trimmingCharacters(in: .newlines)
        let previousAnimators = baselineAnimators ?? layer.textAnimators ?? []
        var updatedAnimators = animators
        let localFrame = TimelineKeyframeEditing.localFrame(compositionFrame: currentFrame, layerStartFrame: layer.startFrame)
        for animatorIndex in updatedAnimators.indices {
            guard let previous = previousAnimators.first(where: { $0.id == updatedAnimators[animatorIndex].id }) else { continue }
            let current = updatedAnimators[animatorIndex]
            var keyframes = current.keyframes ?? []
            if previous.opacity != current.opacity,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "opacity" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "opacity", frame: localFrame, values: [current.opacity], interpolation: .easeInOut)
            }
            if previous.positionX != current.positionX || previous.positionY != current.positionY,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "position" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "position", frame: localFrame, values: [current.positionX, current.positionY], interpolation: .easeInOut)
            }
            if previous.scaleX != current.scaleX || previous.scaleY != current.scaleY,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "scale" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "scale", frame: localFrame, values: [current.scaleX, current.scaleY], interpolation: .easeInOut)
            }
            if previous.tracking != current.tracking,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "tracking" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "tracking", frame: localFrame, values: [current.tracking], interpolation: .easeInOut)
            }
            if previous.rangeSelector.start != current.rangeSelector.start,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "rangeStart" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "rangeStart", frame: localFrame, values: [current.rangeSelector.start], interpolation: .easeInOut)
            }
            if previous.rangeSelector.end != current.rangeSelector.end,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "rangeEnd" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "rangeEnd", frame: localFrame, values: [current.rangeSelector.end], interpolation: .easeInOut)
            }
            if previous.rangeSelector.offset != current.rangeSelector.offset,
               autoKeyframeEnabled || keyframes.contains(where: { $0.property == "rangeOffset" }) {
                keyframes = TimelineGraphEngine.addKeyframe(keyframes, property: "rangeOffset", frame: localFrame, values: [current.rangeSelector.offset], interpolation: .easeInOut)
            }
            updatedAnimators[animatorIndex].keyframes = keyframes.isEmpty ? nil : keyframes
        }
        layer.text = value
        layer.name = value.isEmpty ? "Text" : String(value.prefix(32))
        layer.textStyle = style
        layer.textAnimators = updatedAnimators.isEmpty ? nil : updatedAnimators
        project.compositions[compositionIndex].layers[layerIndex] = layer
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &project, compositionID: compositionID)
        store.save(project)
        refreshCompositionPreview(idle: false)
    }

    private func showNotice(_ message: String) {
        notice = message
        showingNotice = true
    }
}

private struct MoreEditorToolsPanel: View {
    let onDrawPath: () -> Void
    let onAddShape: (TimelineShapeKind) -> Void
    @Environment(\.dismiss) private var dismiss

    private let tools: [(String, String, TimelineShapeKind?)] = [
        ("Rectangle", "rectangle", .rectangle),
        ("Ellipse", "circle", .ellipse),
        ("Polygon", "pentagon", .polygon),
        ("Star", "star", .star)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FlowSectionLabel(title: "Vector Tools")
                    Button {
                        onDrawPath()
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(FlowTheme.accent)
                                .frame(width: 34, height: 34)
                                .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Draw with Points")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text("Create an editable point-defined path")
                                    .font(.system(size: 9))
                                    .foregroundStyle(FlowTheme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(FlowTheme.subtleText)
                        }
                        .padding(9)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(tools, id: \.0) { item in
                            Button {
                                if let kind = item.2 { onAddShape(kind) }
                                dismiss()
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: item.1)
                                        .font(.system(size: 19, weight: .medium))
                                        .foregroundStyle(FlowTheme.accent)
                                    Text(item.0)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(FlowTheme.primaryText)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 66)
                                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
                            }
                            .buttonStyle(FlowEditorControlButtonStyle())
                        }
                    }
                    FlowUnavailableFeatureRow(
                        title: "Import SVG",
                        detail: "SVG parsing and conversion to editable Flow paths are not implemented.",
                        symbol: "doc.badge.arrow.up"
                    )
                    FlowUnavailableFeatureRow(
                        title: "Import Layered PSD",
                        detail: "Layer extraction and PSD-to-composition mapping are not implemented.",
                        symbol: "square.3.layers.3d"
                    )
                }
                .padding(12)
            }
            .background(FlowTheme.background)
            .navigationTitle("Vector")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct TimelineMarkerEditorPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var marker: TimelineMarker
    @State private var frameText: String
    let frameRate: Int
    let currentFrame: Int
    let onSave: (TimelineMarker) -> Void
    let onDelete: (UUID) -> Void
    let onCopy: (TimelineMarker) -> Void
    let onPaste: () -> Void
    let canPaste: Bool

    init(
        marker: TimelineMarker,
        frameRate: Int,
        currentFrame: Int,
        onSave: @escaping (TimelineMarker) -> Void,
        onDelete: @escaping (UUID) -> Void,
        onCopy: @escaping (TimelineMarker) -> Void,
        onPaste: @escaping () -> Void,
        canPaste: Bool
    ) {
        _marker = State(initialValue: marker)
        _frameText = State(initialValue: String(marker.frame))
        self.frameRate = frameRate
        self.currentFrame = currentFrame
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCopy = onCopy
        self.onPaste = onPaste
        self.canPaste = canPaste
    }

    private var editingFrame: Int {
        max(Int(frameText) ?? marker.frame, 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Marker") {
                    TextField("Marker name", text: $marker.title)
                    HStack {
                        Label("Current Frame", systemImage: "film")
                        Spacer()
                        Text("\(editingFrame)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Label("Time", systemImage: "clock")
                        Spacer()
                        Text(TimelineTimebase.timecode(for: editingFrame, frameRate: frameRate))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Label("Position (frames)", systemImage: "arrow.left.and.right")
                        Spacer()
                        TextField("Frame", text: $frameText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                            .monospacedDigit()
                    }
                    Picker("Color", selection: $marker.color) {
                        ForEach(["Orange", "Yellow", "Green", "Blue", "Purple", "Red", "White"], id: \.self) { color in
                            Text(color).tag(color)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section {
                    Button {
                        onCopy(marker)
                    } label: {
                        Label("Copy Marker", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    Button {
                        onPaste()
                    } label: {
                        Label("Paste Marker at Playhead (Frame \(currentFrame))", systemImage: "doc.on.clipboard")
                    }
                    .disabled(!canPaste)
                    .buttonStyle(FlowEditorControlButtonStyle())
                    Button(role: .destructive) {
                        onDelete(marker.id)
                        dismiss()
                    } label: {
                        Label("Delete Marker", systemImage: "trash")
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                }
            }
            .navigationTitle("Marker Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(FlowEditorControlButtonStyle())
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let frame = Int(frameText), frame >= 0 {
                            marker.frame = frame
                        }
                        onSave(marker)
                        dismiss()
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                }
            }
        }
        .tint(FlowTheme.accent)
        .preferredColorScheme(.dark)
    }
}

private struct EditorProjectChangeObserver: ViewModifier {
    let project: EditorProject
    let action: (EditorProject) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: project, perform: action)
    }
}


private struct TimelineResizableWorkspace<Preview: View, Transport: View, Header: View, Timeline: View>: View {
    let initialHeight: CGFloat
    let minimumHeight: CGFloat
    let maximumHeight: CGFloat
    let previewMinimumHeight: CGFloat
    let onHeightCommit: (CGFloat) -> Void
    let preview: Preview
    let transport: Transport
    let header: Header
    let timeline: Timeline

    @State private var height: CGFloat
    @State private var dragStartHeight: CGFloat?

    init(
        initialHeight: CGFloat,
        minimumHeight: CGFloat,
        maximumHeight: CGFloat,
        previewMinimumHeight: CGFloat,
        onHeightCommit: @escaping (CGFloat) -> Void,
        @ViewBuilder preview: () -> Preview,
        @ViewBuilder transport: () -> Transport,
        @ViewBuilder header: () -> Header,
        @ViewBuilder timeline: () -> Timeline
    ) {
        self.initialHeight = initialHeight
        self.minimumHeight = minimumHeight
        self.maximumHeight = maximumHeight
        self.previewMinimumHeight = previewMinimumHeight
        self.onHeightCommit = onHeightCommit
        self.preview = preview()
        self.transport = transport()
        self.header = header()
        self.timeline = timeline()
        _height = State(initialValue: initialHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: previewMinimumHeight)
            transport
            resizeHandle
            header
            timeline
                .frame(height: height)
                .transaction { $0.animation = nil }
        }
        .onChange(of: initialHeight) { updatedHeight in
            guard dragStartHeight == nil else { return }
            height = min(max(updatedHeight, minimumHeight), maximumHeight)
        }
        .onChange(of: maximumHeight) { updatedMaximum in
            guard dragStartHeight == nil else { return }
            height = min(max(height, minimumHeight), updatedMaximum)
        }
        .onChange(of: minimumHeight) { updatedMinimum in
            guard dragStartHeight == nil else { return }
            height = min(max(height, updatedMinimum), maximumHeight)
        }
    }

    private var resizeHandle: some View {
        Capsule()
            .fill(FlowTheme.secondaryText.opacity(0.55))
            .frame(width: 38, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: EditorWorkspaceLayoutMetrics.resizeHandleHeight)
            .background(FlowTheme.surface)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if dragStartHeight == nil { dragStartHeight = height }
                        let start = dragStartHeight ?? height
                        let updated = min(max(start - value.translation.height, minimumHeight), maximumHeight)
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { height = updated }
                    }
                    .onEnded { _ in
                        dragStartHeight = nil
                        onHeightCommit(height)
                    }
            )
            .accessibilityIdentifier("editor.timeline.resizeHandle")
            .accessibilityLabel("Resize timeline")
            .accessibilityHint("Drag vertically to change the timeline height")
    }
}
