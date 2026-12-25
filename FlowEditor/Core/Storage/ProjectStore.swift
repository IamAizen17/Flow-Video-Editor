import Foundation
import ImageIO
import SwiftUI


enum FlowAIProjectMediaError: LocalizedError {
    case unsupportedFile
    case projectUnavailable
    case projectSaveFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFile: return "This AI result file type cannot be added to a FLOW project."
        case .projectUnavailable: return "The selected FLOW project is no longer available."
        case .projectSaveFailed(let reason): return "The AI result was copied, but the project could not be saved: \(reason)"
        }
    }
}

@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [EditorProject] = []
    @Published var lastError: String?

    private let repository: ProjectRepository
    private let importer = MediaImporter()
    private var pendingSaves: [UUID: EditorProject] = [:]
    private var saveTasks: [UUID: Task<Void, Never>] = [:]
    private var saveWriteTasks: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]

    init(repository: ProjectRepository = ProjectRepository()) {
        self.repository = repository
        refresh()
    }

    func refresh() {
        do {
            let result = try repository.loadProjects()
            projects = result.projects
            lastError = result.warnings.isEmpty ? nil : result.warnings.joined(separator: "\n")
        } catch {
            lastError = "Unable to load projects: \(error.localizedDescription)"
        }
    }

    func createProject(
        name: String,
        width: Int = 1080,
        height: Int = 1080,
        frameRate: Int = 30,
        backgroundHex: String = "#080B0C",
        aspectPreset: String? = nil
    ) -> EditorProject? {
        let baseName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Project" : name
        let uniqueName = availableName(for: baseName)
        let project = EditorProject.make(
            name: uniqueName,
            width: width,
            height: height,
            frameRate: frameRate,
            backgroundHex: backgroundHex,
            aspectPreset: aspectPreset
        )
        do {
            try repository.save(project)
            projects.insert(project, at: 0)
            lastError = nil
            return project
        } catch {
            lastError = "Unable to create project: \(error.localizedDescription)"
            return nil
        }
    }

    func rename(_ project: EditorProject, to name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            lastError = "Project name cannot be empty."
            return
        }
        var updated = project
        updated.name = cleaned
        save(updated)
    }

    func duplicate(_ project: EditorProject) {
        var copy = project
        copy.id = UUID()
        copy.name = availableName(for: "\(project.name) Copy")
        copy.createdAt = Date()
        copy.modifiedAt = copy.createdAt
        do {
            try repository.copyMedia(from: project.id, to: copy.id)
            try repository.save(copy)
            projects.insert(copy, at: 0)
            lastError = nil
        } catch {
            try? repository.removeProjectStorage(copy.id)
            lastError = "Unable to duplicate project: \(error.localizedDescription)"
        }
    }

    func delete(_ project: EditorProject) {
        deleteProjects(withIDs: [project.id])
    }

    func deleteProjects(withIDs ids: Set<UUID>) {
        var failures: [String] = []
        for id in ids {
            do {
                try repository.removeProjectStorage(id)
                projects.removeAll { $0.id == id }
            } catch {
                let name = projects.first(where: { $0.id == id })?.name ?? id.uuidString
                failures.append("\(name): \(error.localizedDescription)")
            }
        }
        lastError = failures.isEmpty ? nil : "Some projects could not be deleted: \(failures.joined(separator: "; "))"
    }

    func exportProject(_ project: EditorProject, includeMedia: Bool) async -> Data? {
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                let repository = ProjectRepository()
                let media = includeMedia ? try repository.exportMediaFiles(for: project) : []
                return try ProjectPackageService.encode(
                    project: project,
                    includeMedia: includeMedia,
                    mediaFiles: media
                )
            }.value
            lastError = nil
            return data
        } catch {
            lastError = "Unable to export project: \(error.localizedDescription)"
            return nil
        }
    }

    func relinkMissingMedia(from urls: [URL], in project: EditorProject) async -> String? {
        var updated = project
        var relinked = 0
        var failures: [String] = []
        let mediaDirectory: URL
        do {
            mediaDirectory = try repository.mediaDirectory(for: project.id)
        } catch {
            lastError = "Unable to prepare media storage: \(error.localizedDescription)"
            return nil
        }

        for url in urls {
            guard let index = updated.media.firstIndex(where: {
                $0.relativePath.isEmpty && $0.originalName.localizedCaseInsensitiveCompare(url.lastPathComponent) == .orderedSame
            }) else {
                failures.append("\(url.lastPathComponent): no matching missing media reference")
                continue
            }
            do {
                let imported = try await importer.importFile(from: url, to: mediaDirectory)
                var replacement = imported
                replacement.id = updated.media[index].id
                replacement.originalName = updated.media[index].originalName
                updated.media[index] = replacement
                relinked += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        guard relinked > 0 else {
            lastError = failures.isEmpty ? "No missing media files were selected." : failures.joined(separator: "\n")
            return nil
        }
        updated.modifiedAt = Date()
        do {
            try await repository.save(updated)
            updateSavedProject(updated)
            lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
            return "Relinked \(relinked) media file(s)." + (failures.isEmpty ? "" : " \(failures.count) file(s) were not matched or failed.")
        } catch {
            lastError = "Unable to save relinked media: \(error.localizedDescription)"
            return nil
        }
    }

    func importAlightMotionXML(data: Data, fileName: String) async -> String? {
        lastError = nil
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try AlightMotionXMLImporter.parse(data: data, fileName: fileName)
            }.value
            var project = result.project
            project.name = availableName(for: project.name)
            project.createdAt = Date()
            project.modifiedAt = project.createdAt
            try await Task.detached(priority: .utility) {
                try ProjectRepository().save(project)
            }.value
            projects.insert(project, at: 0)
            lastError = nil
            var details = "\(project.media.count) media reference(s) need relinking."
            if result.unsupportedEffectCount > 0 {
                details += " \(result.unsupportedEffectCount) unsupported effect(s) were skipped."
            }
            if !result.warnings.isEmpty {
                details += " Review the import report for \(result.warnings.count) warning(s)."
            }
            return "Alight Motion project imported as an editable Flow project. " + details
        } catch {
            lastError = "Alight Motion XML import failed: \(error.localizedDescription)"
            return nil
        }
    }

    func importProject(data: Data, fileName: String) async -> String? {
        lastError = nil
        guard fileName.lowercased().hasSuffix(".flowproj") else {
            let extensionName = (fileName as NSString).pathExtension.lowercased()
            switch extensionName {
            case "aep":
                lastError = "After Effects .aep files are recognized, but conversion is not available yet. Flow needs a validated RIFX parser and a tested mapping for compositions, layers, keyframes, effects and footage before it can safely import this project."
            case "xml":
                lastError = "XML import needs a defined interchange profile and is not supported yet."
            default:
                lastError = "Only Flow .flowproj project files can be imported."
            }
            return nil
        }
        do {
            let package = try await Task.detached(priority: .userInitiated) {
                try ProjectPackageService.decode(data)
            }.value
            var project = package.project
            project.id = UUID()
            project.name = availableName(for: project.name)
            project.createdAt = Date()
            project.modifiedAt = project.createdAt
            try await Task.detached(priority: .utility) {
                try ProjectRepository().importPackagedProject(project, mediaFiles: package.mediaFiles)
            }.value
            projects.insert(project, at: 0)
            lastError = nil
            return package.mediaFiles.isEmpty
                ? "Project structure and editable layers imported. Media was not included in the package."
                : "Project and \(package.mediaFiles.count) media file(s) imported successfully."
        } catch {
            lastError = "Could not import project file: \(error.localizedDescription)"
            return nil
        }
    }

    func mergeProject(
        _ source: EditorProject,
        into target: EditorProject,
        includeMedia: Bool,
        compositionID: UUID? = nil
    ) -> EditorProject {
        var updated = target
        let targetCompositionID = compositionID ?? target.rootCompositionID
        guard let targetIndex = updated.compositions.firstIndex(where: { $0.id == targetCompositionID }),
              let sourceRoot = source.compositions.first(where: { $0.id == source.rootCompositionID }) else {
            lastError = "The selected project has no valid root composition."
            return target
        }

        var mediaMap: [UUID: UUID] = [:]
        var copiedAssets: [MediaAsset] = []
        if includeMedia {
            do {
                for asset in source.media {
                    let filename = URL(fileURLWithPath: asset.relativePath).lastPathComponent
                    let path = "Media/Imported-\(UUID().uuidString)/\(filename)"
                    let copied = try repository.copyMediaAsset(asset, from: source.id, to: target.id, relativePath: path)
                    mediaMap[asset.id] = copied.id
                    copiedAssets.append(copied)
                }
            } catch {
                for copied in copiedAssets { try? repository.deleteMedia(copied, from: target.id) }
                lastError = "Project media import failed: \(error.localizedDescription)"
                return target
            }
        }

        let compositionMap = Dictionary(uniqueKeysWithValues: source.compositions.map { ($0.id, UUID()) })
        var layerMapsByComposition: [UUID: [UUID: UUID]] = [:]
        for original in source.compositions {
            var layerMap: [UUID: UUID] = [:]
            for layer in original.layers {
                if layer.source == .media, includeMedia,
                   let sourceMediaID = layer.sourceMediaID,
                   let mappedMediaID = mediaMap[sourceMediaID] {
                    layerMap[layer.id] = mappedMediaID
                } else if layer.source != .media {
                    layerMap[layer.id] = UUID()
                }
            }
            layerMapsByComposition[original.id] = layerMap
        }
        var importedCompositions: [TimelineComposition] = []

        for original in source.compositions {
            let layerMap = layerMapsByComposition[original.id] ?? [:]
            var composition = original
            composition.id = compositionMap[original.id] ?? UUID()
            composition.name = "\(source.name) · \(original.name)"
            composition.layers = TimelineComposition.stableTrackOrder(original.layers.compactMap { originalLayer in
                if originalLayer.source == .media && !includeMedia { return nil }
                var layer = originalLayer
                layer.id = layerMap[originalLayer.id] ?? UUID()
                layer.sourceMediaID = originalLayer.sourceMediaID.flatMap { mediaMap[$0] }
                layer.precompositionID = originalLayer.precompositionID.flatMap { compositionMap[$0] }
                layer.parentLayerID = originalLayer.parentLayerID.flatMap { layerMap[$0] }
                layer.matteSourceLayerID = originalLayer.matteSourceLayerID.flatMap { layerMap[$0] }
                layer.clips = originalLayer.clips.compactMap { clip in
                    guard let mediaID = mediaMap[clip.mediaID] ?? layerMap[clip.mediaID] else { return nil }
                    var imported = clip
                    imported.id = UUID()
                    imported.mediaID = mediaID
                    return imported
                }
                return layer
            })
            importedCompositions.append(composition)
        }

        guard let importedRootID = compositionMap[source.rootCompositionID] else { return target }
        let rootLayer = TimelineLayer(
            name: source.name,
            trackIndex: TimelineEngine.nextAvailableTrackIndex(
                occupied: Set(updated.compositions[targetIndex].layers.map(\.trackIndex))
            ),
            source: .precomposition,
            precompositionID: importedRootID,
            followsPrecompositionDuration: true,
            durationFrames: sourceRoot.durationFrames
        )
        updated.compositions[targetIndex].layers.append(rootLayer)
        updated.compositions[targetIndex].layers = TimelineComposition.stableTrackOrder(updated.compositions[targetIndex].layers)
        updated.compositions.append(contentsOf: importedCompositions)
        updated.media.append(contentsOf: copiedAssets)
        updated.modifiedAt = Date()
        let rootBeforeSynchronization = updated.compositions.first(where: { $0.id == updated.rootCompositionID })
        TimelineGraphEngine.synchronizeRoot(project: &updated, incrementRevision: false)
        var invalidatedIDs: Set<UUID> = [targetCompositionID]
        let rootAfterSynchronization = updated.compositions.first(where: { $0.id == updated.rootCompositionID })
        if rootBeforeSynchronization != rootAfterSynchronization {
            invalidatedIDs.insert(updated.rootCompositionID)
        }
        TimelineGraphEngine.invalidateCompositionsAndAncestors(project: &updated, compositionIDs: invalidatedIDs)

        do {
            try repository.save(updated)
            if let index = projects.firstIndex(where: { $0.id == updated.id }) { projects[index] = updated }
            else { projects.insert(updated, at: 0) }
            projects.sort { $0.modifiedAt > $1.modifiedAt }
            lastError = nil
            return updated
        } catch {
            for copied in copiedAssets { try? repository.deleteMedia(copied, from: target.id) }
            lastError = "Project layers were not imported: \(error.localizedDescription)"
            return target
        }
    }

    func storageSize() -> Int64 {
        repository.storageSize()
    }

    func clearCache() {
        do {
            try repository.clearCache()
            lastError = nil
        } catch {
            lastError = "Unable to clear cache: \(error.localizedDescription)"
        }
    }

    func save(_ project: EditorProject) {
        var updated = project
        updated.modifiedAt = Date()
        updateSavedProject(updated)
        pendingSaves[updated.id] = updated
        saveTasks[updated.id]?.cancel()
        saveTasks[updated.id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await self?.persistPendingSave(updated.id)
        }
    }

    func flushPendingSaves(_ latestProject: EditorProject? = nil) async {
        if let latestProject {
            var latest = latestProject
            latest.modifiedAt = max(
                latest.modifiedAt,
                pendingSaves[latest.id]?.modifiedAt ?? latest.modifiedAt
            )
            pendingSaves[latest.id] = latest
        }
        let debounceTasks = Array(saveTasks.values)
        for task in debounceTasks { task.cancel() }
        saveTasks.removeAll()
        for task in debounceTasks { await task.value }

        let projectIDs = Set(pendingSaves.keys).union(saveWriteTasks.keys)
        for projectID in projectIDs {
            await persistPendingSave(projectID)
        }
    }

    private func persistPendingSave(_ projectID: UUID) async {
        saveTasks.removeValue(forKey: projectID)
        while true {
            if let inFlight = saveWriteTasks[projectID] {
                await inFlight.task.value
                if saveWriteTasks[projectID]?.token == inFlight.token {
                    saveWriteTasks.removeValue(forKey: projectID)
                }
                if Task.isCancelled { return }
            }

            guard let snapshot = pendingSaves.removeValue(forKey: projectID) else { return }
            let token = UUID()
            let writeTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.repository.save(snapshot)
                    self.updateSavedProject(snapshot)
                    self.lastError = nil
                } catch {
                    self.lastError = "Unable to save project: \(error.localizedDescription)"
                }
            }
            saveWriteTasks[projectID] = (token, writeTask)
            await writeTask.value
            if saveWriteTasks[projectID]?.token == token {
                saveWriteTasks.removeValue(forKey: projectID)
            }
            if Task.isCancelled || pendingSaves[projectID] == nil { return }
        }
    }

    private func updateSavedProject(_ project: EditorProject) {
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index] = project
        } else {
            projects.insert(project, at: 0)
        }
        projects.sort { $0.modifiedAt > $1.modifiedAt }
    }


    /// Adds a generated AI result to the project's media bin without creating a timeline clip.
    func addGeneratedMedia(from sourceURL: URL, to project: EditorProject) async throws -> EditorProject {
        let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tif", "tiff", "mov", "mp4", "m4v", "json", "csv"]
        let fileExtension = sourceURL.pathExtension.lowercased()
        guard allowedExtensions.contains(fileExtension),
              FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw FlowAIProjectMediaError.unsupportedFile
        }
        guard projects.contains(where: { $0.id == project.id }) else {
            throw FlowAIProjectMediaError.projectUnavailable
        }
        let sourceValues = try sourceURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard sourceValues.isRegularFile == true, (sourceValues.fileSize ?? 0) > 0 else {
            throw FlowAIProjectMediaError.unsupportedFile
        }

        let directory = try repository.mediaDirectory(for: project.id)
        let filename = "\(UUID().uuidString).\(fileExtension)"
        let destination = directory.appendingPathComponent(filename)
        do {
            try await Task.detached(priority: .utility) {
                try FileManager.default.copyItem(at: sourceURL, to: destination)
            }.value
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }

        guard let currentProject = projects.first(where: { $0.id == project.id }) else {
            try? FileManager.default.removeItem(at: destination)
            throw FlowAIProjectMediaError.projectUnavailable
        }

        let kind: MediaKind
        switch fileExtension {
        case "png", "jpg", "jpeg", "heic", "tif", "tiff": kind = .image
        case "mov", "mp4", "m4v": kind = .video
        default: kind = .unknown
        }

        let dimensions: (Int?, Int?)
        if kind == .image,
           let source = CGImageSourceCreateWithURL(destination as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            dimensions = (
                (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
            )
        } else {
            dimensions = (nil, nil)
        }

        let asset = MediaAsset(
            originalName: sourceURL.lastPathComponent,
            relativePath: "Media/\(filename)",
            kind: kind,
            pixelWidth: dimensions.0,
            pixelHeight: dimensions.1
        )
        var updated = currentProject
        updated.media.append(asset)
        updated.modifiedAt = Date()
        do {
            lastError = nil
            save(updated)
            await flushPendingSaves(updated)
            if let persistenceError = lastError {
                throw FlowAIProjectMediaError.projectSaveFailed(persistenceError)
            }
            guard let savedProject = projects.first(where: { $0.id == updated.id }) else {
                throw FlowAIProjectMediaError.projectUnavailable
            }
            return savedProject
        } catch {
            try? FileManager.default.removeItem(at: destination)
            if projects.contains(where: { $0.id == currentProject.id }) {
                updateSavedProject(currentProject)
            }
            throw error
        }
    }

    func importMedia(
        from urls: [URL],
        into project: EditorProject,
        duplicateDecisions: [URL: MediaImportDuplicateChoice] = [:],
        startFrame: Int = 0,
        compositionID: UUID? = nil,
        progress: @escaping @MainActor @Sendable (MediaImportProgress) -> Void = { _ in }
    ) async -> MediaImportBatchResult {
        var updated = project
        let targetCompositionID = compositionID ?? project.rootCompositionID
        guard updated.compositions.contains(where: { $0.id == targetCompositionID }) else {
            let failures = Dictionary(uniqueKeysWithValues: urls.map { ($0, "The target composition no longer exists.") })
            return MediaImportBatchResult(project: project, importedAssets: [], reusedAssets: [], failures: failures, duplicates: [])
        }
        var importedAssets: [MediaAsset] = []
        var reusedAssets: [MediaAsset] = []
        var failures: [URL: String] = [:]
        var duplicates: [MediaImportDuplicate] = []
        let mediaDirectory: URL
        do {
            mediaDirectory = try repository.mediaDirectory(for: project.id)
        } catch {
            for url in urls { failures[url] = "Unable to prepare project media storage: \(error.localizedDescription)" }
            return MediaImportBatchResult(project: project, importedAssets: [], reusedAssets: [], failures: failures, duplicates: [])
        }

        for url in urls {
            do {
                if let existing = try await importer.duplicateMatch(
                    for: url,
                    in: updated.media,
                    projectID: project.id,
                    repository: repository,
                    progress: progress
                ) {
                    switch duplicateDecisions[url] {
                    case .reuse:
                        reusedAssets.append(existing)
                        let durationFrames = TimelineTimebase.frame(for: updated.duration, frameRate: updated.frameRate)
                        let clip = TimelineClip(
                            mediaID: existing.id,
                            trackIndex: 0,
                            startFrame: max(startFrame, 0),
                            durationFrames: durationFrames
                        )
                        guard TimelineGraphEngine.insertMediaClip(
                            clip,
                            for: existing,
                            into: &updated,
                            compositionID: targetCompositionID
                        ) else {
                            failures[url] = "The media could not be attached to the target composition."
                            continue
                        }
                        continue
                    case .importAsNew:
                        break
                    case nil:
                        duplicates.append(MediaImportDuplicate(sourceURL: url, existingAsset: existing))
                        continue
                    }
                }
                let asset = try await importer.importFile(from: url, to: mediaDirectory, progress: progress)
                updated.media.append(asset)
                let durationFrames = TimelineTimebase.frame(for: updated.duration, frameRate: updated.frameRate)
                let clip = TimelineClip(
                    mediaID: asset.id,
                    trackIndex: 0,
                    startFrame: max(startFrame, 0),
                    durationFrames: durationFrames
                )
                guard TimelineGraphEngine.insertMediaClip(
                    clip,
                    for: asset,
                    into: &updated,
                    compositionID: targetCompositionID
                ) else {
                    failures[url] = "The media could not be attached to the target composition."
                    try? repository.deleteMedia(asset, from: project.id)
                    updated.media.removeAll { $0.id == asset.id }
                    continue
                }
                importedAssets.append(asset)
            } catch {
                failures[url] = error.localizedDescription
            }
        }

        guard !importedAssets.isEmpty || !reusedAssets.isEmpty else {
            return MediaImportBatchResult(project: project, importedAssets: [], reusedAssets: [], failures: failures, duplicates: duplicates)
        }
        updated.modifiedAt = Date()
        if targetCompositionID == updated.rootCompositionID {
            TimelineGraphEngine.synchronizeRoot(project: &updated, incrementRevision: false)
        }
        TimelineGraphEngine.invalidateCompositionAndAncestors(project: &updated, compositionID: targetCompositionID)
        do {
            try await repository.save(updated)
            updateSavedProject(updated)
            lastError = failures.isEmpty ? nil : failures.map { "\($0.key.lastPathComponent): \($0.value)" }.sorted().joined(separator: "\n")
            for asset in importedAssets {
                progress(MediaImportProgress(filename: asset.originalName, stage: .generatingThumbnail))
                var thumbnailProject = updated
                thumbnailProject.media = [asset]
                _ = await ProjectThumbnailService().thumbnailData(for: thumbnailProject)
            }
            return MediaImportBatchResult(project: updated, importedAssets: importedAssets, reusedAssets: reusedAssets, failures: failures, duplicates: duplicates)
        } catch {
            for asset in importedAssets { try? repository.deleteMedia(asset, from: project.id) }
            for url in urls where failures[url] == nil { failures[url] = "Project manifest save failed: \(error.localizedDescription)" }
            lastError = "Unable to save imported media: \(error.localizedDescription)"
            return MediaImportBatchResult(project: project, importedAssets: [], reusedAssets: [], failures: failures, duplicates: duplicates)
        }
    }

    func removeMedia(_ asset: MediaAsset, from project: EditorProject) -> EditorProject {
        removeTimelineLayers(
            [],
            from: project,
            compositionID: project.rootCompositionID,
            mediaIDsToRemove: [asset.id]
        )
    }

    func removeTimelineLayers(
        _ layerIDs: Set<UUID>,
        from project: EditorProject,
        compositionID: UUID,
        mediaIDsToRemove: Set<UUID> = []
    ) -> EditorProject {
        var updated = project
        let selectedLayers = updated.compositions.first(where: { $0.id == compositionID })?.layers.filter {
            layerIDs.contains($0.id) || $0.sourceMediaID.map(layerIDs.contains) == true
        } ?? []
        let resolvedLayerIDs = Set(selectedLayers.map(\.id))
        let selectedMediaIDs = Set(selectedLayers
            .filter { $0.source == .media }
            .compactMap(\.sourceMediaID))
        let removedMediaIDs = mediaIDsToRemove.union(selectedMediaIDs)
        let removedAssets = updated.media.filter { removedMediaIDs.contains($0.id) }
        TimelineGraphEngine.removeTimelineLayers(
            resolvedLayerIDs,
            from: &updated,
            compositionID: compositionID,
            mediaIDsToRemove: removedMediaIDs
        )
        updated.modifiedAt = Date()
        do {
            try repository.save(updated)
            updateSavedProject(updated)
            do {
                for asset in removedAssets where !asset.relativePath.isEmpty &&
                    !updated.media.contains(where: { $0.relativePath == asset.relativePath }) {
                    try repository.deleteMedia(asset, from: project.id)
                }
                lastError = nil
            } catch {
                lastError = "Layers removed, but unused media files could not be fully cleaned up: \(error.localizedDescription)"
            }
            return updated
        } catch {
            lastError = "Unable to remove timeline layers: \(error.localizedDescription)"
            return project
        }
    }

    private func availableName(for base: String) -> String {
        let existing = Set(projects.map { $0.name.localizedLowercase })
        guard existing.contains(base.localizedLowercase) else { return base }
        var index = 2
        while existing.contains("\(base) \(index)".localizedLowercase) {
            index += 1
        }
        return "\(base) \(index)"
    }
}
