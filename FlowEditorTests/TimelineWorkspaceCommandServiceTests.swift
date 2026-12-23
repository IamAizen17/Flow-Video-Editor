import XCTest
@testable import FlowEditor

final class TimelineWorkspaceCommandServiceTests: XCTestCase {
    func testMoveAndTrimCommandsUpdateLayerBoundsAndRootClipMirror() throws {
        var project = EditorProject.make(name: "Timeline commands")
        let media = MediaAsset(originalName: "Video", relativePath: "Media/video.mov", kind: .video)
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 12,
            sourceStartFrame: 20,
            durationFrames: 20,
            sourceDurationFrames: 100
        )
        let layer = TimelineLayer(
            name: "Video",
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            startFrame: clip.startFrame,
            durationFrames: clip.durationFrames
        )
        project.media = [media]
        project.clips = [clip]
        project.compositions[0].layers = [layer]

        XCTAssertTrue(TimelineWorkspaceCommandService.trimClip(
            project: &project,
            compositionID: project.rootCompositionID,
            id: clip.id,
            edge: .leading,
            to: 8
        ))
        let trimmed = try XCTUnwrap(project.compositions[0].layers[0].clips.first)
        XCTAssertEqual(trimmed.startFrame, 8)
        XCTAssertEqual(trimmed.sourceStartFrame, 16)
        XCTAssertEqual(project.clips.first, trimmed)
        XCTAssertEqual(project.compositions[0].layers[0].startFrame, 8)

