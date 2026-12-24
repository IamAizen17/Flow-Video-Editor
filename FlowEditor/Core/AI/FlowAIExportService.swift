import Foundation
import Photos
import UIKit

enum FlowAIExportError: LocalizedError {
    case invalidImage
    case missingOutput
    case photoPermissionDenied
    case photoSaveFailed

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "FLOW could not encode the generated image."
        case .missingOutput: return "The AI result file could not be found."
        case .photoPermissionDenied: return "Allow FLOW to add items to Photos in Settings, then try again."
        case .photoSaveFailed: return "Photos could not save this AI result."
        }
    }
}

enum FlowAIExportService {
    static func outputDirectory() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = support.appendingPathComponent("Flow/AIExports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func writePNG(_ image: UIImage, name: String = "FLOW-AI-Cutout") throws -> URL {
        guard let data = image.pngData() else { throw FlowAIExportError.invalidImage }
        let safeName = name.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        let url = try outputDirectory().appendingPathComponent("\(safeName)-\(UUID().uuidString.prefix(8)).png")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func writeJSON<T: Encodable>(_ value: T, name: String) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        let safeName = name.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        let url = try outputDirectory().appendingPathComponent("\(safeName)-\(UUID().uuidString.prefix(8)).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func saveToPhotos(_ url: URL) async throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw FlowAIExportError.missingOutput }
        let status: PHAuthorizationStatus = await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { value in
                continuation.resume(returning: value)
            }
        }
        guard status == .authorized else { throw FlowAIExportError.photoPermissionDenied }

        try await withCheckedThrowingContinuation { continuation in
            var didCreate = false
            PHPhotoLibrary.shared().performChanges {
                let ext = url.pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "heic", "tif", "tiff"].contains(ext) {
                    didCreate = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url) != nil
                } else if ["mov", "mp4", "m4v"].contains(ext) {
                    didCreate = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) != nil
                }
            } completionHandler: { success, error in
                if success && didCreate {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? FlowAIExportError.photoSaveFailed)
                }
            }
        }
    }
}
