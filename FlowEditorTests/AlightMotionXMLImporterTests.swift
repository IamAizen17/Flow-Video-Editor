import Foundation
import XCTest
@testable import FlowEditor

final class AlightMotionXMLImporterTests: XCTestCase {
    private let fixture = """
    <?xml version="1.0" encoding="UTF-8"?>
    <scene title="AM Import Fixture" width="1000" height="500" totalTime="3000" fps="30"
           bgcolor="#ff101820" am="com.alightcreative.motion/5.0.260.1002351">
      <media uri="am:clip.mp4" filename="clip.mp4" title="clip.mp4" type="video/mp4" width="1920" height="1080"/>
      <bookmark t="1500"/>
      <shape id="video-layer" label="Footage" startTime="1000" endTime="2000" fillType="media"
             fillVideo="am:clip.mp4" inTime="500" outTime="1500">
        <transform>
          <location value="600,300,0"><kf t="0.5" v="700,350,0"/></location>
          <scale value="2,1.5"><kf t="0.5" v="3,2"/></scale>
          <opacity value="0.75"><kf t="0.5" v="1.0" e="cubicBezier 0.2 0.1 0.8 0.9"/><kf t="1.5" v="0.5"/></opacity>
          <rotation value="15"/>
        </transform>
        <effect id="com.alightcreative.effects.brightcont2">
          <property name="brightness" type="float" value="0.2"/>
          <property name="contrast" type="float" value="1.2"/>
        </effect>
      </shape>
      <shape id="shape-layer" label="Rectangle" startTime="0" endTime="3000" fillType="color" s=".rect">
        <fillColor value="#ffff0000"/>
        <property name="size" type="vec2" value="300,200"/>
        <transform><location value="500,250,0"/></transform>
      </shape>
      <text id="text-layer" label="Title" startTime="0" endTime="1000" size="64" font="googlefonts?name=Roboto&amp;weight=700" align="center">
        <content>Hello Flow</content>
      </text>
      <audio id="audio-layer" label="Music" startTime="0" endTime="3000" src="am:clip.mp4" inTime="0"/>
      <nullobj id="null-layer" label="Null 1" startTime="0" endTime="3000"/>
      <embedScene id="precomp-layer" label="Nested Group" startTime="500" endTime="1500" outTime="1000">
        <scene title="Nested" width="500" height="500" totalTime="1000" fps="30"
               am="com.alightcreative.motion/5.0.260.1002351">
          <shape id="nested-shape" label="Nested Shape" startTime="0" endTime="1000" fillType="color" s=".rect">
            <fillColor value="#ff00ff00"/>
          </shape>
        </scene>
      </embedScene>
    </scene>
    """