        XCTAssertTrue(TimelineWorkspaceCommandService.moveClip(
            project: &project,
            compositionID: project.rootCompositionID,
            id: clip.id,
            to: -20
        ))
        let moved = try XCTUnwrap(project.compositions[0].layers[0].clips.first)
        XCTAssertEqual(moved.startFrame, 0)
        XCTAssertEqual(project.clips.first, moved)
        XCTAssertEqual(project.compositions[0].layers[0].startFrame, 0)
    }

    func testLockedLayersRejectTrimMoveAndReorderCommands() {
        var project = EditorProject.make(name: "Locked timeline commands")
        let firstMedia = MediaAsset(originalName: "Locked", relativePath: "Media/locked.mov", kind: .video)
        let secondMedia = MediaAsset(originalName: "Other", relativePath: "Media/other.mov", kind: .video)
        let firstClip = TimelineClip(mediaID: firstMedia.id, trackIndex: 0, startFrame: 0, durationFrames: 30, sourceDurationFrames: 90)
        let secondClip = TimelineClip(mediaID: secondMedia.id, trackIndex: 1, startFrame: 0, durationFrames: 30, sourceDurationFrames: 90)
        let locked = TimelineLayer(
            name: "Locked",
            trackIndex: 0,
            source: .media,
            sourceMediaID: firstMedia.id,
            clips: [firstClip],
            startFrame: 0,
            durationFrames: 30,
            isLocked: true
        )
        let other = TimelineLayer(
            name: "Other",
            trackIndex: 1,
            source: .media,
            sourceMediaID: secondMedia.id,
            clips: [secondClip],
            startFrame: 0,
            durationFrames: 30
        )
        project.media = [firstMedia, secondMedia]
        project.clips = [firstClip, secondClip]
        project.compositions[0].layers = [locked, other]
        let original = project

        XCTAssertFalse(TimelineWorkspaceCommandService.trimClip(
            project: &project,
            compositionID: project.rootCompositionID,
            id: firstClip.id,
            edge: .trailing,
            to: 12
        ))
        XCTAssertFalse(TimelineWorkspaceCommandService.moveClip(
            project: &project,
            compositionID: project.rootCompositionID,
            id: firstClip.id,
            to: 60
        ))
        XCTAssertFalse(TimelineWorkspaceCommandService.reorderLayer(
            project: &project,
            compositionID: project.rootCompositionID,
            sourceID: firstMedia.id,
            before: secondMedia.id
        ))
        XCTAssertFalse(TimelineWorkspaceCommandService.applyClipOperation(
            project: &project,
            assetIDs: [firstMedia.id],
            compositionID: project.rootCompositionID,
            operation: { $0.map { TimelineEngine.move($0, by: 30) } }
        ))
        XCTAssertEqual(project, original)
    }

    func testTrackReorderRejectsCrossMediaTypeMoves() {
        var project = EditorProject.make(name: "Track type ordering")
        let visual = MediaAsset(originalName: "Visual", relativePath: "Media/visual.mov", kind: .video)
        let audio = MediaAsset(originalName: "Audio", relativePath: "Media/audio.m4a", kind: .audio)
        let visualLayer = TimelineLayer(name: "Visual", trackIndex: 0, source: .media, sourceMediaID: visual.id)
        let audioLayer = TimelineLayer(name: "Audio", trackIndex: 1, source: .media, sourceMediaID: audio.id)
        project.media = [visual, audio]
        project.compositions[0].layers = [visualLayer, audioLayer]

        XCTAssertFalse(TimelineWorkspaceCommandService.reorderLayer(
            project: &project,
            compositionID: project.rootCompositionID,
            sourceID: visual.id,
            before: audio.id
        ))
    }
    func testDuplicateLayerCreatesIndependentMediaAndTimelineClip() throws {
        var project = EditorProject.make(name: "Duplicate command")
        let media = MediaAsset(originalName: "Original", relativePath: "Media/original.mov", kind: .video)
        let clip = TimelineClip(
            mediaID: media.id,
            trackIndex: 0,
            startFrame: 12,
            sourceStartFrame: 4,
            durationFrames: 20,
            sourceDurationFrames: 100
        )
        let layer = TimelineLayer(
            name: "Original",
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            startFrame: 12,
            durationFrames: 20
        )
        project.media = [media]
        project.clips = [clip]
        project.compositions[0].layers = [layer]

        let duplicatedIDs = TimelineWorkspaceCommandService.duplicateLayers(
            project: &project,
            assets: [media],
            compositionID: project.rootCompositionID
        )

        let duplicatedID = try XCTUnwrap(duplicatedIDs.first)
        XCTAssertEqual(project.media.count, 2)
        XCTAssertNotEqual(duplicatedID, media.id)
        let duplicateLayer = try XCTUnwrap(project.compositions[0].layers.first { $0.sourceMediaID == duplicatedID })
        let duplicateClip = try XCTUnwrap(duplicateLayer.clips.first)
        XCTAssertEqual(duplicateLayer.startFrame, 42)
        XCTAssertEqual(duplicateClip.startFrame, 42)
        XCTAssertEqual(duplicateClip.sourceStartFrame, clip.sourceStartFrame)
        XCTAssertNotEqual(duplicateClip.id, clip.id)
        XCTAssertEqual(duplicateClip.mediaID, duplicatedID)
        XCTAssertEqual(project.clips.count, 2)
        XCTAssertTrue(project.clips.contains(duplicateClip))
    }

    func testUpdateLayerCommandMutatesLayerAndInvalidatesCompositionRevision() {
        var project = EditorProject.make(name: "Layer update command")
        let media = MediaAsset(originalName: "Video", relativePath: "Media/video.mov", kind: .video)
        let layer = TimelineLayer(name: "Video", trackIndex: 0, source: .media, sourceMediaID: media.id)
        project.media = [media]
        project.compositions[0].layers = [layer]
        let originalRevision = project.compositions[0].revision

        XCTAssertTrue(TimelineWorkspaceCommandService.updateLayer(
            project: &project,
            compositionID: project.rootCompositionID,
            layerID: media.id,
            mutation: { $0.isVisible = false }
        ))
        XCTAssertFalse(project.compositions[0].layers[0].isVisible)
        XCTAssertGreaterThan(project.compositions[0].revision, originalRevision)
    }

    func testBatchClipCommandUpdatesLayerBoundsAndRootMirror() throws {
        var project = EditorProject.make(name: "Batch clip command")
        let media = MediaAsset(originalName: "Video", relativePath: "Media/video.mov", kind: .video)
        let clip = TimelineClip(mediaID: media.id, trackIndex: 0, startFrame: 10, durationFrames: 20, sourceDurationFrames: 90)
        let layer = TimelineLayer(
            name: "Video",
            trackIndex: 0,
            source: .media,
            sourceMediaID: media.id,
            clips: [clip],
            startFrame: 10,
            durationFrames: 20
        )
        project.media = [media]
        project.clips = [clip]
        project.compositions[0].layers = [layer]

        XCTAssertTrue(TimelineWorkspaceCommandService.applyClipOperation(
            project: &project,
            assetIDs: [media.id],
            compositionID: project.rootCompositionID,
            operation: { clips in
                clips.map { TimelineEngine.move($0, by: 15) }
            }
        ))
        let moved = try XCTUnwrap(project.compositions[0].layers[0].clips.first)
        XCTAssertEqual(moved.startFrame, 25)
        XCTAssertEqual(project.compositions[0].layers[0].startFrame, 25)
        XCTAssertEqual(project.clips.first, moved)
    }

}
