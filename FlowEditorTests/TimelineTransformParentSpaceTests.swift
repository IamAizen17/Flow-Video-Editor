import XCTest
@testable import FlowEditor

final class TimelineTransformParentSpaceTests: XCTestCase {
    func testResolvedTransformConvertsBackToLocalSpaceAcrossNestedParents() throws {
        var project = EditorProject.make(name: "Parent Transform Space")
        var composition = try XCTUnwrap(project.compositions.first)

        var root = TimelineLayer(name: "Root", trackIndex: 0, source: .shape)
        root.transform.positionX = 120
        root.transform.positionY = -80
        root.transform.scaleX = 175
        root.transform.scaleY = 80
        root.transform.rotation = 37

        var parent = TimelineLayer(name: "Parent", trackIndex: 1, source: .shape)
        parent.parentLayerID = root.id
        parent.transform.positionX = -45
        parent.transform.positionY = 28
        parent.transform.scaleX = 125
        parent.transform.scaleY = 90
        parent.transform.rotation = -18

        var child = TimelineLayer(name: "Child", trackIndex: 2, source: .shape)
        child.parentLayerID = parent.id
        child.transform.positionX = 32
        child.transform.positionY = -24
        child.transform.scaleX = 110
        child.transform.scaleY = 85
        child.transform.rotation = 12
        child.transform.anchorX = 0.3
        child.transform.anchorY = 0.7

        composition.layers = [root, parent, child]
        project.compositions[0] = composition

        let compositor = TimelineFrameCompositor()
        let local = compositor.evaluatedTransform(for: child, composition: composition, frame: 0)
        let resolved = compositor.resolvedTransform(for: child, composition: composition, frame: 0)
        let recovered = try XCTUnwrap(
            compositor.localTransform(
                fromResolvedTransform: resolved,
                for: child,
                composition: composition,
                frame: 0
            )
        )

        XCTAssertEqual(recovered.positionX, local.positionX, accuracy: 0.0001)
        XCTAssertEqual(recovered.positionY, local.positionY, accuracy: 0.0001)
        XCTAssertEqual(recovered.scaleX, local.scaleX, accuracy: 0.0001)
        XCTAssertEqual(recovered.scaleY, local.scaleY, accuracy: 0.0001)
        XCTAssertEqual(recovered.rotation, local.rotation, accuracy: 0.0001)
        XCTAssertEqual(recovered.anchorX, local.anchorX, accuracy: 0.0001)
        XCTAssertEqual(recovered.anchorY, local.anchorY, accuracy: 0.0001)
    }

    func testEditedWorldTransformResolvesToRequestedPreviewTransform() throws {
        var project = EditorProject.make(name: "Parent Transform Edit")
        var composition = try XCTUnwrap(project.compositions.first)

        var parent = TimelineLayer(name: "Parent", trackIndex: 0, source: .shape)
        parent.transform.positionX = 90
        parent.transform.positionY = 42
        parent.transform.scaleX = 150
        parent.transform.scaleY = 75
        parent.transform.rotation = 24

        var child = TimelineLayer(name: "Child", trackIndex: 1, source: .shape)
        child.parentLayerID = parent.id
        child.transform.positionX = 18
        child.transform.positionY = -12
        child.transform.scaleX = 125
        child.transform.scaleY = 95
        child.transform.rotation = -8

        composition.layers = [parent, child]
        project.compositions[0] = composition

        let compositor = TimelineFrameCompositor()
        var desiredWorld = compositor.resolvedTransform(for: child, composition: composition, frame: 0)
        desiredWorld.positionX += 35
        desiredWorld.positionY -= 20
        desiredWorld.scaleX *= 1.2
        desiredWorld.scaleY *= 0.9
        desiredWorld.rotation += 15

        let updatedLocal = try XCTUnwrap(
            compositor.localTransform(
                fromResolvedTransform: desiredWorld,
                for: child,
                composition: composition,
                frame: 0
            )
        )
        child.transform = updatedLocal
        composition.layers[1] = child

        let renderedWorld = compositor.resolvedTransform(for: child, composition: composition, frame: 0)
        XCTAssertEqual(renderedWorld.positionX, desiredWorld.positionX, accuracy: 0.0001)
        XCTAssertEqual(renderedWorld.positionY, desiredWorld.positionY, accuracy: 0.0001)
        XCTAssertEqual(renderedWorld.scaleX, desiredWorld.scaleX, accuracy: 0.0001)
        XCTAssertEqual(renderedWorld.scaleY, desiredWorld.scaleY, accuracy: 0.0001)
        XCTAssertEqual(renderedWorld.rotation, desiredWorld.rotation, accuracy: 0.0001)
    }

    func testSingularParentScaleRejectsInverseTransform() throws {
        var project = EditorProject.make(name: "Singular Parent Transform")
        var composition = try XCTUnwrap(project.compositions.first)
        var parent = TimelineLayer(name: "Parent", trackIndex: 0, source: .shape)
        parent.transform.scaleX = 0

        var child = TimelineLayer(name: "Child", trackIndex: 1, source: .shape)
        child.parentLayerID = parent.id
        composition.layers = [parent, child]
        project.compositions[0] = composition

        let compositor = TimelineFrameCompositor()
        let resolved = compositor.resolvedTransform(for: child, composition: composition, frame: 0)
        XCTAssertNil(
            compositor.localTransform(
                fromResolvedTransform: resolved,
                for: child,
                composition: composition,
                frame: 0
            )
        )
    }
}
