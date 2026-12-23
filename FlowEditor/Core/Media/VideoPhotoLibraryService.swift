import Foundation
import Photos

enum VideoPhotoLibraryError: LocalizedError {
    case missingFile
    case authorizationDenied
    case assetCreationFailed

    var errorDescription: String? {
        switch self {
        case .missingFile:
            return "The rendered video file no longer exists."
        case .authorizationDenied:
            return "Flow does not have permission to add videos to Photos. Enable Add Photos Only access in Settings."
        case .assetCreationFailed:
            return "Photos could not create an asset from the rendered video."
        }
    }
}

enum VideoPhotoLibraryService {
    static func saveVideo(at url: URL) async throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoPhotoLibraryError.missingFile
        }

        let authorization: PHAuthorizationStatus = await withCheckedContinuation {
            (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
        guard authorization == .authorized || authorization == .limited else {
            throw VideoPhotoLibraryError.authorizationDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var didCreateAsset = false
            PHPhotoLibrary.shared().performChanges {
                didCreateAsset = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) != nil
            } completionHandler: { success, error in
                if success && didCreateAsset {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? VideoPhotoLibraryError.assetCreationFailed)
                }
            }
        }
    }
}
