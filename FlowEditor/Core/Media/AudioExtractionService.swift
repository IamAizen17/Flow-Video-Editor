import AVFoundation
import Foundation

enum AudioExtractionError: LocalizedError {
    case sourceHasNoAudio
    case exportSessionUnavailable
    case unsupportedOutput
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .sourceHasNoAudio: return "The selected video does not contain an audio track."
        case .exportSessionUnavailable: return "iOS could not prepare an audio extraction session."
        case .unsupportedOutput: return "This device cannot export the source audio as M4A."
        case .exportFailed(let message): return "Audio extraction failed: \(message)"
        }
    }
}

struct AudioExtractionService {
    func extractAudio(from sourceURL: URL, to outputURL: URL) async throws {
        let asset = AVURLAsset(url: sourceURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else { throw AudioExtractionError.sourceHasNoAudio }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioExtractionError.exportSessionUnavailable
        }
        guard session.supportedFileTypes.contains(.m4a) else {
            throw AudioExtractionError.unsupportedOutput
        }
        session.outputURL = outputURL
        session.outputFileType = .m4a
        session.shouldOptimizeForNetworkUse = false

        let sessionBox = AssetExportSessionBox(session)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                sessionBox.session.exportAsynchronously {
                    let exportSession = sessionBox.session
                    switch exportSession.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: CancellationError())
                    case .failed:
                        continuation.resume(throwing: AudioExtractionError.exportFailed(
                            exportSession.error?.localizedDescription ?? "Unknown export error."
                        ))
                    default:
                        continuation.resume(throwing: AudioExtractionError.exportFailed(
                            exportSession.error?.localizedDescription ?? "Unexpected export state."
                        ))
                    }
                }
            }
        } onCancel: {
            sessionBox.cancel()
        }
    }
}
