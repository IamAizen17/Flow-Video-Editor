import Combine
import CoreVideo
import Foundation

@MainActor
final class DecodedFrameCache: ObservableObject {
    @Published private(set) var latestFrameIndex: Int?

    private var frames: [Int: CVPixelBuffer] = [:]
    private var frameCosts: [Int: Int] = [:]
    private let frameAccessOrder = PreviewLRUList<Int>()
    private var memoryBudgetBytes: Int

    var memoryCostBytes: Int { frameCosts.values.reduce(0, +) }

    init() {
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        memoryBudgetBytes = lowMemoryDevice ? 24 * 1_024 * 1_024 : 48 * 1_024 * 1_024
    }

    func insert(_ pixelBuffer: CVPixelBuffer, for frame: Int) {
        let index = max(frame, 0)
        let cost = max(CVPixelBufferGetDataSize(pixelBuffer), 1)
        frames[index] = pixelBuffer
        frameCosts[index] = cost
        touchFrame(index)
        latestFrameIndex = index
        trimMemory(to: memoryBudgetBytes)
    }

    func pixelBuffer(for frame: Int) -> CVPixelBuffer? {
        let index = max(frame, 0)
        guard let value = frames[index] else { return nil }
        touchFrame(index)
        return value
    }

    func updateMemoryBudget(bytes: Int) {
        memoryBudgetBytes = max(bytes, 1)
        trimMemory(to: memoryBudgetBytes)
    }

    func trimMemory(to bytes: Int) {
        let budget = max(bytes, 0)
        memoryBudgetBytes = budget
        while memoryCostBytes > budget, let oldest = frameAccessOrder.removeLeastRecent() {
            frames.removeValue(forKey: oldest)
            let removedBytes = frameCosts.removeValue(forKey: oldest) ?? 0
            PreviewPerformanceMetrics.shared.recordEviction(bytes: removedBytes, reason: "decoded-budget")
        }
        if let latestFrameIndex, frames[latestFrameIndex] == nil {
            self.latestFrameIndex = frameAccessOrder.mostRecentKey
        }
        PreviewPerformanceMetrics.shared.updateDecodedFrameBytes(memoryCostBytes)
    }

    func removeAll() {
        frames.removeAll()
        frameCosts.removeAll()
        frameAccessOrder.removeAll()
        latestFrameIndex = nil
        PreviewPerformanceMetrics.shared.updateDecodedFrameBytes(0)
    }

    private func touchFrame(_ frame: Int) {
        frameAccessOrder.touch(frame)
    }
}
