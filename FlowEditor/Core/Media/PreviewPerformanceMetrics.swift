import Combine
import Foundation
import SwiftUI

@MainActor
final class PreviewPerformanceMetrics: ObservableObject {
    static let shared = PreviewPerformanceMetrics()

    @Published private(set) var memoryHits = 0
    @Published private(set) var diskHits = 0
    @Published private(set) var misses = 0
    @Published private(set) var renderedFrames = 0
    @Published private(set) var droppedFrames = 0
    @Published private(set) var cacheBytes = 0
    @Published private(set) var previewCacheBytes = 0
    @Published private(set) var decodedFrameBytes = 0
    @Published private(set) var decoderSessionCount = 0
    @Published private(set) var decoderRingBytes = 0
    @Published private(set) var processMemoryBytes = 0
    @Published private(set) var gpuCommandBufferCount = 0
    @Published private(set) var gpuWaitCount = 0
    @Published private(set) var lastGPUWaitMilliseconds = 0.0
    @Published private(set) var gpuErrorCount = 0
    @Published private(set) var evictionCount = 0
    @Published private(set) var evictedBytes = 0
    @Published private(set) var diskEvictionCount = 0
    @Published private(set) var evictionReasons: [String: Int] = [:]
    @Published private(set) var producerLeadFrames = 0
    @Published private(set) var lastRenderMilliseconds = 0.0
    @Published private(set) var thermalState = ProcessInfo.processInfo.thermalState

    private var lastThermalSample = Date.distantPast

    func recordCacheHit(disk: Bool = false) {
        if disk { diskHits += 1 } else { memoryHits += 1 }
        refreshThermalState()
    }

    func recordCacheMiss() {
        misses += 1
        refreshThermalState()
    }

    func recordRenderedFrame(duration: TimeInterval) {
        renderedFrames += 1
        lastRenderMilliseconds = max(duration, 0) * 1_000
        refreshThermalState()
    }

    func recordDroppedFrame() {
        droppedFrames += 1
    }

    func updateCacheBytes(_ bytes: Int) {
        previewCacheBytes = max(bytes, 0)
        cacheBytes = previewCacheBytes + decodedFrameBytes + decoderRingBytes
    }

    func updateDecodedFrameBytes(_ bytes: Int) {
        decodedFrameBytes = max(bytes, 0)
        cacheBytes = previewCacheBytes + decodedFrameBytes + decoderRingBytes
    }

    func updateProducerLead(_ frames: Int) {
        producerLeadFrames = max(frames, 0)
    }

    func updateDecoderSessionCount(_ count: Int) {
        decoderSessionCount = max(count, 0)
    }

    func updateDecoderRingBytes(_ bytes: Int) {
        decoderRingBytes = max(bytes, 0)
        cacheBytes = previewCacheBytes + decodedFrameBytes + decoderRingBytes
    }

    func updateProcessMemory(_ bytes: Int) {
        processMemoryBytes = max(bytes, 0)
    }

    func recordGPUCommandBuffer() {
        gpuCommandBufferCount += 1
    }

    func recordGPUWait(duration: TimeInterval) {
        gpuWaitCount += 1
        lastGPUWaitMilliseconds = max(duration, 0) * 1_000
    }

    func recordGPUError() {
        gpuErrorCount += 1
    }

    func recordEviction(bytes: Int, reason: String, disk: Bool = false) {
        evictionReasons[reason, default: 0] += 1
        if disk {
            diskEvictionCount += 1
        } else {
            evictionCount += 1
            evictedBytes += max(bytes, 0)
        }
    }

    func refreshThermalState() {
        guard Date().timeIntervalSince(lastThermalSample) >= 1 else { return }
        lastThermalSample = Date()
        thermalState = ProcessInfo.processInfo.thermalState
    }

    func reset() {
        memoryHits = 0
        diskHits = 0
        misses = 0
        renderedFrames = 0
        droppedFrames = 0
        producerLeadFrames = 0
        evictionCount = 0
        evictedBytes = 0
        diskEvictionCount = 0
        evictionReasons.removeAll()
        gpuCommandBufferCount = 0
        gpuWaitCount = 0
        lastGPUWaitMilliseconds = 0
        gpuErrorCount = 0
        lastRenderMilliseconds = 0
        refreshThermalState()
    }
}

@MainActor
struct PreviewCacheDebugHUD: View {
    @ObservedObject private var metrics = PreviewPerformanceMetrics.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("PREVIEW")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
            Text("RAM \(metrics.memoryHits)  DISK \(metrics.diskHits)  MISS \(metrics.misses)")
            Text("CACHE \(ByteCountFormatter.string(fromByteCount: Int64(metrics.cacheBytes), countStyle: .memory))")
            Text("RENDER \(metrics.lastRenderMilliseconds, specifier: "%.1f") ms  DROP \(metrics.droppedFrames)")
            Text("LEAD \(metrics.producerLeadFrames)f  DECODERS \(metrics.decoderSessionCount)")
            Text("DECODER RING \(ByteCountFormatter.string(fromByteCount: Int64(metrics.decoderRingBytes), countStyle: .memory))")
            Text("RSS \(ByteCountFormatter.string(fromByteCount: Int64(metrics.processMemoryBytes), countStyle: .memory))  THERMAL \(metrics.thermalState.rawValue)")
            Text("EVICT \(metrics.evictionCount) / DISK \(metrics.diskEvictionCount)")
            Text("GPU CB \(metrics.gpuCommandBufferCount)  WAIT \(metrics.lastGPUWaitMilliseconds, specifier: "%.1f") ms  ERR \(metrics.gpuErrorCount)")
        }
        .font(.system(size: 8, weight: .medium, design: .monospaced))
        .foregroundStyle(.white)
        .padding(7)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityIdentifier("editor.preview.debugHUD")
    }
}
