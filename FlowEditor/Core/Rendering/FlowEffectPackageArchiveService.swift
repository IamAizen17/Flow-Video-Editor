import CryptoKit
import Foundation
import Metal
import ZIPFoundation

struct FlowCompiledEffectPackage {
    let manifest: FlowEffectPackageManifest
    let packageURL: URL
    let library: MTLLibrary?
    let functions: [String: MTLFunction]
    let shaderSHA256: String?
}

final class FlowEffectPackageArchiveService {
    static let maximumArchiveBytes: Int64 = 16 * 1_024 * 1_024
    static let maximumExpandedBytes: Int64 = 64 * 1_024 * 1_024
    static let maximumEntries = 128
    static let maximumManifestBytes: Int64 = 256 * 1_024
    static let maximumShaderBytes: Int64 = 64 * 1_024
    static let maximumPreviewBytes: Int64 = 4 * 1_024 * 1_024
    static let reservedBuiltInIdentifierPrefix = "com.flow.builtin."

    static func validateImportedIdentifier(_ identifier: String) throws {
        guard !identifier.hasPrefix(reservedBuiltInIdentifierPrefix) else {
            throw EffectPackageError.invalidPackage(
                "The identifier namespace com.flow.builtin.* is reserved for effects bundled into the app build."
            )
        }
    }

    private let fileManager: FileManager
    private let rootDirectory: URL

    init(rootDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.rootDirectory = rootDirectory ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Application Support/Flow/EffectPackages", isDirectory: true)
    }

