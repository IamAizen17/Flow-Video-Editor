import CoreImage
import CoreGraphics
import Metal
import Foundation

enum RenderingBackend {
    case automatic
    case cpu
    case gpu
}

enum RenderContextError: Error {
    case gpuUnavailable
}

final class MetalDeviceManager {
    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    let gpuImageContext: CIContext?
    let cpuImageContext: CIContext
    let shaderCompiler: MetalShaderCompiler?
    let pipelineCache: MetalPipelineCache?
    let texturePool: MetalTexturePool?
    let bufferPool: MetalBufferPool?
    let computeDispatcher: MetalComputeDispatcher?
    private let defaultMaximumPooledBytes: Int
    private let defaultMaximumPooledBufferBytes: Int

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        self.device = device
        let lowMemoryDevice = ProcessInfo.processInfo.physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        let maximumPooledBytes = lowMemoryDevice ? 32 * 1_024 * 1_024 : 64 * 1_024 * 1_024
        defaultMaximumPooledBytes = maximumPooledBytes
        let maximumPooledBufferBytes = lowMemoryDevice ? 2 * 1_024 * 1_024 : 4 * 1_024 * 1_024
        defaultMaximumPooledBufferBytes = maximumPooledBufferBytes
        let queue = device?.makeCommandQueue()
        commandQueue = queue
        gpuImageContext = device.map {
            CIContext(mtlDevice: $0, options: [.cacheIntermediates: !lowMemoryDevice])
        }
        cpuImageContext = CIContext(options: [.cacheIntermediates: false])
        shaderCompiler = device.map(MetalShaderCompiler.init(device:))
        pipelineCache = device.map(MetalPipelineCache.init(device:))
        texturePool = device.map {
            MetalTexturePool(
                device: $0,
                maximumPooledTextures: lowMemoryDevice ? 12 : 24,
                maximumPooledBytes: maximumPooledBytes
            )
        }
        bufferPool = device.map { MetalBufferPool(device: $0, maximumPooledBytes: maximumPooledBufferBytes) }
        computeDispatcher = queue.map(MetalComputeDispatcher.init(commandQueue:))
    }

    var pooledTextureBytes: Int {
        texturePool?.pooledByteCount ?? 0
    }

    func updateMemoryBudget(maximumPooledBytes: Int) {
        texturePool?.updateMemoryBudget(maximumPooledBytes: maximumPooledBytes)
        bufferPool?.updateMemoryBudget(maximumPooledBytes: min(maximumPooledBytes / 8, defaultMaximumPooledBufferBytes))
    }

    func restoreMemoryBudget() {
        texturePool?.updateMemoryBudget(maximumPooledBytes: defaultMaximumPooledBytes)
        bufferPool?.updateMemoryBudget(maximumPooledBytes: defaultMaximumPooledBufferBytes)
    }

    func clearCaches() {
        gpuImageContext?.clearCaches()
        cpuImageContext.clearCaches()
        texturePool?.removeAll()
        bufferPool?.removeAll()
    }

    var isGPUAvailable: Bool {
        device != nil && commandQueue != nil && gpuImageContext != nil
    }

    func imageContext(for backend: RenderingBackend) throws -> CIContext {
        switch backend {
        case .cpu:
            return cpuImageContext
        case .gpu:
            guard let gpuImageContext else {
                throw RenderContextError.gpuUnavailable
            }
            return gpuImageContext
        case .automatic:
            return gpuImageContext ?? cpuImageContext
        }
    }

    func makeRenderContext(
        backend: RenderingBackend = .automatic,
        frameIndex: Int? = nil,
        renderSize: CGSize? = nil,
        textureQuality: MetalTextureQuality = .final
    ) throws -> RenderContext {
        RenderContext(
            backend: backend,
            imageContext: try imageContext(for: backend),
            frameIndex: frameIndex,
            renderSize: renderSize,
            metalDevice: device,
            metalImageContext: gpuImageContext,
            pipelineCache: pipelineCache,
            texturePool: texturePool,
            bufferPool: bufferPool,
            computeDispatcher: computeDispatcher,
            texturePixelFormat: textureQuality.pixelFormat
        )
    }
}

struct RenderContext {
    let backend: RenderingBackend
    let imageContext: CIContext
    let frameIndex: Int?
    let renderSize: CGSize?
    let metalDevice: MTLDevice?
    let metalImageContext: CIContext?
    let pipelineCache: MetalPipelineCache?
    let texturePool: MetalTexturePool?
    let bufferPool: MetalBufferPool?
    let computeDispatcher: MetalComputeDispatcher?
    let texturePixelFormat: MTLPixelFormat

    init(
        backend: RenderingBackend,
        imageContext: CIContext,
        frameIndex: Int? = nil,
        renderSize: CGSize? = nil,
        metalDevice: MTLDevice? = nil,
        metalImageContext: CIContext? = nil,
        pipelineCache: MetalPipelineCache? = nil,
        texturePool: MetalTexturePool? = nil,
        bufferPool: MetalBufferPool? = nil,
        computeDispatcher: MetalComputeDispatcher? = nil,
        texturePixelFormat: MTLPixelFormat = .rgba16Float
    ) {
        self.backend = backend
        self.imageContext = imageContext
        self.frameIndex = frameIndex
        self.renderSize = renderSize
        self.metalDevice = metalDevice
        self.metalImageContext = metalImageContext
        self.pipelineCache = pipelineCache
        self.texturePool = texturePool
        self.bufferPool = bufferPool
        self.computeDispatcher = computeDispatcher
        self.texturePixelFormat = texturePixelFormat
    }
}
