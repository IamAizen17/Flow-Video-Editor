import Combine
import CoreText
import Foundation

struct FontLibraryEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let familyName: String
    let postScriptName: String
    let fileName: String
    let installedAt: Date
}

@MainActor
final class FontLibraryService: ObservableObject {
    @Published private(set) var fonts: [FontLibraryEntry] = []

    private let fileManager = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var rootDirectory: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Flow/Fonts", isDirectory: true)
    }

    private var indexURL: URL {
        rootDirectory.appendingPathComponent("fonts.json")
    }

    func reload() {
        do {
            try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let stored = try Data(contentsOf: indexURL)
            fonts = try decoder.decode([FontLibraryEntry].self, from: stored)
            for font in fonts {
                let url = rootDirectory.appendingPathComponent(font.fileName)
                guard fileManager.fileExists(atPath: url.path) else { continue }
                _ = register(url)
            }
        } catch {
            fonts = []
        }
    }

    func install(from source: URL) throws -> FontLibraryEntry {
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        let fileExtension = source.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(fileExtension) else {
            throw FontLibraryError.unsupportedFormat
        }

        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let destinationName = UUID().uuidString + "." + fileExtension
        let destination = rootDirectory.appendingPathComponent(destinationName)
        try fileManager.copyItem(at: source, to: destination)

        do {
            let descriptor = try fontDescriptor(at: destination)
            let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String ?? source.deletingPathExtension().lastPathComponent
            let postScript = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
                ?? family.replacingOccurrences(of: " ", with: "")
            let entry = FontLibraryEntry(
                id: UUID(),
                familyName: family,
                postScriptName: postScript,
                fileName: destinationName,
                installedAt: Date()
            )
            guard register(destination) else { throw FontLibraryError.registrationFailed }
            fonts.removeAll { $0.postScriptName == entry.postScriptName }
            fonts.append(entry)
            fonts.sort { $0.familyName.localizedCaseInsensitiveCompare($1.familyName) == .orderedAscending }
            try persist()
            return entry
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    private func fontDescriptor(at url: URL) throws -> CTFontDescriptor {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first else {
            throw FontLibraryError.invalidFont
        }
        return descriptor
    }

    private func register(_ url: URL) -> Bool {
        var error: Unmanaged<CFError>?
        let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        return registered || error == nil
    }

    private func persist() throws {
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(fonts).write(to: indexURL, options: .atomic)
    }
}

enum FontLibraryError: LocalizedError {
    case unsupportedFormat
    case invalidFont
    case registrationFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "Import a TrueType (.ttf), OpenType (.otf), or TrueType Collection (.ttc) font."
        case .invalidFont: return "The selected file does not contain a readable font."
        case .registrationFailed: return "iOS could not register this font for the current app session."
        }
    }
}
