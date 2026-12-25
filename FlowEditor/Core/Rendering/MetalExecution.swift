import Foundation
import Metal
import os

enum MetalExecutionError: LocalizedError {
    case deviceUnavailable
    case commandQueueUnavailable
    case commandBufferUnavailable
    case computeEncoderUnavailable
    case pipelineUnavailable(String)
    case commandExecutionFailed(String)

    var errorDescription: String? {
        switch self {
        case .deviceUnavailable:
            return "Metal is not available on this device."
        case .commandQueueUnavailable:
            return "Unable to create a Metal command queue."
        case .commandBufferUnavailable:
            return "Unable to create a Metal command buffer."
        case .computeEncoderUnavailable:
            return "Unable to create a Metal compute encoder."
        case .pipelineUnavailable(let name):
            return "Unable to create the Metal compute pipeline for \(name)."
        case .commandExecutionFailed(let reason):
            return "Metal command execution failed: \(reason)"
        }
    }
}

final class MetalShaderCompiler {
    private let device: MTLDevice

    init(device: MTLDevice) {
        self.device = device
    }

    func compile(source: String, options: MTLCompileOptions? = nil) throws -> MTLLibrary {
        try device.makeLibrary(source: source, options: options)
    }
}

final class MetalPipelineCache {
    private let device: MTLDevice
    private let lock = NSLock()
    private var pipelines: [String: MTLComputePipelineState] = [:]

    init(device: MTLDevice) {
        self.device = device
    }

    func pipeline(
        library: MTLLibrary,
        functionName: String,
        cacheKey: String
    ) throws -> MTLComputePipelineState {
        lock.lock()
        if let cached = pipelines[cacheKey] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let function = library.makeFunction(name: functionName),
              function.functionType == .kernel else {
            throw MetalExecutionError.pipelineUnavailable(functionName)
        }
        let compiled = try device.makeComputePipelineState(function: function)

        lock.lock()
        defer { lock.unlock() }
        if let cached = pipelines[cacheKey] {
            return cached
        }
        pipelines[cacheKey] = compiled
        return compiled
    }

    func removePipeline(for cacheKey: String) {
        lock.lock()
        pipelines.removeValue(forKey: cacheKey)
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        pipelines.removeAll(keepingCapacity: false)
        lock.unlock()
    }
}

final class MetalTexturePool {
    private struct Key: Hashable {
        let width: Int
        let height: Int
        let pixelFormat: UInt
        let usage: UInt
        let storageMode: UInt
    }

    private let device: MTLDevice
    private let lock = NSLock()
    private let maximumPooledTextures: Int
    private var maximumPooledBytes: Int
    private var available: [Key: [MTLTexture]] = [:]
    private var pooledCount = 0
    private var pooledBytes = 0

