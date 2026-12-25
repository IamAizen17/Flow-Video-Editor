import Foundation

@MainActor
final class PreviewPlaybackProducer {
    private var compositionID: UUID?
    private var revision: Int?
    private var nextFrame: Int?

    func reset() {
        compositionID = nil
        revision = nil
        nextFrame = nil
        PreviewPerformanceMetrics.shared.updateProducerLead(0)
    }

    func nextRange(
        compositionID: UUID,
        revision: Int,
        playheadFrame: Int,
        durationFrames: Int,
        maximumFrameCount: Int,
        maximumLeadFrames: Int,
        loopEnabled: Bool
    ) -> Range<Int>? {
        guard durationFrames > 0 else {
            reset()
            return nil
        }
        let playhead = min(max(playheadFrame, 0), durationFrames - 1)
        let maximumCount = max(maximumFrameCount, 1)
        if self.compositionID != compositionID || self.revision != revision {
            self.compositionID = compositionID
            self.revision = revision
            nextFrame = playhead
        }
        var start = nextFrame ?? playhead
        if start < playhead {
            start = playhead
        }
        if start >= durationFrames {
            guard loopEnabled else { return nil }
            start = 0
        }
        let lead = max(start - playhead, 0)
        guard lead <= max(maximumLeadFrames, maximumCount) else {
            PreviewPerformanceMetrics.shared.updateProducerLead(lead)
            return nil
        }
        let end = min(start + maximumCount, durationFrames)
        nextFrame = end
        PreviewPerformanceMetrics.shared.updateProducerLead(max(end - playhead, 0))
        return start..<end
    }

    func isFinished(durationFrames: Int, loopEnabled: Bool) -> Bool {
        guard !loopEnabled, durationFrames > 0, let nextFrame else { return false }
        return nextFrame >= durationFrames
    }
}

@MainActor
final class PreviewIdleCacheFiller {
    static let startDelayNanoseconds: UInt64 = 350_000_000

    func canFill(
        isPlaying: Bool,
        isExporting: Bool,
        sceneIsActive: Bool,
        thermalState: ProcessInfo.ThermalState,
        isLowPowerModeEnabled: Bool
    ) -> Bool {
        !isPlaying &&
        !isExporting &&
        sceneIsActive &&
        !isLowPowerModeEnabled &&
        thermalState != .serious &&
        thermalState != .critical
    }

    func ranges(
        startingAt frame: Int,
        durationFrames: Int,
        chunkSize: Int
    ) -> AnySequence<Range<Int>> {
        guard durationFrames > 0 else { return AnySequence<Range<Int>>([]) }
        let start = min(max(frame, 0), durationFrames - 1)
        let size = max(chunkSize, 1)
        return AnySequence<Range<Int>> {
            var cursor = start
            var wrapped = false
            return AnyIterator {
                if !wrapped {
                    if cursor < durationFrames {
                        let end = min(cursor + size, durationFrames)
                        defer { cursor = end }
                        return cursor..<end
                    }
                    wrapped = true
                    cursor = 0
                }
                guard cursor < start else { return nil }
                let end = min(cursor + size, start)
                defer { cursor = end }
                return cursor..<end
            }
        }
    }
}


enum PreviewPlaybackBufferPolicy {
    static func frameCount(frameRate: Int, physicalMemory: UInt64) -> Int {
        let fps = min(max(frameRate, 1), 120)
        let lowMemoryDevice = physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        return min(max(fps / 4, 2), lowMemoryDevice ? 4 : 8)
    }

    static func maximumLeadFrames(frameRate: Int, physicalMemory: UInt64) -> Int {
        let fps = min(max(frameRate, 1), 120)
        let lowMemoryDevice = physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        let leadDuration = lowMemoryDevice ? 0.5 : 1.0
        return max(Int((Double(fps) * leadDuration).rounded(.up)), frameCount(
            frameRate: fps,
            physicalMemory: physicalMemory
        ))
    }
}