    func install(from archiveURL: URL, replacingExisting: Bool = false) throws -> FlowCompiledEffectPackage {
        let hasSecurityScope = archiveURL.startAccessingSecurityScopedResource()
        defer { if hasSecurityScope { archiveURL.stopAccessingSecurityScopedResource() } }
        guard archiveURL.pathExtension.lowercased() == "floweffect" else {
            throw EffectPackageError.invalidPackage("The package archive must use the .floweffect extension.")
        }
        let attributes = try fileManager.attributesOfItem(atPath: archiveURL.path)
        guard (attributes[.type] as? FileAttributeType) == .typeRegular,
              let archiveBytes = (attributes[.size] as? NSNumber)?.int64Value,
              archiveBytes > 0, archiveBytes <= Self.maximumArchiveBytes else {
            throw EffectPackageError.invalidPackage("The package archive is empty, not a regular file, or exceeds the 16 MiB compressed limit.")
        }

        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let stagingURL = rootDirectory.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingURL, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: stagingURL) }

        try extractArchive(archiveURL, to: stagingURL)
        let stagedPackage = try compileDirectory(stagingURL)
        try Self.validateImportedIdentifier(stagedPackage.manifest.id)
        guard !bundledPackageIDs().contains(stagedPackage.manifest.id) else {
            throw EffectPackageError.invalidPackage("The identifier \(stagedPackage.manifest.id) is reserved for a bundled Flow effect.")
        }
        let destination = rootDirectory.appendingPathComponent(stagedPackage.manifest.id + ".floweffect", isDirectory: true)
        let backup = rootDirectory.appendingPathComponent(".backup-\(UUID().uuidString)", isDirectory: true)

        if fileManager.fileExists(atPath: destination.path) && !replacingExisting {
            throw EffectPackageError.packageAlreadyInstalled(stagedPackage.manifest.id)
        }

        var movedExisting = false
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.moveItem(at: destination, to: backup)
            movedExisting = true
        }

        do {
            try fileManager.moveItem(at: stagingURL, to: destination)
            if movedExisting { try? fileManager.removeItem(at: backup) }
        } catch {
            if movedExisting, !fileManager.fileExists(atPath: destination.path) {
                try? fileManager.moveItem(at: backup, to: destination)
            }
            throw EffectPackageError.fileOperation(error.localizedDescription)
        }
        let installed = try compile(at: destination)
        NotificationCenter.default.post(name: .flowEffectPackagesDidChange, object: nil, userInfo: ["source": "import"])
        return installed
    }

    func compile(at packageURL: URL) throws -> FlowCompiledEffectPackage {
        var isDirectory: ObjCBool = false
        guard packageURL.pathExtension.lowercased() == "floweffect",
              fileManager.fileExists(atPath: packageURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw EffectPackageError.invalidPackage("Installed Flow effects must be extracted .floweffect package directories.")
        }
        return try compileDirectory(packageURL)
    }

    func installedPackages() throws -> [FlowCompiledEffectPackage] {
        guard fileManager.fileExists(atPath: rootDirectory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var packages: [FlowCompiledEffectPackage] = []
        var packageIDs = Set<String>()
        for url in urls
            .filter({ $0.pathExtension.lowercased() == "floweffect" })
            .sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            do {
                let package = try compile(at: url)
                guard packageIDs.insert(package.manifest.id).inserted else {
                    throw EffectPackageError.invalidPackage("Duplicate installed package identifier: \(package.manifest.id).")
                }
                packages.append(package)
            } catch {
                NSLog("Flow skipped invalid .floweffect package %@: %@", url.lastPathComponent, error.localizedDescription)
            }
        }
        return packages
    }

    func installBundledPackages(from bundledDirectory: URL? = nil) throws -> [FlowCompiledEffectPackage] {
        guard let sourceDirectory = bundledDirectory
            ?? Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true) else {
            return []
        }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return []
        }

        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let sourceURLs = try fileManager.contentsOfDirectory(
            at: sourceDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        var candidates: [(url: URL, manifest: FlowEffectPackageManifest)] = []
        for url in sourceURLs where url.pathExtension.lowercased() == "floweffect" {
            do {
                let data = try readRegularFile(
                    url.appendingPathComponent("manifest.json"),
                    maximumBytes: Self.maximumManifestBytes
                )
                let manifest = try JSONDecoder().decode(FlowEffectPackageManifest.self, from: data)
                try manifest.validate()
                candidates.append((url, manifest))
            } catch {
                NSLog("Flow skipped invalid bundled package %@: %@", url.lastPathComponent, error.localizedDescription)
            }
        }

        candidates.sort {
            if $0.manifest.packageKind != $1.manifest.packageKind {
                return $0.manifest.packageKind == .effect
            }
            return $0.manifest.id.localizedStandardCompare($1.manifest.id) == .orderedAscending
        }

        var didChange = false
        for candidate in candidates {
            let destination = rootDirectory.appendingPathComponent(
                candidate.manifest.id + ".floweffect",
                isDirectory: true
            )
            if candidate.url.standardizedFileURL == destination.standardizedFileURL {
                continue
            }
            if fileManager.fileExists(atPath: destination.path),
               bundledPackageMatches(
                    sourceURL: candidate.url,
                    installedURL: destination,
                    manifest: candidate.manifest
               ) {
                continue
            }

            let staging = rootDirectory.appendingPathComponent(
                ".bundled-staging-\(UUID().uuidString).floweffect",
                isDirectory: true
            )
            let backup = rootDirectory.appendingPathComponent(
                ".bundled-backup-\(UUID().uuidString).floweffect",
                isDirectory: true
            )

            do {
                try fileManager.copyItem(at: candidate.url, to: staging)
                _ = try compile(at: staging)

                var movedExisting = false
                if fileManager.fileExists(atPath: destination.path) {
                    try fileManager.moveItem(at: destination, to: backup)
                    movedExisting = true
                }

                do {
                    try fileManager.moveItem(at: staging, to: destination)
                    didChange = true
                    if movedExisting {
                        try? fileManager.removeItem(at: backup)
                    }
                } catch {
                    if movedExisting, !fileManager.fileExists(atPath: destination.path) {
                        try? fileManager.moveItem(at: backup, to: destination)
                    }
                    throw error
                }
            } catch {
                try? fileManager.removeItem(at: staging)
                NSLog("Flow could not install bundled package %@: %@", candidate.manifest.id, error.localizedDescription)
            }
        }

        if didChange {
            NotificationCenter.default.post(name: .flowEffectPackagesDidChange, object: nil, userInfo: ["source": "bundled"])
        }
        return try installedPackages()
    }

    private func bundledPackageIDs() -> Set<String> {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true),
              let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return Set(urls.compactMap { url -> String? in
            guard url.pathExtension.lowercased() == "floweffect",
                  let data = try? readRegularFile(
                    url.appendingPathComponent("manifest.json"),
                    maximumBytes: Self.maximumManifestBytes
                  ),
                  let manifest = try? JSONDecoder().decode(FlowEffectPackageManifest.self, from: data) else {
                return nil
            }
            return manifest.id
        })
    }

    private func bundledPackageMatches(
        sourceURL: URL,
        installedURL: URL,
        manifest: FlowEffectPackageManifest
    ) -> Bool {
        var paths = ["manifest.json"]
        if let shaderFile = manifest.shaderFile { paths.append(shaderFile) }
        if let previewFile = manifest.previewFile { paths.append(previewFile) }
        paths.append(contentsOf: FlowEffectParameterPacker.flatten(manifest.parameters).compactMap(\.lutFile))
        for path in Set(paths) {
            let source = sourceURL.appendingPathComponent(path)
            let installed = installedURL.appendingPathComponent(path)
            guard let sourceData = regularFileData(at: source),
                  let installedData = regularFileData(at: installed),
                  sourceData == installedData else {
                return false
            }
        }
        return true
    }

    private func regularFileData(at url: URL) -> Data? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              (attributes[.type] as? FileAttributeType) == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              size >= 0, size <= Self.maximumExpandedBytes else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    func remove(packageID: String) throws {
        guard packageID.range(of: "^[a-z0-9]+(?:[.-][a-z0-9]+)*$", options: .regularExpression) != nil else {
            throw EffectPackageError.invalidPackage("The package identifier is invalid.")
        }
        let destination = rootDirectory.appendingPathComponent(packageID + ".floweffect", isDirectory: true)
        guard fileManager.fileExists(atPath: destination.path) else {
            throw EffectPackageError.packageUnavailable(packageID)
        }
        let installed = try fileManager.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        for lookURL in installed where lookURL.pathExtension.lowercased() == "floweffect" && lookURL != destination {
            guard let data = try? readRegularFile(lookURL.appendingPathComponent("manifest.json"), maximumBytes: Self.maximumManifestBytes),
                  let manifest = try? JSONDecoder().decode(FlowEffectPackageManifest.self, from: data),
                  manifest.packageKind == .look else { continue }
            if manifest.lookTools?.contains(where: { $0.packageID == packageID }) == true {
                throw EffectPackageError.invalidPackage("This effect is referenced by the installed Look \(manifest.name). Remove or edit that Look first.")
            }
        }
        try fileManager.removeItem(at: destination)
        NotificationCenter.default.post(name: .flowEffectPackagesDidChange, object: nil)
    }

    private func extractArchive(_ archiveURL: URL, to destination: URL) throws {
        let archive: Archive
        do {
            archive = try Archive(url: archiveURL, accessMode: .read)
        } catch {
            throw EffectPackageError.invalidPackage("The .floweffect archive is not a readable ZIP file: \(error.localizedDescription)")
        }

        let entries = Array(archive)
        guard !entries.isEmpty, entries.count <= Self.maximumEntries else {
            throw EffectPackageError.invalidPackage("The package must contain between 1 and \(Self.maximumEntries) entries.")
        }

        var paths = Set<String>()
        var expandedBytes: Int64 = 0
        for entry in entries {
            let path = entry.path
            let normalizedPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard Self.isSafeArchivePath(path), paths.insert(normalizedPath).inserted else {
                throw EffectPackageError.invalidPackage("The archive contains a duplicate or unsafe resource path.")
            }
            guard entry.type == .file || entry.type == .directory else {
                throw EffectPackageError.invalidPackage("Symbolic links and special ZIP entries are not allowed.")
            }

            guard let entryBytes = Int64(exactly: entry.uncompressedSize) else {
                throw EffectPackageError.invalidPackage("A ZIP entry declares an unsupported uncompressed size.")
            }
            let (nextTotal, overflow) = expandedBytes.addingReportingOverflow(entryBytes)
            guard !overflow, entryBytes >= 0, nextTotal <= Self.maximumExpandedBytes else {
                throw EffectPackageError.invalidPackage("The expanded package exceeds the 64 MiB safety limit.")
            }
            expandedBytes = nextTotal

            let relativePath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let outputURL = destination.appendingPathComponent(relativePath, isDirectory: entry.type == .directory).standardizedFileURL
            let rootPath = destination.standardizedFileURL.path + "/"
            guard outputURL.path.hasPrefix(rootPath) else {
                throw EffectPackageError.invalidPackage("The archive contains a path outside its package directory.")
            }

            if entry.type == .directory {
                try fileManager.createDirectory(at: outputURL, withIntermediateDirectories: true)
            } else {
                try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                do {
                    _ = try archive.extract(entry, to: outputURL)
                } catch {
                    throw EffectPackageError.invalidPackage("Could not extract \(relativePath): \(error.localizedDescription)")
                }
            }
        }
    }

    private func compileDirectory(_ packageURL: URL) throws -> FlowCompiledEffectPackage {
        let manifestURL = packageURL.appendingPathComponent("manifest.json")
        let manifestData = try readRegularFile(manifestURL, maximumBytes: Self.maximumManifestBytes)
        let manifest: FlowEffectPackageManifest
        do {
            manifest = try JSONDecoder().decode(FlowEffectPackageManifest.self, from: manifestData)
            try manifest.validate()
        } catch let error as EffectPackageError {
            throw error
        } catch {
            throw EffectPackageError.invalidPackage("manifest.json could not be decoded: \(error.localizedDescription)")
        }

        var referencedResources = Set<String>()
        if let previewFile = manifest.previewFile {
            guard Self.isSafeArchivePath(previewFile) else {
                throw EffectPackageError.invalidPackage("The preview path is invalid.")
            }
            referencedResources.insert(previewFile)
        }
        for parameter in Self.flatten(manifest.parameters) {
            if let lutFile = parameter.lutFile { referencedResources.insert(lutFile) }
        }
        for resource in referencedResources {
            let resourceURL = packageURL.appendingPathComponent(resource)
            let limit = resource == manifest.previewFile ? Self.maximumPreviewBytes : Self.maximumExpandedBytes
            let resourceData = try readRegularFile(resourceURL, maximumBytes: limit)
            if FlowEffectParameterPacker.flatten(manifest.parameters).contains(where: {
                $0.type == .lut && $0.lutFile == resource
            }) {
                _ = try FlowCubeLUT.parse(data: resourceData)
            }
        }

        if manifest.packageKind == .look {
            try validateLookDependencies(manifest)
            return FlowCompiledEffectPackage(
                manifest: manifest,
                packageURL: packageURL,
                library: nil,
                functions: [:],
                shaderSHA256: nil
            )
        }
        guard let shaderFile = manifest.shaderFile else {
            throw EffectPackageError.invalidPackage("An effect manifest is missing shader.metal.")
        }
        return try compileEffect(
            manifest: manifest,
            packageURL: packageURL,
            shaderFile: shaderFile
        )
    }

    private func compileEffect(
        manifest: FlowEffectPackageManifest,
        packageURL: URL,
        shaderFile: String
    ) throws -> FlowCompiledEffectPackage {
        let shaderURL = packageURL.appendingPathComponent(shaderFile)
        let shaderData = try readRegularFile(shaderURL, maximumBytes: Self.maximumShaderBytes)
        guard let source = String(data: shaderData, encoding: .utf8), !source.isEmpty else {
            throw EffectPackageError.invalidPackage("shader.metal must be non-empty UTF-8 source.")
        }
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw EffectPackageError.missingMetalDevice
        }

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: source, options: nil)
        } catch {
            throw EffectPackageError.compilationFailed(error.localizedDescription)
        }

        var functions: [String: MTLFunction] = [:]
        for pass in manifest.passes {
            guard let function = library.makeFunction(name: pass.entryPoint),
                  function.functionType == .kernel else {
                throw EffectPackageError.invalidPackage("Render pass \(pass.id) does not resolve to a Metal kernel named \(pass.entryPoint).")
            }
            functions[pass.id] = function
        }

        let digest = SHA256.hash(data: shaderData).map { String(format: "%02x", $0) }.joined()
        return FlowCompiledEffectPackage(
            manifest: manifest,
            packageURL: packageURL,
            library: library,
            functions: functions,
            shaderSHA256: digest
        )
    }

    private func validateLookDependencies(_ manifest: FlowEffectPackageManifest) throws {
        for tool in manifest.lookTools ?? [] {
            let dependencyURL = rootDirectory.appendingPathComponent(tool.packageID + ".floweffect", isDirectory: true)
            let data = try readRegularFile(dependencyURL.appendingPathComponent("manifest.json"), maximumBytes: Self.maximumManifestBytes)
            let dependency = try JSONDecoder().decode(FlowEffectPackageManifest.self, from: data)
            try dependency.validate()
            guard dependency.packageKind == .effect else {
                throw EffectPackageError.packageUnavailable(tool.packageID)
            }
            let definitions = Dictionary(uniqueKeysWithValues: Self.flatten(dependency.parameters).map { ($0.key, $0) })
            guard Set(tool.parameters.keys).isSubset(of: Set(definitions.keys)) else {
                throw EffectPackageError.invalidPackage("Look tool \(tool.id) overrides an undeclared effect parameter.")
            }
            for (key, value) in tool.parameters {
                guard let definition = definitions[key], value.validated(for: definition.type) else {
                    throw EffectPackageError.invalidPackage("Look tool \(tool.id) contains an invalid value for parameter \(key).")
                }
            }
        }
    }

    private func readRegularFile(_ url: URL, maximumBytes: Int64) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let fileSize = values.fileSize, fileSize > 0, Int64(fileSize) <= maximumBytes else {
            throw EffectPackageError.invalidPackage("Required package resource is missing, unsafe, empty, or too large: \(url.lastPathComponent).")
        }
        return try Data(contentsOf: url, options: [.mappedIfSafe])
    }

    private static func flatten(_ parameters: [FlowEffectParameterDefinition]) -> [FlowEffectParameterDefinition] {
        parameters.flatMap { parameter in
            [parameter] + flatten(parameter.children ?? [])
        }
    }

    private static func isSafeArchivePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
              !path.contains("\0"), path.utf8.count <= 240 else { return false }
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return false }
        return trimmed.split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
