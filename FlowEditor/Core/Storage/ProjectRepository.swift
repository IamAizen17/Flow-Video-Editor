import Foundation

enum ProjectRepositoryError: LocalizedError {
    case invalidMediaPath
    case mediaFileMissing
    case invalidProjectFile
    case injectedWriteFailure

    var errorDescription: String? {
        switch self {
        case .invalidMediaPath: return "The media path is outside this project's storage directory."
        case .mediaFileMissing: return "The imported media file could not be found."
        case .invalidProjectFile: return "The selected file is not a valid Flow project."
        case .injectedWriteFailure: return "The project manifest write was intentionally interrupted by a persistence test."
        }
    }
}

enum ProjectRepositoryWriteFailurePoint: Equatable, Sendable {
    case afterBackupCreation
    case beforeAtomicReplacement
}

struct ProjectLoadResult {
    let projects: [EditorProject]
    let warnings: [String]
}

struct ProjectRepository {
    private static let currentSchemaVersion = 1
    private let fileManager = FileManager.default
    private let rootDirectory: URL?
    private let injectedWriteFailurePoint: ProjectRepositoryWriteFailurePoint?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        rootDirectory: URL? = nil,
        injectedWriteFailurePoint: ProjectRepositoryWriteFailurePoint? = nil
    ) {
        self.rootDirectory = rootDirectory
        self.injectedWriteFailurePoint = injectedWriteFailurePoint
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func projectsDirectory() throws -> URL {
        let directory: URL
        if let rootDirectory {
            directory = rootDirectory
        } else {
            let root = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            directory = root.appendingPathComponent("Flow/Projects", isDirectory: true)
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func mediaDirectory(for projectID: UUID) throws -> URL {
        let directory = try projectsDirectory().appendingPathComponent(projectID.uuidString, isDirectory: true).appendingPathComponent("Media", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func save(_ project: EditorProject) throws {
        try Self.writeManifest(project, rootDirectory: rootDirectory, failurePoint: injectedWriteFailurePoint)
    }

    func save(_ project: EditorProject) async throws {
        let directory = rootDirectory
        let failurePoint = injectedWriteFailurePoint
        try await Task.detached(priority: .utility) {
            try Self.writeManifest(project, rootDirectory: directory, failurePoint: failurePoint)
        }.value
    }

    private static func writeManifest(
        _ project: EditorProject,
        rootDirectory: URL?,
        failurePoint: ProjectRepositoryWriteFailurePoint? = nil
    ) throws {
        let fileManager = FileManager.default
        let directory: URL
        if let rootDirectory {
            directory = rootDirectory
        } else {
            let root = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            directory = root.appendingPathComponent("Flow/Projects", isDirectory: true)
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(ProjectDocument(schemaVersion: Self.currentSchemaVersion, project: project))
        let destination = directory.appendingPathComponent("\(project.id.uuidString).json")
        let backup = destination.appendingPathExtension("bak")
        if fileManager.fileExists(atPath: destination.path) {
            if fileManager.fileExists(atPath: backup.path) { try fileManager.removeItem(at: backup) }
            try fileManager.copyItem(at: destination, to: backup)
            if failurePoint == .afterBackupCreation {
                throw ProjectRepositoryError.injectedWriteFailure
            }
        }
        if failurePoint == .beforeAtomicReplacement {
            throw ProjectRepositoryError.injectedWriteFailure
        }
        try data.write(to: destination, options: .atomic)
    }

    func exportData(for project: EditorProject) throws -> Data {
        try encoder.encode(ProjectDocument(schemaVersion: Self.currentSchemaVersion, project: project))
    }

    func decodeProject(from data: Data) throws -> EditorProject {
        guard let document = try? decoder.decode(ProjectDocument.self, from: data),
              document.schemaVersion == Self.currentSchemaVersion else {
            throw ProjectRepositoryError.invalidProjectFile
        }
        return document.project
    }

    func exportMediaFiles(for project: EditorProject) throws -> [ProjectPackageMedia] {
        try project.media.compactMap { asset in
            guard !asset.relativePath.isEmpty else { return nil }
            return ProjectPackageMedia(relativePath: asset.relativePath, sourceURL: try mediaURL(for: asset, projectID: project.id))
        }
    }

    func copyMediaAsset(
        _ asset: MediaAsset,
        from sourceProjectID: UUID,
        to destinationProjectID: UUID,
        relativePath: String
    ) throws -> MediaAsset {
        let source = try mediaURL(for: asset, projectID: sourceProjectID)
        let root = try projectsDirectory()
        let destinationRoot = root.appendingPathComponent(destinationProjectID.uuidString, isDirectory: true)
        let destination = destinationRoot.appendingPathComponent(relativePath).standardizedFileURL
        guard relativePath.hasPrefix("Media/"),
              destination.path.hasPrefix(destinationRoot.standardizedFileURL.path + "/") else {
            throw ProjectPackageError.invalidMediaPath
        }
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.copyItem(at: source, to: destination)
        var copied = asset
        copied.id = UUID()
        copied.relativePath = relativePath
        copied.previewProxyPath = nil
        return copied
    }

    func importPackagedProject(_ project: EditorProject, mediaFiles: [ProjectPackageMedia]) throws {
        let root = try projectsDirectory()
        let destination = root.appendingPathComponent(project.id.uuidString, isDirectory: true)
        let staging = root.appendingPathComponent(".import-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
            let paths = Set(mediaFiles.map(\.relativePath))
            guard project.media.allSatisfy({ asset in
                asset.relativePath.isEmpty || paths.contains(asset.relativePath)
            }) else {
                throw ProjectPackageError.missingMedia
            }
            for item in mediaFiles {
                guard item.relativePath.hasPrefix("Media/"),
                      !item.relativePath.contains(".."),
                      !item.relativePath.contains("\\"),
                      !item.relativePath.contains("\0") else {
                    throw ProjectPackageError.invalidMediaPath
                }
                let target = staging.appendingPathComponent(item.relativePath).standardizedFileURL
                guard target.path.hasPrefix(staging.standardizedFileURL.path + "/") else {
                    throw ProjectPackageError.invalidMediaPath
                }
                try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try item.loadData().write(to: target, options: .atomic)
            }
            if fileManager.fileExists(atPath: destination.path) {
                throw ProjectRepositoryError.invalidProjectFile
            }
            try fileManager.moveItem(at: staging, to: destination)
            do {
                try save(project)
            } catch {
                try? fileManager.removeItem(at: destination)
                throw error
            }
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    func loadProjects() throws -> ProjectLoadResult {
        let directory = try projectsDirectory()
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        var projects: [EditorProject] = []
        var warnings: [String] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                warnings.append("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            if let document = try? decoder.decode(ProjectDocument.self, from: data) {
                guard document.schemaVersion == Self.currentSchemaVersion else {
                    warnings.append("Skipped \(url.lastPathComponent): schema version \(document.schemaVersion) is not supported.")
                    continue
                }
                projects.append(document.project)
                continue
            }
            let backupURL = url.appendingPathExtension("bak")
            if let backupData = try? Data(contentsOf: backupURL),
               let backupDocument = try? decoder.decode(ProjectDocument.self, from: backupData),
               backupDocument.schemaVersion == Self.currentSchemaVersion {
                try? backupData.write(to: url, options: .atomic)
                projects.append(backupDocument.project)
                warnings.append("Recovered \(url.lastPathComponent) from its last-known-good backup.")
                continue
            }
            do {
                let recoveryDirectory = directory.appendingPathComponent("Recovery", isDirectory: true)
                try fileManager.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
                let recoveryURL = recoveryDirectory.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                try fileManager.moveItem(at: url, to: recoveryURL)
                warnings.append("Moved unreadable project manifest \(url.lastPathComponent) into Recovery.")
            } catch {
                warnings.append("Could not recover \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        projects.sort { $0.modifiedAt > $1.modifiedAt }
        return ProjectLoadResult(projects: projects, warnings: warnings)
    }

    func mediaURL(for asset: MediaAsset, projectID: UUID) throws -> URL {
        let projectDirectory = try projectsDirectory().appendingPathComponent(projectID.uuidString, isDirectory: true).standardizedFileURL
        let mediaURL = projectDirectory.appendingPathComponent(asset.relativePath).standardizedFileURL
        guard mediaURL.path.hasPrefix(projectDirectory.path + "/") else { throw ProjectRepositoryError.invalidMediaPath }
        guard fileManager.fileExists(atPath: mediaURL.path) else { throw ProjectRepositoryError.mediaFileMissing }
        return mediaURL
    }


    func previewProxyDestinationURL(for asset: MediaAsset, projectID: UUID) throws -> URL {
        let projectDirectory = try projectsDirectory().appendingPathComponent(projectID.uuidString, isDirectory: true).standardizedFileURL
        let proxyDirectory = projectDirectory.appendingPathComponent("Proxies", isDirectory: true)
        try fileManager.createDirectory(at: proxyDirectory, withIntermediateDirectories: true)
        let destination = proxyDirectory.appendingPathComponent("\(asset.id.uuidString).mp4").standardizedFileURL
        guard destination.path.hasPrefix(projectDirectory.path + "/") else { throw ProjectRepositoryError.invalidMediaPath }
        return destination
    }

    func previewProxyURL(for asset: MediaAsset, projectID: UUID) throws -> URL {
        guard let relativePath = asset.previewProxyPath, relativePath.hasPrefix("Proxies/"),
              !relativePath.contains(".."), !relativePath.contains("\\"), !relativePath.contains("\0") else {
            throw ProjectRepositoryError.invalidMediaPath
        }
        let projectDirectory = try projectsDirectory().appendingPathComponent(projectID.uuidString, isDirectory: true).standardizedFileURL
        let proxyURL = projectDirectory.appendingPathComponent(relativePath).standardizedFileURL
        guard proxyURL.path.hasPrefix(projectDirectory.path + "/"), fileManager.fileExists(atPath: proxyURL.path) else {
            throw ProjectRepositoryError.mediaFileMissing
        }
        return proxyURL
    }

    func previewMediaURL(for asset: MediaAsset, projectID: UUID, useProxy: Bool) throws -> URL {
        if useProxy, asset.kind == .video, let proxyURL = try? previewProxyURL(for: asset, projectID: projectID) { return proxyURL }
        return try mediaURL(for: asset, projectID: projectID)
    }

    func deleteMedia(_ asset: MediaAsset, from projectID: UUID) throws {
        try fileManager.removeItem(at: mediaURL(for: asset, projectID: projectID))
        if let proxyURL = try? previewProxyURL(for: asset, projectID: projectID) { try? fileManager.removeItem(at: proxyURL) }
    }

    func copyMedia(from sourceID: UUID, to destinationID: UUID) throws {
        let root = try projectsDirectory()
        let source = root.appendingPathComponent(sourceID.uuidString, isDirectory: true)
        guard fileManager.fileExists(atPath: source.path) else { return }
        let destination = root.appendingPathComponent(destinationID.uuidString, isDirectory: true)
        try fileManager.copyItem(at: source, to: destination)
    }

    func removeProjectStorage(_ projectID: UUID) throws {
        let root = try projectsDirectory()
        let manifest = root.appendingPathComponent("\(projectID.uuidString).json")
        let media = root.appendingPathComponent(projectID.uuidString, isDirectory: true)
        let backup = manifest.appendingPathExtension("bak")
        if fileManager.fileExists(atPath: manifest.path) { try fileManager.removeItem(at: manifest) }
        if fileManager.fileExists(atPath: backup.path) { try fileManager.removeItem(at: backup) }
        if fileManager.fileExists(atPath: media.path) { try fileManager.removeItem(at: media) }
    }

    func projectSize(for projectID: UUID) -> Int64 {
        guard let root = try? projectsDirectory() else { return 0 }
        let manifest = root.appendingPathComponent("\(projectID.uuidString).json")
        var total = Int64((try? manifest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let mediaDirectory = root.appendingPathComponent(projectID.uuidString, isDirectory: true)
        guard let enumerator = fileManager.enumerator(at: mediaDirectory, includingPropertiesForKeys: [.fileSizeKey]) else { return total }
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func storageSize() -> Int64 {
        guard let root = try? projectsDirectory(),
              let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func clearCache() throws {
        let cache = try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Flow", isDirectory: true)
        if fileManager.fileExists(atPath: cache.path) { try fileManager.removeItem(at: cache) }
        try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)
    }
}

private struct ProjectDocument: Codable {
    let schemaVersion: Int
    let project: EditorProject
}
