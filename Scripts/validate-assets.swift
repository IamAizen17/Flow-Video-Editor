#!/usr/bin/env swift
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let manager = FileManager.default
var checked = 0

func fail(_ message: String) -> Never {
    fputs("VALIDATION FAILED: \(message)\n", stderr)
    exit(1)
}

func files(at url: URL, matching extensionName: String) -> [URL] {
    guard let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
        return []
    }
    return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == extensionName }
}

func validateJSON(_ url: URL) {
    do {
        _ = try JSONSerialization.jsonObject(with: Data(contentsOf: url), options: [.fragmentsAllowed])
        checked += 1
    } catch {
        fail("\(url.path): invalid JSON: \(error)")
    }
}

let swiftRoots = ["FlowEditor", "FlowEditorTests", "FlowEditorUITests", "Scripts"].map {
    root.appendingPathComponent($0, isDirectory: true)
}
let swiftSources = swiftRoots.flatMap { files(at: $0, matching: "swift") }
guard !swiftSources.isEmpty else {
    fail("No Swift source files were found")
}
for source in swiftSources {
    let process = Process()
    let errors = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
    process.arguments = ["-frontend", "-parse", source.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = errors
    do {
        try process.run()
        let diagnostic = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            fail("Swift syntax error in \(source.path):\n\(diagnostic)")
        }
    } catch {
        fail("Could not run Swift parser for \(source.path): \(error)")
    }
    checked += 1
}

let assetCatalogs = files(at: root.appendingPathComponent("FlowEditor"), matching: "xcassets")
    .filter { $0.lastPathComponent.hasSuffix(".xcassets") }

for catalog in assetCatalogs {
    guard let enumerator = manager.enumerator(at: catalog, includingPropertiesForKeys: nil) else { continue }
    for case let manifest as URL in enumerator where manifest.lastPathComponent == "Contents.json" {
        validateJSON(manifest)
        do {
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any]
            let images = object?["images"] as? [[String: Any]] ?? []
            for image in images {
                guard let filename = image["filename"] as? String else { continue }
                let imageURL = manifest.deletingLastPathComponent().appendingPathComponent(filename)
                guard manager.fileExists(atPath: imageURL.path) else {
                    fail("\(manifest.path): missing asset \(filename)")
                }
            }
        } catch {
            fail("\(manifest.path): could not inspect asset manifest: \(error)")
        }
    }
}

let appIcon = root.appendingPathComponent("FlowEditor/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
guard let iconData = try? Data(contentsOf: appIcon), iconData.count >= 24 else {
    fail("AppIcon.png is missing or unreadable")
}
let signature = [UInt8](iconData.prefix(8))
guard signature == [137, 80, 78, 71, 13, 10, 26, 10] else {
    fail("AppIcon.png is not a PNG")
}
func pngDimension(_ offset: Int) -> UInt32 {
    iconData[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
}
guard pngDimension(16) == 1024, pngDimension(20) == 1024 else {
    fail("AppIcon.png must be exactly 1024x1024 pixels")
}
checked += 1

let effectsRoot = root.appendingPathComponent("FlowEffects", isDirectory: true)
let effectManifests = files(at: effectsRoot, matching: "json").filter { $0.lastPathComponent == "manifest.json" }
guard !effectManifests.isEmpty else {
    fail("No FlowEffects manifest.json files were found")
}
for manifest in effectManifests {
    validateJSON(manifest)
}

print("Swift validation passed: \(swiftSources.count) Swift files parsed, \(checked - swiftSources.count - 1) JSON manifests and asset references checked; AppIcon is a valid 1024x1024 PNG; \(effectManifests.count) effect packages inspected.")
