import Compression
import CryptoKit
import Foundation

enum ProjectPackageError: LocalizedError, Equatable {
    case invalidFile
    case unsupportedVersion
    case invalidMediaPath
    case missingMedia
    case packageTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "This is not a valid Flow project file or its encoded data is damaged."
        case .unsupportedVersion: return "This Flow project file uses an unsupported format version."
        case .invalidMediaPath: return "The project contains an unsafe media path."
        case .missingMedia: return "The package is missing one or more media files."
        case .packageTooLarge: return "The project package exceeds the supported size limit."
        }
    }
}

struct ProjectPackageMedia: Codable {
    let relativePath: String
    private let inlineData: Data?
    private let sourceURL: URL?

    init(relativePath: String, data: Data) {
        self.relativePath = relativePath
        inlineData = data
        sourceURL = nil
    }

    init(relativePath: String, sourceURL: URL) {
        self.relativePath = relativePath
        inlineData = nil
        self.sourceURL = sourceURL
    }

    func loadData() throws -> Data {
        if let inlineData { return inlineData }
        guard let sourceURL else { throw ProjectPackageError.invalidFile }
        return try Data(contentsOf: sourceURL, options: .mappedIfSafe)
    }

    private enum CodingKeys: String, CodingKey {
        case relativePath, data
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        relativePath = try values.decode(String.self, forKey: .relativePath)
        inlineData = try values.decode(Data.self, forKey: .data)
        sourceURL = nil
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(relativePath, forKey: .relativePath)
        try values.encode(loadData(), forKey: .data)
    }
}

struct DecodedProjectPackage {
    let project: EditorProject
    let mediaFiles: [ProjectPackageMedia]
}

enum ProjectPackageService {
    private static let magic = Data("FLOWPROJ".utf8)
    private static let currentVersion: UInt8 = 1
    private static let checksumLength = 32
    private static let headerLength = magic.count + 1 + 8 + checksumLength
    private static let maximumPackageSize = 1_500 * 1_024 * 1_024

    static func encode(
        project: EditorProject,
        includeMedia: Bool,
        mediaFiles: [ProjectPackageMedia]
    ) throws -> Data {
        let payload = try makePayload(project: project, includeMedia: includeMedia, mediaFiles: mediaFiles)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let uncompressed = try encoder.encode(payload)
        guard uncompressed.count <= maximumPackageSize else { throw ProjectPackageError.packageTooLarge }

        let compressed = try compress(uncompressed)
        let checksum = Data(SHA256.hash(data: compressed))
        var header = magic
        header.append(currentVersion)
        var originalLength = UInt64(uncompressed.count).bigEndian
        withUnsafeBytes(of: &originalLength) { header.append(contentsOf: $0) }
        header.append(checksum)
        header.append(compressed.base64EncodedData())

        guard header.count <= maximumPackageSize else { throw ProjectPackageError.packageTooLarge }
        return header
    }

    static func decode(_ data: Data) throws -> DecodedProjectPackage {
        guard data.count >= magic.count + 1,
              data.count <= maximumPackageSize,
              data.prefix(magic.count) == magic else {
            throw ProjectPackageError.invalidFile
        }

        guard data[magic.count] == currentVersion else { throw ProjectPackageError.unsupportedVersion }
        return try decodeEncoded(data)
    }

    private static func makePayload(
        project: EditorProject,
        includeMedia: Bool,
        mediaFiles: [ProjectPackageMedia]
    ) throws -> PackagePayload {
        var packagedProject = project
        for index in packagedProject.media.indices { packagedProject.media[index].previewProxyPath = nil }
        let packagedMedia: [ProjectPackageMedia]

        if includeMedia {
            var available = Set<String>()
            for item in mediaFiles {
                guard isSafeMediaPath(item.relativePath), available.insert(item.relativePath).inserted else {
                    throw ProjectPackageError.invalidMediaPath
                }
            }
            for asset in packagedProject.media where !asset.relativePath.isEmpty && !available.contains(asset.relativePath) {
                throw ProjectPackageError.missingMedia
            }
            packagedMedia = mediaFiles
        } else {
            for index in packagedProject.media.indices {
                packagedProject.media[index].relativePath = ""
                packagedProject.media[index].previewProxyPath = nil
            }
            packagedMedia = []
        }
        return PackagePayload(schemaVersion: 1, project: packagedProject, mediaFiles: packagedMedia)
    }

