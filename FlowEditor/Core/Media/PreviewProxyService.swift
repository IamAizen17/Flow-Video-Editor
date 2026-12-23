import AVFoundation
import CoreGraphics
import Foundation

private final class PreviewProxyExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(_ session: AVAssetExportSession) { self.session = session }
}

private actor PreviewProxyWorkLimiter {
    static let shared = PreviewProxyWorkLimiter()
    private var isRunning = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !isRunning {
            isRunning = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            isRunning = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}

struct PreviewProxyService {
    static let highResolutionMinimumShortSide = 1_080
    static let highBitrateThreshold = 20_000_000.0
    static func shouldGenerate(width: Int, height: Int, estimatedBitrate: Double) -> Bool {
        min(width, height) >= highResolutionMinimumShortSide || (estimatedBitrate.isFinite && estimatedBitrate >= highBitrateThreshold)
    }

    func makeProxy(for media: MediaAsset, projectID: UUID, repository: ProjectRepository) async throws -> String? {
        await PreviewProxyWorkLimiter.shared.acquire()
        do {
            try Task.checkCancellation()
            let result = try await makeProxyWithPermit(for: media, projectID: projectID, repository: repository)
            await PreviewProxyWorkLimiter.shared.release()
            return result
        } catch {
            await PreviewProxyWorkLimiter.shared.release()
            throw error
        }
    }

    private func makeProxyWithPermit(for media: MediaAsset, projectID: UUID, repository: ProjectRepository) async throws -> String? {
        guard media.kind == .video else { return nil }
        let source = try repository.mediaURL(for: media, projectID: projectID)
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { return nil }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let bitrate = try await track.load(.estimatedDataRate)
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.doubleValue ?? 0
        let averageBitrate = durationSeconds.isFinite && durationSeconds > 0 ? fileSize * 8 / durationSeconds : 0
        let effectiveBitrate = max(Double(bitrate), averageBitrate)
        let oriented = CGRect(origin: .zero, size: size).applying(transform).standardized
        guard Self.shouldGenerate(width: Int(abs(oriented.width).rounded()), height: Int(abs(oriented.height).rounded()), estimatedBitrate: effectiveBitrate) else { return nil }
        let destination = try repository.previewProxyDestinationURL(for: media, projectID: projectID)
        if FileManager.default.fileExists(atPath: destination.path) {
            let existing = AVURLAsset(url: destination)
            let existingTracks = try? await existing.loadTracks(withMediaType: .video)
            let playable = (try? await existing.load(.isPlayable)) ?? false
            if playable, existingTracks?.isEmpty == false { return "Proxies/\(media.id.uuidString).mp4" }
            try? FileManager.default.removeItem(at: destination)
        }
        let preset = AVAssetExportPreset960x540
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw PreviewProxyError.exportUnavailable }
        guard session.supportedFileTypes.contains(.mp4) else { throw PreviewProxyError.mp4Unavailable }
        let exportBox = PreviewProxyExportSessionBox(session)
        exportBox.session.outputURL = destination
        exportBox.session.outputFileType = .mp4
        exportBox.session.shouldOptimizeForNetworkUse = true
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    exportBox.session.exportAsynchronously {
                        switch exportBox.session.status {
                        case .completed: continuation.resume()
                        case .cancelled: continuation.resume(throwing: CancellationError())
                        default: continuation.resume(throwing: exportBox.session.error ?? PreviewProxyError.exportFailed)
                        }
                    }
                }
            } onCancel: { exportBox.session.cancelExport() }
        } catch { try? FileManager.default.removeItem(at: destination); throw error }
        guard FileManager.default.fileExists(atPath: destination.path) else { throw PreviewProxyError.exportFailed }
        return "Proxies/\(media.id.uuidString).mp4"
    }
}
enum PreviewProxyError: Error { case exportUnavailable, mp4Unavailable, exportFailed }
