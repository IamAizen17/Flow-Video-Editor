import XCTest
@testable import FlowEditor

@MainActor
final class PreviewWorkSchedulerTests: XCTestCase {
    func testCompositionDiffInvalidatesOnlyChangedLayerIntervals() throws {
        let compositionID = UUID()
        let layerID = UUID()
        let oldLayer = TimelineLayer(
            id: layerID,
            name: "Shape",
            trackIndex: 0,
            source: .shape,
            startFrame: 10,
            durationFrames: 20
        )
        var updatedLayer = oldLayer
        updatedLayer.startFrame = 20
        updatedLayer.durationFrames = 30
        let oldComposition = TimelineComposition(
            id: compositionID,
            name: "Comp",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 300,
            revision: 1,
            layers: [oldLayer]
        )
        let updatedComposition = TimelineComposition(
            id: compositionID,
            name: "Comp",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 300,
            revision: 2,
            layers: [updatedLayer]
        )

        let change = try XCTUnwrap(PreviewCompositionDiff.revisionChanges(
            from: [compositionID: PreviewCompositionSnapshot(oldComposition)],
            to: [compositionID: PreviewCompositionSnapshot(updatedComposition)]
        ).first)
        XCTAssertEqual(change.fromRevision, 1)
        XCTAssertEqual(change.toRevision, 2)
        XCTAssertEqual(change.dirtyRanges, [10..<50])
    }

    func testCompositionDiffInvalidatesParentNestedCompositionLayer() throws {
        let childID = UUID()
        let parentID = UUID()
        let nestedLayer = TimelineLayer(
            name: "Nested",
            trackIndex: 0,
            source: .precomposition,
            precompositionID: childID,
            startFrame: 90,
            durationFrames: 120
        )
        let oldChild = TimelineComposition(
            id: childID,
            name: "Child",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 300,
            revision: 1
        )
        let newChild = TimelineComposition(
            id: childID,
            name: "Child",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 300,
            revision: 2
        )
        let oldParent = TimelineComposition(
            id: parentID,
            name: "Parent",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 600,
            revision: 1,
            layers: [nestedLayer]
        )
        let newParent = TimelineComposition(
            id: parentID,
            name: "Parent",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 600,
            revision: 2,
            layers: [nestedLayer]
        )

        let changes = PreviewCompositionDiff.revisionChanges(
            from: [
                childID: PreviewCompositionSnapshot(oldChild),
                parentID: PreviewCompositionSnapshot(oldParent)
            ],
            to: [
                childID: PreviewCompositionSnapshot(newChild),
                parentID: PreviewCompositionSnapshot(newParent)
            ]
        )
        let parentChange = try XCTUnwrap(changes.first { $0.compositionID == parentID })
        XCTAssertEqual(parentChange.dirtyRanges, [90..<210])
    }

    func testDirtyRangeIndexMergesAdjacentIntervalsAndLayerDependencies() {
        let index = PreviewDirtyRangeIndex()
        let compositionID = UUID()
        let firstLayer = UUID()
        let secondLayer = UUID()
        index.markDirty(compositionID: compositionID, frames: 10..<20, affectedLayerIDs: [firstLayer])
        index.markDirty(compositionID: compositionID, frames: 20..<25, affectedLayerIDs: [secondLayer])
        index.markDirty(compositionID: compositionID, frames: 40..<45)

        let ranges = index.ranges(for: compositionID)
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual(ranges[0].frames, 10..<25)
        XCTAssertEqual(ranges[0].affectedLayerIDs, [firstLayer, secondLayer])
        XCTAssertEqual(index.consume(for: compositionID).count, 2)
        XCTAssertTrue(index.ranges(for: compositionID).isEmpty)
    }

    func testPreviewLRUListPromotesAndEvictsInConstantTimeOrder() {
        let lru = PreviewLRUList<String>()
        lru.touch("a")
        lru.touch("b")
        lru.touch("c")
        lru.touch("a")
        XCTAssertEqual(lru.removeLeastRecent(), "b")
        XCTAssertEqual(lru.removeLeastRecent(), "c")
        XCTAssertEqual(lru.mostRecentKey, "a")
    }

