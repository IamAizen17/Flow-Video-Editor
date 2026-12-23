import CoreVideo
import Foundation
import os

// CoreVideo buffers are IOSurface-backed and intentionally transferred between the
// compositor task and the presentation/store queues.
struct SendablePreviewPixelBuffer: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
}

final class CompositionPreviewFrameStore {
    struct Snapshot {
        let pixelBuffer: CVPixelBuffer
        let frameIndex: Int
        let identityKey: String
        let sequence: UInt64
    }

    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "PreviewPerformance"
    )

    private let lock = NSLock()
    private var currentFrame: Snapshot?
    private var currentSequence: UInt64 = 0
    private var observers: [UUID: () -> Void] = [:]

    var frame: Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        return currentFrame
    }

    var sequence: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return currentSequence
    }

    @discardableResult
    func observe(_ callback: @escaping () -> Void) -> UUID {
        lock.lock()
        defer { lock.unlock() }
        let id = UUID()
        observers[id] = callback
        return id
    }

    func removeObserver(_ id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        observers.removeValue(forKey: id)
    }

    func publish(_ pixelBuffer: CVPixelBuffer, frameIndex: Int, identityKey: String, sequence: UInt64) {
        lock.lock()
        // Keep the original monotonic sequence rejection semantics.
        guard sequence >= currentSequence else {
            lock.unlock()
            return
        }
        currentSequence = sequence
        currentFrame = Snapshot(
            pixelBuffer: pixelBuffer,
            frameIndex: max(frameIndex, 0),
            identityKey: identityKey,
            sequence: sequence
        )
        let callbacks = Array(observers.values)
        lock.unlock()

        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.event, log: Self.performanceLog, name: "PreviewPixelBufferPublished", signpostID: signpostID,
                    "frame=%d width=%d height=%d", frameIndex,
                    CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer))
        DispatchQueue.main.async {
            callbacks.forEach { $0() }
        }
    }

    func clear() {
        lock.lock()
        currentFrame = nil
        let callbacks = Array(observers.values)
        lock.unlock()
        DispatchQueue.main.async {
            callbacks.forEach { $0() }
        }
    }
}
