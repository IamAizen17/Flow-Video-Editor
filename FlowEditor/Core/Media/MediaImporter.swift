import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaImportStage: Equatable {
    case preparing
    case downloadingFromICloud
    case copying
    case generatingThumbnail
}

struct MediaImportProgress: Equatable {
    let filename: String
    let stage: MediaImportStage

    var message: String {
        switch stage {
        case .preparing: return "Preparing \(filename)…"
        case .downloadingFromICloud: return "Downloading \(filename) from iCloud…"
        case .copying: return "Copying \(filename)…"
        case .generatingThumbnail: return "Generating preview for \(filename)…"
        }
    }
}

enum MediaImportDuplicateChoice {
    case reuse
    case importAsNew
}

struct MediaImportDuplicate: Identifiable {
    let sourceURL: URL
    let existingAsset: MediaAsset
    var id: String { sourceURL.absoluteString }
}

struct MediaImportBatchResult {
    let project: EditorProject
    let importedAssets: [MediaAsset]
    let reusedAssets: [MediaAsset]
    let failures: [URL: String]
    let duplicates: [MediaImportDuplicate]
}

enum MediaImporterError: LocalizedError {
    case unsupportedType
    case emptyFile
    case insufficientDiskSpace
    case iCloudDownloadTimedOut

    var errorDescription: String? {
        switch self {
        case .unsupportedType: return "This file type is not supported. Choose an image, video or audio file."
        case .emptyFile: return "The selected file is empty."
        case .insufficientDiskSpace: return "There is not enough free storage to import this file."
        case .iCloudDownloadTimedOut: return "The iCloud file did not finish downloading. Check your connection and retry."
        }
    }
}