    func testTypedFrameKeyHasStableVariantIdentity() {
        let projectID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let compositionID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let first = PreviewFrameKey(
            projectID: projectID,
            owner: .composition(compositionID, revision: 7),
            frame: 42,
            variant: "auto-linear-srgb"
        )
        let second = PreviewFrameKey(
            projectID: projectID,
            owner: .composition(compositionID, revision: 7),
            frame: 42,
            variant: "auto-linear-srgb"
        )
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.storageKey, second.storageKey)
        XCTAssertEqual(first.stableVariantFingerprint, second.stableVariantFingerprint)
    }

    func testPlaybackProducerProducesSequentialRanges() throws {
        let producer = PreviewPlaybackProducer()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let first = try XCTUnwrap(producer.nextRange(
            compositionID: id,
            revision: 2,
            playheadFrame: 100,
            durationFrames: 1_000,
            maximumFrameCount: 24,
            maximumLeadFrames: 200,
            loopEnabled: true
        ))
        XCTAssertEqual(first, 100..<124)
    }

    func testPlaybackProducerResynchronizesWhenPlayheadMovesPastProducer() throws {
        let id = UUID()
        let producer = PreviewPlaybackProducer()
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 0,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: true
        )
        let next = try XCTUnwrap(producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 80,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: true
        ))
        XCTAssertEqual(next, 80..<100)
    }

    func testPlaybackProducerPausesWhenItsLeadWindowIsFull() throws {
        let producer = PreviewPlaybackProducer()
        let id = UUID()
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 0,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 40,
            loopEnabled: true
        )
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 0,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 40,
            loopEnabled: true
        )
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 0,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 40,
            loopEnabled: true
        )
        XCTAssertNil(producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 0,
            durationFrames: 1_000,
            maximumFrameCount: 20,
            maximumLeadFrames: 40,
            loopEnabled: true
        ))
        XCTAssertFalse(producer.isFinished(durationFrames: 1_000, loopEnabled: true))
        XCTAssertEqual(
            try XCTUnwrap(producer.nextRange(
                compositionID: id,
                revision: 1,
                playheadFrame: 25,
                durationFrames: 1_000,
                maximumFrameCount: 20,
                maximumLeadFrames: 40,
                loopEnabled: true
            )),
            60..<80
        )
    }

    func testPlaybackProducerWrapsOnlyWhenLoopEnabled() throws {
        let id = UUID()
        let producer = PreviewPlaybackProducer()
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 90,
            durationFrames: 100,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: true
        )
        let wrapped = try XCTUnwrap(producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 95,
            durationFrames: 100,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: true
        ))
        XCTAssertEqual(wrapped, 0..<20)

        producer.reset()
        _ = producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 90,
            durationFrames: 100,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: false
        )
        XCTAssertNil(producer.nextRange(
            compositionID: id,
            revision: 1,
            playheadFrame: 95,
            durationFrames: 100,
            maximumFrameCount: 20,
            maximumLeadFrames: 200,
            loopEnabled: false
        ))
    }

    func testPlaybackBufferPolicyBoundsLowMemoryPrefetch() {
        let lowMemory = UInt64(4) * 1_024 * 1_024 * 1_024
        XCTAssertEqual(PreviewPlaybackBufferPolicy.frameCount(frameRate: 30, physicalMemory: lowMemory), 4)
        XCTAssertEqual(PreviewPlaybackBufferPolicy.maximumLeadFrames(frameRate: 30, physicalMemory: lowMemory), 15)
    }

    func testPlaybackBufferPolicyKeepsLargerButBoundedLeadOnHigherMemoryDevices() {
        let highMemory = UInt64(6) * 1_024 * 1_024 * 1_024
        XCTAssertEqual(PreviewPlaybackBufferPolicy.frameCount(frameRate: 30, physicalMemory: highMemory), 7)
        XCTAssertEqual(PreviewPlaybackBufferPolicy.maximumLeadFrames(frameRate: 30, physicalMemory: highMemory), 30)
    }

    func testIdleFillerStartsAtPlayheadThenWraps() {
        let filler = PreviewIdleCacheFiller()
        XCTAssertEqual(
            Array(filler.ranges(startingAt: 75, durationFrames: 100, chunkSize: 10)),
            [75..<85, 85..<95, 95..<100, 0..<10, 10..<20, 20..<30, 30..<40, 40..<50, 50..<60, 60..<70, 70..<75]
        )
    }

    func testIdleFillerPausesForThermalAndLowPowerConditions() {
        let filler = PreviewIdleCacheFiller()
        XCTAssertFalse(filler.canFill(
            isPlaying: false,
            isExporting: false,
            sceneIsActive: true,
            thermalState: .serious,
            isLowPowerModeEnabled: false
        ))
        XCTAssertFalse(filler.canFill(
            isPlaying: false,
            isExporting: false,
            sceneIsActive: true,
            thermalState: .nominal,
            isLowPowerModeEnabled: true
        ))
        XCTAssertTrue(filler.canFill(
            isPlaying: false,
            isExporting: false,
            sceneIsActive: true,
            thermalState: .nominal,
            isLowPowerModeEnabled: false
        ))
    }
}
