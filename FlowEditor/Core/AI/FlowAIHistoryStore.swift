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
    let status: FlowAIActivityStatus
    let message: String?
    let createdAt: Date

    init(toolID: String, toolName: String, sourceName: String, outputURL: URL?, status: FlowAIActivityStatus, message: String? = nil) {
        id = UUID()
        self.toolID = toolID
        self.toolName = toolName
        self.sourceName = sourceName
        outputName = outputURL?.lastPathComponent
        outputRelativePath = outputURL?.lastPathComponent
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

    func delete(_ id: UUID) throws {
        var current = try records()
        current.removeAll { $0.id == id }
        try encoder.encode(current).write(to: historyURL(), options: .atomic)
    }

    private func historyURL() throws -> URL {
        let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = support.appendingPathComponent("Flow/AIHistory", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("activity.json")
    }
}