    var pooledByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pooledBytes
    }

    init(
        device: MTLDevice,
        maximumPooledTextures: Int = 24,
        maximumPooledBytes: Int = 64 * 1_024 * 1_024
    ) {
        self.device = device
        self.maximumPooledTextures = max(maximumPooledTextures, 0)
        self.maximumPooledBytes = max(maximumPooledBytes, 0)
    }

    func acquire(
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat = .bgra8Unorm,
        usage: MTLTextureUsage = [.shaderRead, .shaderWrite],
        storageMode: MTLStorageMode = .private
    ) -> MTLTexture? {
        guard width > 0, height > 0 else { return nil }
        let key = Key(
            width: width,
            height: height,
            pixelFormat: pixelFormat.rawValue,
            usage: usage.rawValue,
            storageMode: storageMode.rawValue
        )

        lock.lock()
        if var textures = available[key], let texture = textures.popLast() {
            pooledCount -= 1
            pooledBytes -= estimatedByteCount(for: texture)
            if textures.isEmpty {
                available.removeValue(forKey: key)
            } else {
                available[key] = textures
            }
            lock.unlock()
            return texture
        }
        lock.unlock()

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = usage
        descriptor.storageMode = storageMode
        return device.makeTexture(descriptor: descriptor)
    }

    func recycle(_ texture: MTLTexture) {
        let key = Key(
            width: texture.width,
            height: texture.height,
            pixelFormat: texture.pixelFormat.rawValue,
            usage: texture.usage.rawValue,
            storageMode: texture.storageMode.rawValue
        )

        let byteCount = estimatedByteCount(for: texture)
        lock.lock()
        defer { lock.unlock() }
        guard byteCount > 0,
              byteCount <= maximumPooledBytes,
              pooledCount < maximumPooledTextures,
              pooledBytes <= maximumPooledBytes - byteCount else { return }
        available[key, default: []].append(texture)
        pooledCount += 1
        pooledBytes += byteCount
    }

    func updateMemoryBudget(maximumPooledBytes: Int) {
        lock.lock()
        self.maximumPooledBytes = max(maximumPooledBytes, 0)
        while pooledBytes > self.maximumPooledBytes,
              let key = available.keys.first,
              var textures = available[key],
              let texture = textures.popLast() {
            pooledBytes -= estimatedByteCount(for: texture)
            pooledCount -= 1
            if textures.isEmpty {
                available.removeValue(forKey: key)
            } else {
                available[key] = textures
            }
        }
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        available.removeAll(keepingCapacity: false)
        pooledCount = 0
        pooledBytes = 0
        lock.unlock()
    }

    private func estimatedByteCount(for texture: MTLTexture) -> Int {
        let bytesPerPixel: Int
        switch texture.pixelFormat {
        case .r8Unorm, .r8Snorm, .r8Uint, .r8Sint:
            bytesPerPixel = 1
        case .r16Unorm, .r16Snorm, .r16Uint, .r16Sint, .r16Float,
             .rg8Unorm, .rg8Snorm, .rg8Uint, .rg8Sint:
            bytesPerPixel = 2
        case .r32Uint, .r32Sint, .r32Float,
             .rg16Unorm, .rg16Snorm, .rg16Uint, .rg16Sint, .rg16Float,
             .rgba8Unorm, .rgba8Unorm_srgb, .bgra8Unorm, .bgra8Unorm_srgb,
             .rgba8Snorm, .rgba8Uint, .rgba8Sint:
            bytesPerPixel = 4
        case .rg32Uint, .rg32Sint, .rg32Float,
             .rgba16Unorm, .rgba16Snorm, .rgba16Uint, .rgba16Sint, .rgba16Float:
            bytesPerPixel = 8
        case .rgba32Uint, .rgba32Sint, .rgba32Float:
            bytesPerPixel = 16
        default:
            bytesPerPixel = 16
        }
        let (pixelCount, pixelOverflow) = texture.width.multipliedReportingOverflow(by: texture.height)
        guard !pixelOverflow else { return Int.max }
        let (byteCount, byteOverflow) = pixelCount.multipliedReportingOverflow(by: bytesPerPixel)
        return byteOverflow ? Int.max : byteCount
    }
}


final class MetalBufferPool {
    private let device: MTLDevice
    private let lock = NSLock()
    private var maximumPooledBytes: Int
    private var pooledBytes = 0
    private var available: [Int: [MTLBuffer]] = [:]

    init(device: MTLDevice, maximumPooledBytes: Int = 4 * 1_024 * 1_024) {
        self.device = device
        self.maximumPooledBytes = max(maximumPooledBytes, 0)
    }

    func acquire(data: Data) -> MTLBuffer? {
        guard !data.isEmpty else { return nil }
        let capacity = Self.capacity(for: data.count)
        lock.lock()
        var buffer: MTLBuffer?
        if var buffers = available[capacity], let reused = buffers.popLast() {
            pooledBytes -= capacity
            if buffers.isEmpty {
                available.removeValue(forKey: capacity)
            } else {
                available[capacity] = buffers
            }
            buffer = reused
        }
        lock.unlock()

        guard let result = buffer ?? device.makeBuffer(length: capacity, options: .storageModeShared) else {
            return nil
        }
        data.withUnsafeBytes { bytes in
            if let baseAddress = bytes.baseAddress {
                result.contents().copyMemory(from: baseAddress, byteCount: data.count)
            }
        }
        return result
    }

    func recycle(_ buffer: MTLBuffer) {
        let capacity = buffer.length
        lock.lock()
        defer { lock.unlock() }
        guard capacity > 0,
              capacity <= maximumPooledBytes,
              pooledBytes <= maximumPooledBytes - capacity else { return }
        available[capacity, default: []].append(buffer)
        pooledBytes += capacity
    }

    func updateMemoryBudget(maximumPooledBytes: Int) {
        lock.lock()
        self.maximumPooledBytes = max(maximumPooledBytes, 0)
        while pooledBytes > self.maximumPooledBytes,
              let key = available.keys.first,
              var buffers = available[key],
              let buffer = buffers.popLast() {
            pooledBytes -= buffer.length
            if buffers.isEmpty {
                available.removeValue(forKey: key)
            } else {
                available[key] = buffers
            }
        }
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        available.removeAll(keepingCapacity: false)
        pooledBytes = 0
        lock.unlock()
    }

