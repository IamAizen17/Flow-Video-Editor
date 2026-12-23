import Foundation

struct LayerPresetStore {
    private let fileManager = FileManager.default
    private let rootDirectory: URL

    init(rootDirectory: URL? = nil) {
        self.rootDirectory = rootDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/LayerPresets", isDirectory: true)
    }

    private var fileURL: URL {
        rootDirectory.appendingPathComponent("presets.json")
    }

    func load() throws -> [TimelineLayerPreset] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([TimelineLayerPreset].self, from: data)
            .sorted { $0.createdAt > $1.createdAt }
    }

    func save(_ preset: TimelineLayerPreset) throws {
        var presets = try load()
        presets.removeAll { $0.id == preset.id || $0.name.caseInsensitiveCompare(preset.name) == .orderedSame }
        presets.insert(preset, at: 0)
        try persist(presets)
    }

    func delete(_ id: UUID) throws {
        var presets = try load()
        presets.removeAll { $0.id == id }
        try persist(presets)
    }

    private func persist(_ presets: [TimelineLayerPreset]) throws {
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(presets).write(to: fileURL, options: .atomic)
    }
}