    private static func decodeEncoded(_ data: Data) throws -> DecodedProjectPackage {
        guard data.count > headerLength else { throw ProjectPackageError.invalidFile }
        let originalLength = data[magic.count + 1..<(magic.count + 9)].reduce(UInt64(0)) {
            ($0 << 8) | UInt64($1)
        }
        guard originalLength > 0, originalLength <= UInt64(maximumPackageSize) else {
            throw ProjectPackageError.packageTooLarge
        }

        let checksumStart = magic.count + 9
        let checksumEnd = checksumStart + checksumLength
        let expectedChecksum = data.subdata(in: checksumStart..<checksumEnd)
        let encodedPayload = data.subdata(in: checksumEnd..<data.count)
        guard let compressed = Data(base64Encoded: encodedPayload, options: []),
              Data(SHA256.hash(data: compressed)) == expectedChecksum else {
            throw ProjectPackageError.invalidFile
        }

        let uncompressed = try decompress(compressed, expectedSize: Int(originalLength))
        let decoder = PropertyListDecoder()
        let payload: PackagePayload
        do {
            payload = try decoder.decode(PackagePayload.self, from: uncompressed)
        } catch {
            throw ProjectPackageError.invalidFile
        }
        return try validatePayload(payload)
    }

    private static func validatePayload(_ payload: PackagePayload) throws -> DecodedProjectPackage {
        guard payload.schemaVersion == 1 else { throw ProjectPackageError.unsupportedVersion }
        var seenPaths = Set<String>()
        for item in payload.mediaFiles {
            guard isSafeMediaPath(item.relativePath), seenPaths.insert(item.relativePath).inserted else {
                throw ProjectPackageError.invalidMediaPath
            }
        }
        let packagedPaths = Set(seenPaths)
        guard payload.project.media.allSatisfy({ asset in
            asset.relativePath.isEmpty || packagedPaths.contains(asset.relativePath)
        }) else {
            throw ProjectPackageError.missingMedia
        }
        var importedProject = payload.project
        for index in importedProject.media.indices { importedProject.media[index].previewProxyPath = nil }
        return DecodedProjectPackage(project: importedProject, mediaFiles: payload.mediaFiles)
    }

    private static func compress(_ data: Data) throws -> Data {
        let (expandedCapacity, overflow) = data.count.addingReportingOverflow(max(data.count / 8, 65_536))
        guard !overflow, expandedCapacity <= maximumPackageSize else {
            throw ProjectPackageError.packageTooLarge
        }
        var destination = [UInt8](repeating: 0, count: expandedCapacity)
        let encodedCount = destination.withUnsafeMutableBufferPointer { destinationBuffer in
            data.withUnsafeBytes { sourceBuffer in
                compression_encode_buffer(
                    destinationBuffer.baseAddress!,
                    destinationBuffer.count,
                    sourceBuffer.bindMemory(to: UInt8.self).baseAddress!,
                    sourceBuffer.count,
                    nil,
                    COMPRESSION_LZFSE
                )
            }
        }
        guard encodedCount > 0 else { throw ProjectPackageError.invalidFile }
        return Data(destination.prefix(encodedCount))
    }

    private static func decompress(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0, expectedSize <= maximumPackageSize else {
            throw ProjectPackageError.packageTooLarge
        }
        var destination = [UInt8](repeating: 0, count: expectedSize)
        let decodedCount = destination.withUnsafeMutableBufferPointer { destinationBuffer in
            data.withUnsafeBytes { sourceBuffer in
                compression_decode_buffer(
                    destinationBuffer.baseAddress!,
                    destinationBuffer.count,
                    sourceBuffer.bindMemory(to: UInt8.self).baseAddress!,
                    sourceBuffer.count,
                    nil,
                    COMPRESSION_LZFSE
                )
            }
        }
        guard decodedCount == expectedSize else { throw ProjectPackageError.invalidFile }
        return Data(destination)
    }

    private static func isSafeMediaPath(_ path: String) -> Bool {
        guard path.hasPrefix("Media/"), !path.contains("\\"), !path.contains("\0") else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return components.count >= 2 && components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

private struct PackagePayload: Codable {
    let schemaVersion: Int
    let project: EditorProject
    let mediaFiles: [ProjectPackageMedia]
}
