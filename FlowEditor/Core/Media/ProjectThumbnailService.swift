import AVFoundation
import CryptoKit
import ImageIO
import UIKit

struct ProjectThumbnailService {
    private let fileManager = FileManager.default
    private let repository = ProjectRepository()

    func thumbnailData(for project: EditorProject) async -> Data? {
        guard let asset = project.media.first(where: { $0.kind == .image || $0.kind == .video }),
              let url = try? repository.mediaURL(for: asset, projectID: project.id),
              fileManager.fileExists(atPath: url.path) else { return nil }

        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let identity = "\(asset.id.uuidString)|\(asset.relativePath)|\(size)|\(modified)"
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        let cacheURL = cacheDirectory.appendingPathComponent(key).appendingPathExtension("jpg")

        if let cached = try? Data(contentsOf: cacheURL) { return cached }
        let isVideo = asset.kind == .video
        guard let data = try? await Task.detached(priority: .utility, operation: {
            try Self.createThumbnail(from: url, isVideo: isVideo)
        }).value else { return nil }
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
        return data
    }

    private var cacheDirectory: URL {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/ProjectThumbnails", isDirectory: true)
    }

    private static func createThumbnail(from url: URL, isVideo: Bool) throws -> Data {
        let image: UIImage
        if isVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 512, height: 512)
            let frame: CGImage
            do {
                frame = try generator.copyCGImage(
                    at: CMTime(seconds: 0.5, preferredTimescale: 600),
                    actualTime: nil
                )
            } catch {
                frame = try generator.copyCGImage(at: .zero, actualTime: nil)
            }
            image = UIImage(cgImage: frame)
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                    source,
                    0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 512
                    ] as CFDictionary
                  ) else {
                throw ProjectThumbnailError.thumbnailUnavailable
            }
            image = UIImage(cgImage: thumbnail)
        }
        guard let data = image.jpegData(compressionQuality: 0.78) else {
            throw ProjectThumbnailError.thumbnailUnavailable
        }
        return data
    }
}

enum ProjectThumbnailError: LocalizedError {
    case thumbnailUnavailable

    var errorDescription: String? {
        "A project thumbnail could not be generated from its media."
    }
}
