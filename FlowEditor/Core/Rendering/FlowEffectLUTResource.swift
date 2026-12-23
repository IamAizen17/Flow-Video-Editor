import CryptoKit
import Foundation
import Metal

enum FlowEffectLUTBinding {
    static let textureBaseIndex = 74
    static let maximumResources = 8
    static let contextBufferIndex = 3
}

enum FlowEffectLUTError: LocalizedError {
    case invalidCube(String)
    case textureAllocationFailed

    var errorDescription: String? {
        switch self {
        case .invalidCube(let reason): return "Invalid 3D LUT resource: \(reason)"
        case .textureAllocationFailed: return "Flow could not allocate the 3D LUT texture."
        }
    }
}

struct FlowCubeLUT {
    let size: Int
    let domainMin: SIMD3<Float>
    let domainMax: SIMD3<Float>
    let values: [SIMD4<Float>]

    static func parse(data: Data) throws -> FlowCubeLUT {
        guard let source = String(data: data, encoding: .utf8), !source.isEmpty else {
            throw FlowEffectLUTError.invalidCube("The resource must be non-empty UTF-8 text.")
        }

        var size: Int?
        var domainMin = SIMD3<Float>(repeating: 0)
        var domainMax = SIMD3<Float>(repeating: 1)
        var values: [SIMD4<Float>] = []

        for rawLine in source.split(whereSeparator: \.isNewline) {
            let withoutComment = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let line = String(withoutComment).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let components = line.split(whereSeparator: { $0.isWhitespace })
            guard let directive = components.first else { continue }

            switch directive.uppercased() {
            case "TITLE":
                continue
            case "LUT_3D_SIZE":
                guard components.count == 2, let parsed = Int(String(components[1])), (2...64).contains(parsed) else {
                    throw FlowEffectLUTError.invalidCube("LUT_3D_SIZE must be an integer from 2 through 64.")
                }
                guard size == nil else {
                    throw FlowEffectLUTError.invalidCube("The file declares more than one LUT_3D_SIZE.")
                }
                size = parsed
            case "LUT_1D_SIZE":
                throw FlowEffectLUTError.invalidCube("Only 3D .cube LUT resources are supported.")
            case "DOMAIN_MIN", "DOMAIN_MAX":
                guard components.count == 4,
                      let x = Float(String(components[1])), let y = Float(String(components[2])), let z = Float(String(components[3])),
                      x.isFinite, y.isFinite, z.isFinite else {
                    throw FlowEffectLUTError.invalidCube("\(directive) must contain three finite values.")
                }
                if directive.uppercased() == "DOMAIN_MIN" {
                    domainMin = SIMD3<Float>(x, y, z)
                } else {
                    domainMax = SIMD3<Float>(x, y, z)
                }
            default:
                guard components.count == 3 || components.count == 4,
                      let red = Float(String(components[0])), let green = Float(String(components[1])), let blue = Float(String(components[2])),
                      red.isFinite, green.isFinite, blue.isFinite else {
                    throw FlowEffectLUTError.invalidCube("A LUT entry must contain three or four finite channel values.")
                }
                let alpha: Float
                if components.count == 4 {
                    guard let parsedAlpha = Float(String(components[3])), parsedAlpha.isFinite else {
                        throw FlowEffectLUTError.invalidCube("A LUT alpha value must be finite.")
                    }
                    alpha = parsedAlpha
                } else {
                    alpha = 1
                }
                values.append(SIMD4<Float>(red, green, blue, alpha))
            }
        }

        guard let size else {
            throw FlowEffectLUTError.invalidCube("LUT_3D_SIZE is missing.")
        }
        let expectedCount = size * size * size
        guard values.count == expectedCount else {
            throw FlowEffectLUTError.invalidCube("Expected \(expectedCount) entries but found \(values.count).")
        }
        guard domainMin.x < domainMax.x, domainMin.y < domainMax.y, domainMin.z < domainMax.z else {
            throw FlowEffectLUTError.invalidCube("DOMAIN_MAX must be greater than DOMAIN_MIN on every channel.")
        }
        return FlowCubeLUT(size: size, domainMin: domainMin, domainMax: domainMax, values: values)
    }

    func makeTexture(device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = MTLPixelFormat.rgba16Float
        descriptor.width = size
        descriptor.height = size
        descriptor.depth = size
        descriptor.mipmapLevelCount = 1
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw FlowEffectLUTError.textureAllocationFailed
        }

        var halfValues: [UInt16] = []
        halfValues.reserveCapacity(values.count * 4)
        for value in values {
            halfValues.append(Float16(value.x).bitPattern.littleEndian)
            halfValues.append(Float16(value.y).bitPattern.littleEndian)
            halfValues.append(Float16(value.z).bitPattern.littleEndian)
            halfValues.append(Float16(value.w).bitPattern.littleEndian)
        }
        let bytes = halfValues.withUnsafeBytes { Data($0) }
        bytes.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake3D(0, 0, 0, size, size, size),
                mipmapLevel: 0,
                slice: 0,
                withBytes: baseAddress,
                bytesPerRow: size * 8,
                bytesPerImage: size * size * 8
            )
        }
        return texture
    }
}

struct FlowEffectLUTTextureBinding {
    let texture: MTLTexture
    let domainMin: SIMD3<Float>
    let domainMax: SIMD3<Float>
}

final class FlowEffectLUTTextureCache {
    private let lock = NSLock()
    private var cache: [String: FlowEffectLUTTextureBinding] = [:]
    private let maximumEntries = 32

    func bindings(
        for manifest: FlowEffectPackageManifest,
        packageURL: URL,
        device: MTLDevice
    ) throws -> [FlowEffectLUTTextureBinding] {
        let definitions = FlowEffectParameterPacker.flatten(manifest.parameters).filter { $0.type == .lut }
        guard definitions.count <= FlowEffectLUTBinding.maximumResources else {
            throw EffectPackageError.invalidPackage("An effect can bind at most eight 3D LUT resources.")
        }
        let packageRoot = packageURL.standardizedFileURL
        return try definitions.map { definition in
            guard let resourcePath = definition.lutFile,
                  definition.defaultValue?.string == resourcePath else {
                throw EffectPackageError.invalidPackage("LUT parameter \(definition.key) has no valid resource binding.")
            }
            let resourceURL = packageRoot.appendingPathComponent(resourcePath).standardizedFileURL
            guard resourceURL.path.hasPrefix(packageRoot.path + "/") else {
                throw EffectPackageError.invalidPackage("LUT resource path escapes its package directory.")
            }
            let data = try Data(contentsOf: resourceURL)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let key = "\(manifest.id):\(manifest.version):\(resourcePath):\(digest)"

            lock.lock()
            let cached = cache[key]
            lock.unlock()
            if let cached { return cached }

            let lut = try FlowCubeLUT.parse(data: data)
            let binding = FlowEffectLUTTextureBinding(
                texture: try lut.makeTexture(device: device),
                domainMin: lut.domainMin,
                domainMax: lut.domainMax
            )

            lock.lock()
            cache[key] = binding
            if cache.count > maximumEntries, let oldestKey = cache.keys.first {
                cache.removeValue(forKey: oldestKey)
            }
            lock.unlock()
            return binding
        }
    }
}

extension Notification.Name {
    static let flowEffectPackagesDidChange = Notification.Name("FlowEffectPackagesDidChange")
}
