import Foundation
import XCTest
@testable import FlowEditor

final class MediaImporterFileCoordinationTests: XCTestCase {
    func testReadCoordinatedDataFromAppOwnedFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("project.flowproj")
        let expected = Data("Flow coordinated import".utf8)
        try expected.write(to: source)

        let actual = try MediaImporter.readCoordinatedData(from: source)
        XCTAssertEqual(actual, expected)
    }

    func testReadCoordinatedDataRejectsEmptyFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("empty.flowproj")
        try Data().write(to: source)
        XCTAssertThrowsError(try MediaImporter.readCoordinatedData(from: source))
    }

    func testReadCoordinatedDataRejectsMissingFile() {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try MediaImporter.readCoordinatedData(from: source))
    }
}