    func testImportsEditableLayersAndReplaceableMediaReferences() throws {
        let result = try AlightMotionXMLImporter.parse(data: Data(fixture.utf8), fileName: "fixture.xml")
        let project = result.project
        XCTAssertEqual(project.name, "AM Import Fixture")
        XCTAssertEqual(project.width, 1000)
        XCTAssertEqual(project.height, 500)
        XCTAssertEqual(project.frameRate, 30)
        XCTAssertEqual(project.duration, 3, accuracy: 0.001)
        XCTAssertEqual(project.markers.first?.frame, 45)
        XCTAssertEqual(project.compositions.count, 2)

        let root = try XCTUnwrap(project.compositions.first(where: { $0.id == project.rootCompositionID }))
        let video = try XCTUnwrap(root.layers.first(where: { $0.name == "Footage" }))
        XCTAssertEqual(video.source, .media)
        XCTAssertEqual(video.startFrame, 30)
        XCTAssertEqual(video.durationFrames, 30)
        XCTAssertEqual(video.transform.positionX, 100, accuracy: 0.001)
        XCTAssertEqual(video.transform.positionY, -50, accuracy: 0.001)
        XCTAssertEqual(video.transform.scaleX, 200, accuracy: 0.001)
        XCTAssertEqual(video.transform.opacity, 75, accuracy: 0.001)
        XCTAssertEqual(video.keyframes.filter { $0.property == "opacity" }.map(\.frame), [15, 45])
        let positionKeyframe = try XCTUnwrap(video.keyframes.first(where: { $0.property == "position" }))
        XCTAssertEqual(positionKeyframe.values, [200, -100])
        let scaleKeyframe = try XCTUnwrap(video.keyframes.first(where: { $0.property == "scale" }))
        XCTAssertEqual(scaleKeyframe.values, [300, 200])
        XCTAssertNotNil(video.sourceMediaID)
        XCTAssertEqual(video.clips.first?.sourceStartFrame, 15)

        let asset = try XCTUnwrap(project.media.first)
        XCTAssertEqual(asset.originalName, "clip.mp4")
        XCTAssertEqual(asset.relativePath, "")
        XCTAssertEqual(video.sourceMediaID, asset.id)

        XCTAssertEqual(root.layers.first(where: { $0.name == "Rectangle" })?.source, .shape)
        XCTAssertEqual(root.layers.first(where: { $0.name == "Title" })?.text, "Hello Flow")
        XCTAssertEqual(root.layers.first(where: { $0.name == "Music" })?.source, .media)
        XCTAssertEqual(root.layers.first(where: { $0.name == "Null 1" })?.source, .null)
        let nestedReference = try XCTUnwrap(root.layers.first(where: { $0.name == "Nested Group" }))
        XCTAssertEqual(nestedReference.source, .precomposition)
        XCTAssertNotNil(project.compositions.first(where: { $0.id == nestedReference.precompositionID }))
        XCTAssertEqual(result.missingMediaCount, 1)
        XCTAssertTrue(result.warnings.contains(where: { $0.contains("linearized") }))
    }

    func testUnsupportedEffectsAreReportedInsteadOfSilentlyMapped() throws {
        let xml = fixture.replacingOccurrences(of: "</shape>\n      <shape id=\"shape-layer\"", with:
            "<effect id=\"com.alightcreative.effects.notSupported\"/></shape>\n      <shape id=\"shape-layer\"")
        let result = try AlightMotionXMLImporter.parse(data: Data(xml.utf8))
        XCTAssertGreaterThan(result.unsupportedEffectCount, 0)
        XCTAssertTrue(result.warnings.contains(where: { $0.contains("notSupported") }))
    }


    @MainActor
    func testImportedMissingMediaCanBeRelinkedWithoutChangingLayerIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlowAMRelink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = ProjectRepository(rootDirectory: root)
        let store = ProjectStore(repository: repository)
        var project = EditorProject.make(name: "Relink fixture")
        let placeholder = MediaAsset(originalName: "footage.mov", relativePath: "", kind: .video)
        project.media = [placeholder]
        let layer = TimelineLayer(name: "Footage", trackIndex: 0, source: .media, sourceMediaID: placeholder.id, durationFrames: 30)
        project.compositions[0].layers = [layer]
        try repository.save(project)
        store.refresh()

        let source = root.appendingPathComponent("footage.mov")
        try Data("test movie payload".utf8).write(to: source)
        let message = await store.relinkMissingMedia(from: [source], in: project)

        XCTAssertNotNil(message)
        let saved = try XCTUnwrap(store.projects.first(where: { $0.id == project.id }))
        XCTAssertEqual(saved.media.first?.id, placeholder.id)
        XCTAssertFalse(saved.media.first?.relativePath.isEmpty ?? true)
        XCTAssertEqual(saved.compositions[0].layers.first?.sourceMediaID, placeholder.id)
    }

    func testRejectsNonAlightMotionXMLAndMalformedXML() {
        XCTAssertThrowsError(try AlightMotionXMLImporter.parse(data: Data("<scene/>".utf8)))
        XCTAssertThrowsError(try AlightMotionXMLImporter.parse(data: Data("<scene".utf8)))
    }

    func testRejectsUnrelatedXMLDocument() {
        let xml = "<project><scene am=\"com.alightcreative.motion/5.0\"/></project>"
        XCTAssertThrowsError(try AlightMotionXMLImporter.parse(data: Data(xml.utf8)))
    }
}