    private static func capacity(for length: Int) -> Int {
        var capacity = 256
        while capacity < length && capacity <= Int.max / 2 {
            capacity *= 2
        }
        return max(capacity, length)
    }
}

final class MetalComputeDispatcher {
    private static let performanceLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.flow.editor",
        category: "PreviewGPU"
    )
    private let commandQueue: MTLCommandQueue

    init(commandQueue: MTLCommandQueue) {
        self.commandQueue = commandQueue
    }

    @discardableResult
    func dispatch(
        pipeline: MTLComputePipelineState,
        threadCount: MTLSize,
        textures: [Int: MTLTexture] = [:],
        buffers: [Int: MTLBuffer] = [:],
        waitUntilCompleted: Bool = false
    ) throws -> MTLCommandBuffer {
        let commandBuffer = try makeCommandBuffer()
        try encode(
            pipeline: pipeline,
            threadCount: threadCount,
            textures: textures,
            buffers: buffers,
            into: commandBuffer
        )
        commandBuffer.commit()
        if waitUntilCompleted {
            try waitForCompletion(commandBuffer)
        }
        return commandBuffer
    }
    func makeCommandBuffer() throws -> MTLCommandBuffer {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            throw MetalExecutionError.commandBufferUnavailable
        }
        Task { @MainActor in PreviewPerformanceMetrics.shared.recordGPUCommandBuffer() }
        return commandBuffer
    }

    func encode(
        pipeline: MTLComputePipelineState,
        threadCount: MTLSize,
        textures: [Int: MTLTexture] = [:],
        buffers: [Int: MTLBuffer] = [:],
        into commandBuffer: MTLCommandBuffer
    ) throws {
        guard threadCount.width > 0, threadCount.height > 0, threadCount.depth > 0 else {
            throw MetalExecutionError.commandExecutionFailed("Thread dimensions must be positive.")
        }
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw MetalExecutionError.computeEncoderUnavailable
        }
        encoder.setComputePipelineState(pipeline)
        for (index, texture) in textures { encoder.setTexture(texture, index: index) }
        for (index, buffer) in buffers { encoder.setBuffer(buffer, offset: 0, index: index) }
        let width = pipeline.threadExecutionWidth
        let height = max(1, pipeline.maxTotalThreadsPerThreadgroup / max(width, 1))
        encoder.dispatchThreads(threadCount, threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
        encoder.endEncoding()
    }

    func waitForCompletion(_ commandBuffer: MTLCommandBuffer) throws {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "MetalWait", signpostID: signpostID)
        commandBuffer.waitUntilCompleted()
        let duration = ProcessInfo.processInfo.systemUptime - startedAt
        os_signpost(.end, log: Self.performanceLog, name: "MetalWait", signpostID: signpostID,
                    "duration_ms=%.3f status=%d", duration * 1_000, commandBuffer.status.rawValue)
        Task { @MainActor in PreviewPerformanceMetrics.shared.recordGPUWait(duration: duration) }
        if commandBuffer.status == .error {
            Task { @MainActor in PreviewPerformanceMetrics.shared.recordGPUError() }
            throw MetalExecutionError.commandExecutionFailed(
                commandBuffer.error?.localizedDescription ?? "Unknown GPU error."
            )
        }
    }

    func commitAndWaitAsync(_ commandBuffer: MTLCommandBuffer) async throws {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let signpostID = OSSignpostID(log: Self.performanceLog)
        os_signpost(.begin, log: Self.performanceLog, name: "MetalWaitAsync", signpostID: signpostID)
        defer {
            let duration = ProcessInfo.processInfo.systemUptime - startedAt
            os_signpost(.end, log: Self.performanceLog, name: "MetalWaitAsync", signpostID: signpostID,
                        "duration_ms=%.3f status=%d", duration * 1_000, commandBuffer.status.rawValue)
            Task { @MainActor in PreviewPerformanceMetrics.shared.recordGPUWait(duration: duration) }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            commandBuffer.addCompletedHandler { buffer in
                if buffer.status == .error {
                    Task { @MainActor in PreviewPerformanceMetrics.shared.recordGPUError() }
                    continuation.resume(throwing: MetalExecutionError.commandExecutionFailed(
                        buffer.error?.localizedDescription ?? "Unknown GPU error."
                    ))
                } else {
                    continuation.resume()
                }
            }
            commandBuffer.commit()
        }
    }
}
