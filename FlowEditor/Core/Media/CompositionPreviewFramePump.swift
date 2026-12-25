import Foundation

/// Bounds concurrent composition-frame work and retains only the newest waiting frame.
@MainActor
final class CompositionPreviewFramePump {
    static let maxInFlight = 2

    private struct Request {
        let frame: Int
        let generation: UUID
        let sequence: UInt64
        let operation: @MainActor (Int, UUID, UInt64) async -> Void
    }

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var activeFrames: Set<String> = []
    private var pendingRequest: Request?
    private var generation = UUID()
    private var nextSequence: UInt64 = 0
    private(set) var maximumConcurrentRequests = CompositionPreviewFramePump.maxInFlight
    private(set) var droppedFrameCount = 0
    private(set) var peakInFlightCount = 0

    var inFlightCount: Int { tasks.count }

    func setMaximumConcurrentRequests(_ requestedCount: Int) {
        maximumConcurrentRequests = min(max(requestedCount, 1), Self.maxInFlight)
        if tasks.count > maximumConcurrentRequests {
            cancelAll()
        }
        drain()
    }

    func submit(
        frame: Int,
        operation: @escaping @MainActor (Int, UUID, UInt64) async -> Void
    ) {
        let normalizedFrame = max(frame, 0)
        let activeKey = frameKey(normalizedFrame, generation: generation)
        if activeFrames.contains(activeKey) {
            if pendingRequest != nil {
                pendingRequest = nil
                droppedFrameCount += 1
            PreviewPerformanceMetrics.shared.recordDroppedFrame()
                PreviewPerformanceMetrics.shared.recordDroppedFrame()
            }
            return
        }
        guard pendingRequest?.frame != normalizedFrame else { return }
        if pendingRequest != nil {
            droppedFrameCount += 1
        }
        nextSequence &+= 1
        pendingRequest = Request(
            frame: normalizedFrame,
            generation: generation,
            sequence: nextSequence,
            operation: operation
        )
        drain()
    }

    func cancelAll() {
        generation = UUID()
        pendingRequest = nil
        for task in tasks.values {
            task.cancel()
        }
        tasks.removeAll()
        activeFrames.removeAll()
    }

    func isCurrent(_ candidate: UUID) -> Bool {
        generation == candidate
    }

    private func frameKey(_ frame: Int, generation: UUID) -> String {
        "\(generation.uuidString):\(frame)"
    }

    private func drain() {
        while tasks.count < maximumConcurrentRequests, let request = pendingRequest {
            pendingRequest = nil
            let taskID = UUID()
            let activeKey = frameKey(request.frame, generation: request.generation)
            activeFrames.insert(activeKey)
            let task = Task { @MainActor [weak self] in
                await request.operation(request.frame, request.generation, request.sequence)
                guard let self else { return }
                self.activeFrames.remove(activeKey)
                self.tasks.removeValue(forKey: taskID)
                self.drain()
            }
            tasks[taskID] = task
            peakInFlightCount = max(peakInFlightCount, tasks.count)
        }
    }
}