struct MediaImporter {
    func importFile(
        from source: URL,
        to mediaDirectory: URL,
        progress: @escaping @MainActor @Sendable (MediaImportProgress) -> Void = { _ in }
    ) async throws -> MediaAsset {
        try await Task.detached(priority: .utility) {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { source.stopAccessingSecurityScopedResource() }
            }

            await progress(MediaImportProgress(filename: source.lastPathComponent, stage: .preparing))
            let fileManager = FileManager.default
            var values = try source.resourceValues(forKeys: [
                .contentTypeKey, .fileSizeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
            ])

            if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current {
                await progress(MediaImportProgress(filename: source.lastPathComponent, stage: .downloadingFromICloud))
                try fileManager.startDownloadingUbiquitousItem(at: source)
                let deadline = Date().addingTimeInterval(300)
                while Date() < deadline {
                    try Task.checkCancellation()
                    values = try source.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .fileSizeKey, .contentTypeKey])
                    if values.ubiquitousItemDownloadingStatus == .current { break }
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                }
                guard values.ubiquitousItemDownloadingStatus == .current else {
                    throw MediaImporterError.iCloudDownloadTimedOut
                }
            }

            let fileSize = Int64(values.fileSize ?? 0)
            guard fileSize > 0 else { throw MediaImporterError.emptyFile }
            let type = values.contentType ?? UTType(filenameExtension: source.pathExtension)
            let kind: MediaKind
            if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
                kind = .video
            } else if type?.conforms(to: .image) == true {
                kind = .image
            } else if type?.conforms(to: .audio) == true {
                kind = .audio
            } else {
                throw MediaImporterError.unsupportedType
            }

            let capacity = try? mediaDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            let available = capacity?.volumeAvailableCapacityForImportantUsage ?? Int64(capacity?.volumeAvailableCapacity ?? 0)
            let (requiredCapacity, overflow) = fileSize.addingReportingOverflow(16 * 1_024 * 1_024)
            if overflow || (available > 0 && available < requiredCapacity) {
                throw MediaImporterError.insufficientDiskSpace
            }

            try Task.checkCancellation()
            await progress(MediaImportProgress(filename: source.lastPathComponent, stage: .copying))
            let filename = UUID().uuidString + (source.pathExtension.isEmpty ? "" : ".\(source.pathExtension)")
            let destination = mediaDirectory.appendingPathComponent(filename)
            do {
                try Self.copyCoordinatedFile(from: source, to: destination)
            } catch {
                try? fileManager.removeItem(at: destination)
                throw error
            }

            let dimensions = await Self.pixelDimensions(for: destination, kind: kind)
            return MediaAsset(
                originalName: source.lastPathComponent,
                relativePath: "Media/\(filename)",
                kind: kind,
                pixelWidth: dimensions.width,
                pixelHeight: dimensions.height
            )
        }.value
    }

    private static func pixelDimensions(for url: URL, kind: MediaKind) async -> (width: Int?, height: Int?) {
        switch kind {
        case .image:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                  let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                  rawWidth > 0, rawHeight > 0 else { return (nil, nil) }
            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            return (5...8).contains(orientation) ? (rawHeight, rawWidth) : (rawWidth, rawHeight)
        case .video:
            do {
                let asset = AVURLAsset(url: url)
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard let track = tracks.first else { return (nil, nil) }
                let naturalSize = try await track.load(.naturalSize)
                let preferredTransform = try await track.load(.preferredTransform)
                let transformed = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
                let width = Int(abs(transformed.width).rounded())
                let height = Int(abs(transformed.height).rounded())
                return width > 0 && height > 0 ? (width, height) : (nil, nil)
            } catch {
                return (nil, nil)
            }
        default:
            return (nil, nil)
        }
    }

    func duplicateMatch(
        for source: URL,
        in assets: [MediaAsset],
        projectID: UUID,
        repository: ProjectRepository,
        progress: @escaping @MainActor @Sendable (MediaImportProgress) -> Void
    ) async throws -> MediaAsset? {
        try await ensureDownloadedForFingerprint(source, progress: progress)
        guard let sourceFingerprint = try? await fingerprint(source) else { return nil }
        for asset in assets {
            guard let existingURL = try? repository.mediaURL(for: asset, projectID: projectID),
                  let existingFingerprint = try? await fingerprint(existingURL),
                  sourceFingerprint == existingFingerprint else { continue }
            return asset
        }
        return nil
    }

    private func ensureDownloadedForFingerprint(
        _ source: URL,
        progress: @escaping @MainActor @Sendable (MediaImportProgress) -> Void
    ) async throws {
        try await Task.detached(priority: .utility) {
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { source.stopAccessingSecurityScopedResource() }
            }
            let values = try source.resourceValues(forKeys: [
                .isUbiquitousItemKey,
                .ubiquitousItemDownloadingStatusKey
            ])
            guard values.isUbiquitousItem == true,
                  values.ubiquitousItemDownloadingStatus != .current else { return }
            await progress(MediaImportProgress(filename: source.lastPathComponent, stage: .downloadingFromICloud))
            try FileManager.default.startDownloadingUbiquitousItem(at: source)
            let deadline = Date().addingTimeInterval(300)
            while Date() < deadline {
                try Task.checkCancellation()
                let status = try source.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                    .ubiquitousItemDownloadingStatus
                if status == .current { return }
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
            throw MediaImporterError.iCloudDownloadTimedOut
        }.value
    }

    static func readCoordinatedData(from url: URL) throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }

        let fileManager = FileManager.default
        var values = try url.resourceValues(forKeys: [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey
        ])
        if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current {
            try fileManager.startDownloadingUbiquitousItem(at: url)
            let deadline = Date().addingTimeInterval(300)
            while Date() < deadline {
                values = try url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                if values.ubiquitousItemDownloadingStatus == .current { break }
                Thread.sleep(forTimeInterval: 0.25)
            }
            guard values.ubiquitousItemDownloadingStatus == .current else {
                throw MediaImporterError.iCloudDownloadTimedOut
            }
        }

        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
            readResult = Result {
                let resourceValues = try coordinatedURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard resourceValues.isRegularFile == true, (resourceValues.fileSize ?? 0) > 0 else {
                    throw MediaImporterError.emptyFile
                }
                return try Data(contentsOf: coordinatedURL, options: [])
            }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw CocoaError(.fileReadUnknown) }
        return try readResult.get()
    }

    private static func copyCoordinatedFile(from source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: source,
            options: .withoutChanges,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try FileManager.default.copyItem(at: coordinatedURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }
    private func fingerprint(_ url: URL) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            let size = Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            guard size > 0 else { throw MediaImporterError.emptyFile }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let sampleLength = 64 * 1_024
            var sample = Data("size:\(size)".utf8)
            sample.append(try handle.read(upToCount: sampleLength) ?? Data())
            if size > sampleLength {
                try handle.seek(toOffset: UInt64(max(size - Int64(sampleLength), 0)))
                sample.append(try handle.read(upToCount: sampleLength) ?? Data())
            }
            return Data(SHA256.hash(data: sample))
        }.value
    }
}
