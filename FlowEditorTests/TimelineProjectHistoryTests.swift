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
        after.compositions[0].layers[0].transform.positionX = 64
        after.compositions[0].layers[0].keyframes[0].typedValue = .vector2(64, -32)

        let encoded = try JSONEncoder().encode(after)
        let decoded = try JSONDecoder().decode(EditorProject.self, from: encoded)
        XCTAssertEqual(decoded, after)
        XCTAssertEqual(decoded.compositions[0].layers[0].keyframes[0].typedValue, .vector2(64, -32))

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
