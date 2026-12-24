import XCTest
@testable import FlowEditor

final class TimelineProjectHistoryTests: XCTestCase {
    func testTransformKeyframeChangesPersistAndUndoRedoAsOneTransaction() throws {
        var before = EditorProject.make(name: "Transform History")
        let initialKeyframe = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            interpolation: .easeInOut
        )
        let layer = TimelineLayer(
            name: "Shape",
            trackIndex: 0,
            source: .shape,
            keyframes: [initialKeyframe]
        )
        before.compositions[0].layers = [layer]

        var after = before
        var updatedTransform = layer.transform
        updatedTransform.positionX = 64
        updatedTransform.positionY = -32
        let mutation = TimelineTransformMutation.applying(
            updated: updatedTransform,
            baseline: layer.transform,
            baseTransform: layer.transform,
            keyframes: layer.keyframes,
            frame: 0,
            autoKeyframeEnabled: false
        )
        after.compositions[0].layers[0].transform = mutation.baseTransform
        after.compositions[0].layers[0].keyframes = TimelineGraphEngine.addKeyframe(
            mutation.keyframes,
            property: "position",
            frame: 24,
            value: .vector2(128, -64),
            interpolation: .easeInOut
        )

        let encoded = try JSONEncoder().encode(after)
        let decoded = try JSONDecoder().decode(EditorProject.self, from: encoded)
        XCTAssertEqual(decoded, after)
        XCTAssertEqual(decoded.compositions[0].layers[0].keyframes[0].typedValue, .vector2(64, -32))
        XCTAssertEqual(decoded.compositions[0].layers[0].keyframes[0].valueKind, .vector2)

        let composition = try XCTUnwrap(decoded.compositions.first)
        let renderedTransform = TimelineFrameCompositor().resolvedTransform(
            for: composition.layers[0],
            composition: composition,
            frame: 0
        )
        XCTAssertEqual(renderedTransform.positionX, 64)
        XCTAssertEqual(renderedTransform.positionY, -32)

        let laterFrameTransform = TimelineFrameCompositor().resolvedTransform(
            for: composition.layers[0],
            composition: composition,
            frame: 24
        )
        XCTAssertEqual(laterFrameTransform.positionX, 128)
        XCTAssertEqual(laterFrameTransform.positionY, -64)

        var history = TimelineProjectHistory()
        history.recordTransaction(before: before, after: after)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)

        let undone = try XCTUnwrap(history.undo(current: after))
        XCTAssertEqual(undone, before)
        XCTAssertTrue(history.canRedo)

        let redone = try XCTUnwrap(history.redo(current: undone))
        XCTAssertEqual(redone, after)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }
}
