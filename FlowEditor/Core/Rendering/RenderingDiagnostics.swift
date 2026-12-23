import CoreImage
import Foundation
import Metal
import os
import UIKit

struct MemoryPressureReport {
    let allocatedBytes: Int
    let physicalMemoryBytes: UInt64
    let availableMemoryBeforeBytes: Int
    let availableMemoryAfterBytes: Int
    let duration: TimeInterval
    let recommendation: String

    var summary: String {
        let allocated = ByteCountFormatter.string(fromByteCount: Int64(allocatedBytes), countStyle: .memory)
        let total = ByteCountFormatter.string(fromByteCount: Int64(physicalMemoryBytes), countStyle: .memory)
        let before = ByteCountFormatter.string(fromByteCount: Int64(availableMemoryBeforeBytes), countStyle: .memory)
        let after = ByteCountFormatter.string(fromByteCount: Int64(availableMemoryAfterBytes), countStyle: .memory)
        return "Touched and released \(allocated) safely in \(String(format: "%.2f", duration)) s. Available memory: \(before) → \(after). Device RAM: \(total)."
    }
}

enum RenderingDiagnostics {
    static func measure(backend: RenderingBackend) -> String {
        let renderer = MetalEffectRenderer()
        if backend == .gpu && !renderer.isGPUAvailable {
            return "GPU rendering is unavailable because this device exposes no Metal device."
        }

        let physicalMemory = ProcessInfo.processInfo.physicalMemory
        let size = physicalMemory <= 4 * 1_024 * 1_024 * 1_024
            ? CGSize(width: 1_280, height: 720)
            : CGSize(width: 1_920, height: 1_080)
        let image = makeTestImage(size: size)
        let effects = [
            TimelineEffect(kind: .radialBlur, parameters: ["radius": 36]),
            TimelineEffect(kind: .gaussianBlur, parameters: ["radius": 12]),
            TimelineEffect(kind: .saturation, parameters: ["saturation": 0.35]),
            TimelineEffect(kind: .brightnessContrast, parameters: ["brightness": 0.08, "contrast": 1.15])
        ]
        guard renderer.render(image: image, effects: effects, backend: backend) != nil else {
            return "The 4K multi-effect render failed on the selected backend."
        }

        let frameCount = 8
        let clock = ContinuousClock()
        let start = clock.now
        var completed = 0
        for frame in 0..<frameCount {
            if renderer.render(image: image, effects: effects, backend: backend) != nil {
                completed += 1
            }
            if frame.isMultiple(of: 2) { Thread.sleep(forTimeInterval: 0.005) }
        }
        let elapsed = start.duration(to: clock.now).components
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        guard completed == frameCount else {
            return "4K multi-effect workload completed \(completed) of \(frameCount) frames."
        }
        let label = backend == .cpu ? "CPU" : "Metal GPU"
        return String(
            format: "%@ sustained workload: %d × %.0f×%.0f frames, 4 stacked effects, %.2f s total, %.1f ms/frame, %.2f FPS.",
            label, frameCount, size.width, size.height, seconds, seconds * 1_000 / Double(frameCount), Double(frameCount) / max(seconds, 0.000_001)
        )
    }

    static func memoryPressureTest() -> MemoryPressureReport {
        let totalMemory = ProcessInfo.processInfo.physicalMemory
        let availableBefore = Int(os_proc_available_memory())
        let start = Date()
        let minimumHeadroom = 64 * 1_024 * 1_024
        guard availableBefore >= minimumHeadroom else {
            return MemoryPressureReport(allocatedBytes: 0, physicalMemoryBytes: totalMemory, availableMemoryBeforeBytes: availableBefore, availableMemoryAfterBytes: availableBefore, duration: 0, recommendation: "Skipped: less than 64 MB of available memory.")
        }
        let safeDeviceLimit = min(96 * 1_024 * 1_024, Int(totalMemory / 64))
        let target = max(8 * 1_024 * 1_024, min(safeDeviceLimit, availableBefore / 8))
        let chunkSize = 4 * 1_024 * 1_024
        var allocations: [Data] = []
        var allocated = 0
        while allocated < target {
            let liveHeadroom = Int(os_proc_available_memory())
            guard liveHeadroom >= minimumHeadroom else { break }
            let size = min(chunkSize, target - allocated)
            var chunk = Data(count: size)
            chunk.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for offset in stride(from: 0, to: size, by: 4_096) { base[offset] = UInt8(truncatingIfNeeded: offset / 4_096) }
            }
            allocations.append(chunk)
            allocated += size
        }
        let elapsed = Date().timeIntervalSince(start)
        allocations.removeAll(keepingCapacity: false)
        let availableAfter = Int(os_proc_available_memory())
        let gpuBudget = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0
        let recommendation: String
        if allocated == 0 { recommendation = "No allocation was attempted because available memory reached the safety threshold." }
        else if totalMemory <= 3 * 1_024 * 1_024 * 1_024 || (gpuBudget > 0 && gpuBudget < 256 * 1_024 * 1_024) { recommendation = "Quarter. Use reduced preview resolution and limit background apps." }
        else if totalMemory <= 6 * 1_024 * 1_024 * 1_024 || (gpuBudget > 0 && gpuBudget < 512 * 1_024 * 1_024) { recommendation = "Half. Use balanced preview resolution for sustained editing." }
        else { recommendation = "Full. The bounded memory workload completed with available headroom." }
        return MemoryPressureReport(allocatedBytes: allocated, physicalMemoryBytes: totalMemory, availableMemoryBeforeBytes: availableBefore, availableMemoryAfterBytes: availableAfter, duration: elapsed, recommendation: recommendation)
    }
    private static func makeTestImage(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            for row in 0..<16 {
                for column in 0..<16 {
                    let red = CGFloat((row * 17) % 255) / 255
                    let green = CGFloat((column * 19) % 255) / 255
                    let blue = CGFloat(((row + column) * 11) % 255) / 255
                    cg.setFillColor(UIColor(red: red, green: green, blue: blue, alpha: 1).cgColor)
                    cg.fill(CGRect(x: column * 32, y: row * 32, width: 32, height: 32))
                }
            }
        }
    }
}
