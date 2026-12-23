import AVFoundation
import CryptoKit
import Foundation

struct AudioWaveformData: Codable, Equatable {
    let samples: [Float]
    let durationSeconds: Double
}

struct AudioWaveformService {
    private let fileManager = FileManager.default

    func waveform(for url: URL, sampleCount: Int = 192) async throws -> AudioWaveformData {
        let count = min(max(sampleCount, 32), 512)
        let resourceValues = try url.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey,
            .fileResourceIdentifierKey
        ])
        let fileSize = resourceValues.fileSize ?? 0
        let modified = resourceValues.contentModificationDate?.timeIntervalSince1970 ?? 0
        let created = resourceValues.creationDate?.timeIntervalSince1970 ?? 0
        let resourceID = resourceValues.fileResourceIdentifier.map { String(describing: $0) } ?? "unavailable"
        let identity = "\(url.standardizedFileURL.path)|\(fileSize)|\(modified)|\(created)|\(resourceID)|\(count)"
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        let cacheURL = cacheDirectory.appendingPathComponent(key).appendingPathExtension("json")

        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode(AudioWaveformData.self, from: data),
           cached.samples.count == count {
            return cached
        }

        let generation = Task.detached(priority: .utility) {
            try await Self.generate(url: url, sampleCount: count)
        }
        let result = try await withTaskCancellationHandler {
            try await generation.value
        } onCancel: {
            generation.cancel()
        }
        try Task.checkCancellation()
        let encoded = try JSONEncoder().encode(result)
        try Task.checkCancellation()
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try encoded.write(to: cacheURL, options: .atomic)
        return result
    }

    private var cacheDirectory: URL {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/AudioWaveforms", isDirectory: true)
    }

    private static func generate(url: URL, sampleCount: Int) async throws -> AudioWaveformData {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let totalFrames = file.length
        guard totalFrames > 0, format.channelCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_192),
              let channels = buffer.floatChannelData else {
            throw AudioWaveformError.unsupportedAudio
        }

        var peaks = [Float](repeating: 0, count: sampleCount)
        var framesRead: AVAudioFramePosition = 0
        while framesRead < totalFrames {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: 8_192)
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { break }
            for frame in 0..<frameCount {
                let absoluteFrame = framesRead + AVAudioFramePosition(frame)
                let bin = min(Int(Double(absoluteFrame) / Double(totalFrames) * Double(sampleCount)), sampleCount - 1)
                var peak: Float = 0
                for channel in 0..<Int(format.channelCount) {
                    peak = max(peak, abs(channels[channel][frame]))
                }
                peaks[bin] = max(peaks[bin], min(peak, 1))
            }
            framesRead += AVAudioFramePosition(frameCount)
        }

        guard framesRead > 0 else { throw AudioWaveformError.unsupportedAudio }
        let duration = Double(totalFrames) / format.sampleRate
        return AudioWaveformData(samples: peaks, durationSeconds: duration)
    }
}

enum AudioWaveformError: LocalizedError {
    case unsupportedAudio

    var errorDescription: String? {
        "This audio file could not be decoded into waveform samples."
    }
}
