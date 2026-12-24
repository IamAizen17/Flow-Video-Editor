import Foundation

enum FlowAIActivityStatus: String, Codable {
    case completed
    case failed
    case cancelled
}

struct FlowAIActivityRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let toolID: String
    let toolName: String
    let sourceName: String
    let outputName: String?
    let outputRelativePath: String?
    let sourceRelativePath: String?
    let secondarySourceRelativePath: String?
    let status: FlowAIActivityStatus
    let message: String?
    let createdAt: Date

    init(toolID: String, toolName: String, sourceName: String, outputURL: URL?, status: FlowAIActivityStatus, message: String? = nil, sourceURL: URL? = nil, secondarySourceURL: URL? = nil) {
        id = UUID()
        self.toolID = toolID
        self.toolName = toolName
        self.sourceName = sourceName
        outputName = outputURL?.lastPathComponent
        outputRelativePath = outputURL?.lastPathComponent
        sourceRelativePath = sourceURL?.lastPathComponent
        secondarySourceRelativePath = secondarySourceURL?.lastPathComponent
        self.status = status
        self.message = message
        createdAt = Date()
    }
}

actor FlowAIHistoryStore {
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    func records() throws -> [FlowAIActivityRecord] {
        let url = try historyURL()
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        return try decoder.decode([FlowAIActivityRecord].self, from: Data(contentsOf: url))
    }

    func append(_ record: FlowAIActivityRecord) throws {
        var current = try records()
        current.insert(record, at: 0)
        current = Array(current.prefix(100))
        try encoder.encode(current).write(to: historyURL(), options: .atomic)
    }

    func delete(_ id: UUID, removingOutput: Bool = true) throws {
        var current = try records()
        if let record = current.first(where: { $0.id == id }), removingOutput {
            try removeManagedFile(record.outputRelativePath)
            let remainingSources = Set(current.filter { $0.id != id }.flatMap { [$0.sourceRelativePath, $0.secondarySourceRelativePath].compactMap { $0 } })
            if let source = record.sourceRelativePath, !remainingSources.contains(source) {
                try removeManagedFile(source)
            }
            if let secondary = record.secondarySourceRelativePath, !remainingSources.contains(secondary) {
                try removeManagedFile(secondary)
            }
        }
        current.removeAll { $0.id == id }
        try encoder.encode(current).write(to: historyURL(), options: .atomic)
    }

    func deleteAll(removingOutputs: Bool = true) throws {
        let current = try records()
        if removingOutputs {
            for record in current {
                try removeManagedFile(record.outputRelativePath)
                try removeManagedFile(record.sourceRelativePath)
                try removeManagedFile(record.secondarySourceRelativePath)
            }
        }
        try encoder.encode([FlowAIActivityRecord]()).write(to: historyURL(), options: .atomic)
    }

    func sourceURL(for record: FlowAIActivityRecord) throws -> URL? {
        guard let name = record.sourceRelativePath else { return nil }
        return try managedURL(for: name)
    }

    func secondarySourceURL(for record: FlowAIActivityRecord) throws -> URL? {
        guard let name = record.secondarySourceRelativePath else { return nil }
        return try managedURL(for: name)
    }

    func cleanupOrphanedOutputs(keeping recordIDs: Set<UUID>) throws -> Int {
        let current = try records()
        let selected = current.filter { recordIDs.contains($0.id) }
        let retainedOutputs = Set(selected.compactMap(\.outputRelativePath))
        let retainedSources = Set(selected.flatMap { [$0.sourceRelativePath, $0.secondarySourceRelativePath].compactMap { $0 } })
        let directory = try FlowAIExportService.outputDirectory()
        let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var removed = 0
        for file in files {
            let name = file.lastPathComponent
            let isSource = name.hasPrefix("source-")
            let isRetained = isSource ? retainedSources.contains(name) : retainedOutputs.contains(name)
            if !isRetained {
                try removeManagedFile(name)
                removed += 1
            }
        }
        return removed
    }

    private func removeManagedFile(_ name: String?) throws {
        guard let name else { return }
        let url = try managedURL(for: name)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    private func managedURL(for name: String) throws -> URL {
        guard !name.isEmpty, URL(fileURLWithPath: name).lastPathComponent == name else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let root = try FlowAIExportService.outputDirectory().standardizedFileURL
        let candidate = root.appendingPathComponent(name).standardizedFileURL
        guard candidate.deletingLastPathComponent() == root else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return candidate
    }

    private func historyURL() throws -> URL {
        let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = support.appendingPathComponent("Flow/AIHistory", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("activity.json")
    }
}
