import Foundation

final class PreviewQualityController {
    private let lock = NSLock()
    private let baseDimension: CGFloat
    private var currentDimension: CGFloat
    private var renderDurations: [Double] = []
    private var framesSinceAdjustment = Int.max
    private let sampleWindowCapacity = 24
    private let minimumSamplesForReduction = 8
    private let minimumSamplesForRecovery = 20
    private let minimumAdjustmentInterval = 12

    init() {
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        baseDimension = lowMemoryDevice ? 420 : 540
        currentDimension = baseDimension
        renderDurations.reserveCapacity(sampleWindowCapacity)
    }

    func dimension() -> CGFloat {
        lock.lock()
        defer { lock.unlock() }
        let thermalLimit: CGFloat
        switch ProcessInfo.processInfo.thermalState {
        case .serious: thermalLimit = 360
        case .critical: thermalLimit = 270
        case .fair: thermalLimit = baseDimension * 0.85
        case .nominal: thermalLimit = baseDimension
        @unknown default: thermalLimit = 360
        }
        return min(currentDimension, thermalLimit)
    }

    func record(renderDuration: Double, frameRate: Int) {
        guard renderDuration.isFinite, renderDuration > 0 else { return }
        let targetFrameDuration = 1 / Double(max(frameRate, 1))
        lock.lock()
        defer { lock.unlock() }

        renderDurations.append(renderDuration)
        if renderDurations.count > sampleWindowCapacity {
            renderDurations.removeFirst(renderDurations.count - sampleWindowCapacity)
        }
        if framesSinceAdjustment < Int.max {
            framesSinceAdjustment += 1
        }

        guard renderDurations.count >= minimumSamplesForReduction else { return }
        let average = renderDurations.reduce(0, +) / Double(renderDurations.count)
        guard average.isFinite else { return }

        if framesSinceAdjustment >= minimumAdjustmentInterval,
           average > targetFrameDuration * 1.08 {
            currentDimension = max(currentDimension * 0.82, 270)
            framesSinceAdjustment = 0
            renderDurations.removeAll(keepingCapacity: true)
            return
        }

        guard renderDurations.count >= minimumSamplesForRecovery,
              framesSinceAdjustment >= minimumAdjustmentInterval * 2,
              average < targetFrameDuration * 0.62 else { return }

        currentDimension = min(currentDimension * 1.08, baseDimension)
        framesSinceAdjustment = 0
        renderDurations.removeAll(keepingCapacity: true)
    }

    func reduceForMemoryPressure() {
        lock.lock()
        currentDimension = min(currentDimension, 360)
        renderDurations.removeAll(keepingCapacity: true)
        framesSinceAdjustment = 0
        lock.unlock()
    }
}
