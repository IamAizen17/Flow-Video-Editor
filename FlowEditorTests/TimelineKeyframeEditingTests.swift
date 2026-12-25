import XCTest
@testable import FlowEditor

final class TimelineKeyframeEditingTests: XCTestCase {
    func testLocalAndCompositionFrameConversionIsSaturating() {
        XCTAssertEqual(TimelineKeyframeEditing.compositionFrame(localFrame: 12, layerStartFrame: 90), 102)
        XCTAssertEqual(TimelineKeyframeEditing.localFrame(compositionFrame: 102, layerStartFrame: 90), 12)
        XCTAssertEqual(TimelineKeyframeEditing.localFrame(compositionFrame: 20, layerStartFrame: 90), 0)
        XCTAssertEqual(TimelineKeyframeEditing.compositionFrame(localFrame: Int.max, layerStartFrame: 1), Int.max)
        XCTAssertEqual(TimelineKeyframeEditing.localFrame(compositionFrame: Int.max, layerStartFrame: Int.min), Int.max)
    }

    func testAddingFirstKeyframeAfterZeroPreservesBaseValue() {
        let result = TimelineKeyframeEditing.addingKeyframe(
            [],
            property: "position",
            frame: 24,
            values: [100, 200],
            baselineValues: [10, 20],
            interpolation: .easeInOut
        )

        XCTAssertEqual(result.map(\.frame), [0, 24])
        XCTAssertEqual(result[0].values, [10, 20])
        XCTAssertEqual(result[1].values, [100, 200])
    }

    func testAddingKeyframeToExistingTrackDoesNotInsertAnotherBaseline() {
        let baseline = TimelineKeyframe(frame: 0, property: "position", values: [10, 20])
        let result = TimelineKeyframeEditing.addingKeyframe(
            [baseline],
            property: "position",
            frame: 24,
            values: [100, 200],
            baselineValues: [5, 5],
            interpolation: .easeInOut
        )

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first(where: { $0.frame == 0 })?.values, [10, 20])
        XCTAssertEqual(result.first(where: { $0.frame == 24 })?.values, [100, 200])
    }

    func testAddingKeyframeAtFrameZeroCreatesOnlyTheCurrentKey() {
        let result = TimelineKeyframeEditing.addingKeyframe(
            [],
            property: "opacity",
            frame: 0,
            values: [0.4],
            baselineValues: [1],
            interpolation: .easeInOut
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].frame, 0)
        XCTAssertEqual(result[0].values, [0.4])
    }

    func testCanonicalizationPrefersExplicitlySelectedDuplicateDeterministically() {
        var first = TimelineKeyframe(frame: 12, property: "opacity", values: [20])
        first.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        var second = TimelineKeyframe(frame: 12, property: "opacity", values: [80])
        second.id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let result = TimelineKeyframeEditing.canonicalized([first, second], preferring: [second.id])

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.id, second.id)
        XCTAssertEqual(result.first?.values, [80])
    }

    func testTypedKeyframeValuesRoundTripWithLegacyNumericComponents() throws {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0.75]),
            TimelineKeyframe(frame: 12, property: "position", values: [120, -45]),
            TimelineKeyframe(frame: 24, property: "cameraPosition", values: [1, 2, 3])
        ]
        let data = try JSONEncoder().encode(keyframes)
        let decoded = try JSONDecoder().decode([TimelineKeyframe].self, from: data)

        XCTAssertEqual(decoded.map(\.typedValue), [
            .scalar(0.75),
            .vector2(120, -45),
            .vector3(1, 2, 3)
        ])
        XCTAssertEqual(decoded.map(\.valueKind), [.scalar, .vector2, .vector3])
        XCTAssertEqual(decoded.map(\.values), keyframes.map(\.values))
    }

    func testLegacyKeyframePayloadInfersTypedValueKind() throws {
        let legacy = """
        {"id":"00000000-0000-0000-0000-000000000001","frame":5,"property":"position","values":[12.5,-9.25]}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(TimelineKeyframe.self, from: legacy)

        XCTAssertEqual(decoded.valueKind, .vector2)
        XCTAssertEqual(decoded.typedValue, .vector2(12.5, -9.25))
    }

    func testTypedValueMutationKeepsNumericRendererAdapterSynchronized() {
        var keyframe = TimelineKeyframe(frame: 10, property: "position", values: [0, 0])
        keyframe.typedValue = .vector2(48, -24)

        XCTAssertEqual(keyframe.values, [48, -24])
        XCTAssertEqual(keyframe.typedValue, .vector2(48, -24))
    }

    func testLegacyNumericValueMutationReinfersStoredKind() {
        var keyframe = TimelineKeyframe(frame: 3, property: "customProperty", values: [1])
        keyframe.values = [1, 2, 3]

        XCTAssertEqual(keyframe.valueKind, .vector3)
        XCTAssertEqual(keyframe.typedValue, .vector3(1, 2, 3))
    }

    func testMovePreservesTemporalBezierMetadata() {
        var first = TimelineKeyframe(frame: 4, property: "opacity", values: [10])
        first.temporalBezierMode = .continuous
        first.setEase(dimension: 0, incomingSpeed: 2.5, incomingInfluence: 0.22)
        first.setEase(dimension: 0, outgoingSpeed: 7.5, outgoingInfluence: 0.41)
        var second = TimelineKeyframe(frame: 20, property: "opacity", values: [90])
        second.setEase(dimension: 0, incomingSpeed: 3.5, incomingInfluence: 0.31)

        let result = TimelineKeyframeEditing.moving([first, second], ids: [first.id], by: 6)
        let moved = result.first { $0.id == first.id }

        XCTAssertEqual(moved?.frame, 10)
        XCTAssertEqual(moved?.easeInSpeed, first.easeInSpeed)
        XCTAssertEqual(moved?.easeInInfluence, first.easeInInfluence)
        XCTAssertEqual(moved?.easeOutSpeed, first.easeOutSpeed)
        XCTAssertEqual(moved?.easeOutInfluence, first.easeOutInfluence)
        XCTAssertEqual(moved?.temporalBezierMode, first.temporalBezierMode)
        XCTAssertEqual(result.first { $0.id == second.id }?.frame, second.frame)
    }

    func testIndependentSegmentHandlesRemainIndependentAfterSerialization() throws {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 2, outgoingInfluence: 0.2)
        var middle = TimelineKeyframe(frame: 10, property: "opacity", values: [50])
        middle.setEase(dimension: 0, incomingSpeed: 7, incomingInfluence: 0.4)
        middle.setEase(dimension: 0, outgoingSpeed: 3, outgoingInfluence: 0.65)
        var last = TimelineKeyframe(frame: 20, property: "opacity", values: [100])
        last.setEase(dimension: 0, incomingSpeed: 9, incomingInfluence: 0.3)

        let decoded = try JSONDecoder().decode(
            [TimelineKeyframe].self,
            from: JSONEncoder().encode([first, middle, last])
        )

        XCTAssertEqual(decoded.first?.easeOutSpeed, [2])
        XCTAssertEqual(decoded.first?.easeOutInfluence, [0.2])
        XCTAssertEqual(decoded[1].easeInSpeed, [7])
        XCTAssertEqual(decoded[1].easeInInfluence, [0.4])
        XCTAssertEqual(decoded[1].easeOutSpeed, [3])
        XCTAssertEqual(decoded[1].easeOutInfluence, [0.65])
        XCTAssertEqual(decoded.last?.easeInSpeed, [9])
        XCTAssertEqual(decoded.last?.easeInInfluence, [0.3])

        let originalSamples = [5, 10, 15].map {
            TimelineGraphEngine.evaluate(keyframes: [first, middle, last], property: "opacity", at: $0, fallback: [0])
        }
        let decodedSamples = [5, 10, 15].map {
            TimelineGraphEngine.evaluate(keyframes: decoded, property: "opacity", at: $0, fallback: [0])
        }
        XCTAssertEqual(decodedSamples, originalSamples)
    }

    func testMovePreservesSpatialTangentsAndBezierMode() {
        let first = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialOutTangent: [4, 8],
            spatialBezierMode: .continuous
        )
        let second = TimelineKeyframe(
            frame: 30,
            property: "position",
            values: [100, 50],
            spatialInTangent: [-6, -3],
            spatialBezierMode: .continuous
        )

        let result = TimelineKeyframeEditing.moving([first, second], ids: [first.id], by: 5)
        let moved = result.first { $0.id == first.id }

        XCTAssertEqual(moved?.frame, 5)
        XCTAssertEqual(moved?.spatialOutTangent, first.spatialOutTangent)
        XCTAssertEqual(moved?.spatialBezierMode, first.spatialBezierMode)
        XCTAssertEqual(result.first { $0.id == second.id }?.spatialInTangent, second.spatialInTangent)
        XCTAssertEqual(result.first { $0.id == second.id }?.spatialBezierMode, second.spatialBezierMode)
    }

    func testMoveAvoidsOccupiedFrameWithoutChangingGroupSpacing() {
        let first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        let second = TimelineKeyframe(frame: 10, property: "opacity", values: [10])
        let stationary = TimelineKeyframe(frame: 5, property: "opacity", values: [5])

        let result = TimelineKeyframeEditing.moving(
            [first, second, stationary],
            ids: [first.id, second.id],
            by: 5
        )

        XCTAssertEqual(result.first { $0.id == first.id }?.frame, 6)
        XCTAssertEqual(result.first { $0.id == second.id }?.frame, 16)
        XCTAssertEqual(result.first { $0.id == stationary.id }?.frame, 5)
    }

    func testDisplayKeyframesIncludeEveryAnimatedStorageTrack() {
        let layer = makeAnimatedLayer()
        let properties = Set(layer.displayKeyframes.map(\.property))

        XCTAssertTrue(properties.contains("anchor"))
        XCTAssertTrue(properties.contains("position"))
        XCTAssertTrue(properties.contains("scale"))
        XCTAssertTrue(properties.contains("rotation"))
        XCTAssertTrue(properties.contains("opacity"))
        XCTAssertTrue(properties.contains("timeRemap:timeRemap"))
        XCTAssertTrue(properties.contains("audio:audioVolume"))
        XCTAssertTrue(properties.contains("textAnimator:\(layer.textAnimators![0].id.uuidString):opacity"))
        XCTAssertTrue(properties.contains("shapeOperator:\(layer.shape!.operators![0].id.uuidString):trimStart"))
        XCTAssertTrue(properties.contains("effect:\(layer.effects![0].id.uuidString):brightnessContrast:brightness"))
        XCTAssertTrue(properties.contains("effect:\(layer.packageEffects![0].id.uuidString):com.test.glow:amount"))
    }

    func testDisplayKeyframeEditsRouteBackToOriginalAnimationStorage() {
        var layer = makeAnimatedLayer()
        let display = layer.displayKeyframes
        let moved = TimelineKeyframeEditing.moving(display, ids: Set(display.map(\.id)), by: 3)

        layer.applyDisplayKeyframes(moved)

        XCTAssertTrue(layer.keyframes.allSatisfy { $0.frame >= 3 })
        XCTAssertTrue(layer.timeRemapKeyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertTrue(layer.audioSettings?.volumeKeyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertTrue(layer.textAnimators?.first?.keyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertTrue(layer.shape?.operators?.first?.keyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertTrue(layer.effects?.first?.keyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertTrue(layer.packageEffects?.first?.keyframes?.allSatisfy { $0.frame >= 3 } == true)
        XCTAssertEqual(layer.effects?.first?.keyframes?.first?.property, "brightness")
        XCTAssertEqual(layer.packageEffects?.first?.keyframes?.first?.property, "amount")
        XCTAssertEqual(layer.audioSettings?.volumeKeyframes?.first?.property, "audioVolume")
        XCTAssertEqual(layer.timeRemapKeyframes?.first?.property, "timeRemap")
    }

    func testLeadingTrimRebasesAllLayerAnimationTracks() {
        var layer = makeAnimatedLayer()
        let originalOpacityBoundary = layer.keyframes.first { $0.property == "opacity" && $0.frame == 30 }
        let originalPositionBoundary = layer.keyframes.first { $0.property == "position" && $0.frame == 30 }

        layer.rebaseKeyframes(from: 0, to: 30)

        XCTAssertEqual(layer.keyframes.first { $0.property == "anchor" }?.frame, 0)
        XCTAssertEqual(layer.keyframes.first { $0.property == "scale" }?.frame, 0)
        XCTAssertEqual(layer.keyframes.first { $0.property == "rotation" }?.frame, 0)
        XCTAssertEqual(layer.keyframes.first { $0.property == "opacity" }?.frame, 0)
        XCTAssertEqual(layer.keyframes.first { $0.property == "opacity" }?.id, originalOpacityBoundary?.id)
        XCTAssertEqual(layer.keyframes.first { $0.property == "position" }?.id, originalPositionBoundary?.id)
        XCTAssertEqual(layer.timeRemapKeyframes?.first?.frame, 0)
        XCTAssertEqual(layer.audioSettings?.volumeKeyframes?.first?.frame, 0)
        XCTAssertEqual(layer.textAnimators?.first?.keyframes?.first?.frame, 0)
        XCTAssertEqual(layer.shape?.operators?.first?.keyframes?.first?.frame, 0)
        XCTAssertEqual(layer.effects?.first?.keyframes?.first?.frame, 0)
        XCTAssertEqual(layer.packageEffects?.first?.keyframes?.first?.frame, 0)
    }

    func testSplitRebasesAllAnimationTracksAndRegeneratesKeyframeIDs() {
        let mediaID = UUID()
        var layer = makeAnimatedLayer(source: .media, sourceMediaID: mediaID, startFrame: 0)
        layer.clips = [
            TimelineClip(mediaID: mediaID, trackIndex: 0, startFrame: 0, durationFrames: 60, sourceDurationFrames: 120)
        ]
        var composition = TimelineComposition(
            name: "Split Test",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 120,
            layers: [layer]
        )

        let splitLayerID = TimelineEngine.splitClipIntoNewLayer(layer.clips[0].id, at: 30, in: &composition)

        XCTAssertNotNil(splitLayerID)
        let splitLayer = composition.layers.first { $0.id == splitLayerID }
        XCTAssertEqual(splitLayer?.startFrame, 30)
        XCTAssertEqual(splitLayer?.displayKeyframes.map(\.frame).min(), 0)
        XCTAssertEqual(splitLayer?.displayKeyframes.map(\.frame).max(), 30)
        let originalIDs = Set(composition.layers.first { $0.id == layer.id }?.displayKeyframes.map(\.id) ?? [])
        let splitIDs = Set(splitLayer?.displayKeyframes.map(\.id) ?? [])
        XCTAssertTrue(originalIDs.isDisjoint(with: splitIDs))
    }

    func testDuplicateRegeneratesKeyframeIDsWithoutChangingLocalTimingOrValues() {
        var layer = makeAnimatedLayer()
        let before = layer.displayKeyframes.sorted {
            if $0.property != $1.property { return $0.property < $1.property }
            return $0.frame < $1.frame
        }

        layer.regenerateKeyframeIDs()

        let after = layer.displayKeyframes.sorted {
            if $0.property != $1.property { return $0.property < $1.property }
            return $0.frame < $1.frame
        }
        XCTAssertEqual(before.map(\.frame), after.map(\.frame))
        XCTAssertEqual(before.map(\.property), after.map(\.property))
        XCTAssertEqual(before.map(\.values), after.map(\.values))
        XCTAssertTrue(Set(before.map(\.id)).isDisjoint(with: Set(after.map(\.id))))
    }

    func testGroupingAndPrecomposingKeepLayerLocalKeyframeTimes() {
        let first = makeAnimatedLayer(startFrame: 12)
        let second = makeAnimatedLayer(startFrame: 24)
        let originalFrames = Dictionary(uniqueKeysWithValues: [first, second].map {
            ($0.id, $0.displayKeyframes.map(\.frame))
        })
        let compositionID = UUID()
        let composition = TimelineComposition(
            id: compositionID,
            name: "Main",
            width: 1080,
            height: 1920,
            frameRate: 30,
            durationFrames: 120,
            layers: [first, second]
        )
        var project = EditorProject(
            id: UUID(),
            name: "Hierarchy Test",
            createdAt: Date(),
            modifiedAt: Date(),
            width: 1080,
            height: 1920,
            frameRate: 30,
            duration: 4,
            media: [],
            compositions: [composition],
            rootCompositionID: compositionID
        )

        let groupID = TimelineGraphEngine.groupLayers(
            in: &project,
            selectedLayerIDs: [first.id, second.id],
            compositionID: compositionID
        )
        XCTAssertNotNil(groupID)
        for layer in project.compositions.first(where: { $0.id == compositionID })?.layers ?? [] where layer.id == first.id || layer.id == second.id {
            XCTAssertEqual(layer.displayKeyframes.map(\.frame), originalFrames[layer.id])
            XCTAssertEqual(layer.parentLayerID, groupID)
        }

        var precomposeParent = composition
        let nested = TimelineGraphEngine.precompose(
            parent: &precomposeParent,
            selectedLayerIDs: [first.id, second.id],
            name: "Nested"
        )
        XCTAssertNotNil(nested)
        for layer in nested?.layers ?? [] {
            XCTAssertEqual(layer.displayKeyframes.map(\.frame), originalFrames[layer.id])
        }
    }

    private func makeAnimatedLayer(
        source: TimelineLayerSource = .shape,
        sourceMediaID: UUID? = nil,
        startFrame: Int = 0
    ) -> TimelineLayer {
        func track(_ property: String, _ base: Double) -> [TimelineKeyframe] {
            [
                TimelineKeyframe(frame: 0, property: property, values: [base]),
                TimelineKeyframe(frame: 30, property: property, values: [base + 30]),
                TimelineKeyframe(frame: 60, property: property, values: [base + 60])
            ]
        }

        var position = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0], spatialOutTangent: [3, 4]),
            TimelineKeyframe(frame: 30, property: "position", values: [30, 15], spatialInTangent: [-3, -4]),
            TimelineKeyframe(frame: 60, property: "position", values: [60, 30])
        ]
        position[0].spatialBezierMode = .independent
        let anchor = track("anchor", 5)
        let scale = track("scale", 100)
        let rotation = track("rotation", 0)
        var opacity = track("opacity", 10)
        opacity[1].temporalBezierMode = .continuous
        opacity[1].setEase(dimension: 0, incomingSpeed: 2.5, incomingInfluence: 0.24)
        opacity[1].setEase(dimension: 0, outgoingSpeed: 4.5, outgoingInfluence: 0.36)

        let effect = TimelineEffect(
            kind: .brightnessContrast,
            keyframes: track("brightness", 0)
        )
        let packageEffect = TimelinePackageEffect(
            packageID: "com.test.glow",
            packageVersion: "1.0.0",
            keyframes: track("amount", 1)
        )
        let animator = TimelineTextAnimator(name: "Opacity", keyframes: track("opacity", 20))
        let shape = TimelineShape(
            kind: .rectangle,
            operators: [
                TimelineShapeOperator(kind: .trimPaths, keyframes: track("trimStart", 0))
            ]
        )
        let audio = TimelineAudioSettings(volumeKeyframes: track("audioVolume", 1))

        return TimelineLayer(
            name: "Animated",
            trackIndex: 0,
            source: source,
            sourceMediaID: sourceMediaID,
            shape: shape,
            clips: [],
            keyframes: anchor + position + scale + rotation + opacity,
            timeRemapKeyframes: track("timeRemap", 0),
            textAnimators: [animator],
            startFrame: startFrame,
            durationFrames: 90,
            effects: [effect],
            packageEffects: [packageEffect],
            audioSettings: audio
        )
    }

    func testMovingRovingKeyframeReflowsBetweenItsAnchors() {
        let first = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialOutTangent: [4, 0],
            spatialBezierMode: .independent
        )
        let roving = TimelineKeyframe(
            frame: 10,
            property: "position",
            values: [5, 0],
            isRoving: true,
            spatialInTangent: [-2, 0],
            spatialOutTangent: [2, 0],
            spatialBezierMode: .independent
        )
        let last = TimelineKeyframe(
            frame: 20,
            property: "position",
            values: [20, 0],
            spatialInTangent: [-4, 0],
            spatialBezierMode: .independent
        )

        let result = TimelineKeyframeEditing.moving([first, roving, last], ids: [first.id], by: 5)
        let movedAnchor = result.first { $0.id == first.id }
        let movedRoving = result.first { $0.id == roving.id }
        let finalAnchor = result.first { $0.id == last.id }

        XCTAssertEqual(movedAnchor?.frame, 5)
        XCTAssertEqual(movedRoving?.isRoving, true)
        XCTAssertGreaterThan(movedRoving?.frame ?? 0, movedAnchor?.frame ?? 0)
        XCTAssertLessThan(movedRoving?.frame ?? 0, finalAnchor?.frame ?? 0)
    }

    func testTrimStartAndLayerOriginChangeRebaseKeyframesTogether() {
        let mediaID = UUID()
        var layer = makeAnimatedLayer(source: .media, sourceMediaID: mediaID, startFrame: 10)
        let clip = TimelineClip(
            mediaID: mediaID,
            trackIndex: 0,
            startFrame: 10,
            durationFrames: 90,
            sourceDurationFrames: 120
        )
        layer.clips = [clip]
        let trimmed = TimelineEngine.trimStart(clip, to: 40)

        XCTAssertNotNil(trimmed)
        layer.clips = [trimmed!]
        layer.rebaseKeyframes(from: layer.startFrame, to: trimmed!.startFrame)
        layer.startFrame = trimmed!.startFrame

        XCTAssertEqual(layer.startFrame, 40)
        XCTAssertEqual(layer.keyframes.first { $0.property == "opacity" }?.frame, 0)
        XCTAssertEqual(layer.audioSettings?.volumeKeyframes?.first?.frame, 0)
        XCTAssertEqual(layer.timeRemapKeyframes?.first?.frame, 0)
    }

    func testGraphEvaluationChoosesDeterministicWinnerForDuplicateFrames() {
        var first = TimelineKeyframe(frame: 12, property: "opacity", values: [20])
        first.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        var second = TimelineKeyframe(frame: 12, property: "opacity", values: [80])
        second.id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let value = TimelineGraphEngine.evaluate(
            keyframes: [second, first],
            property: "opacity",
            at: 12,
            fallback: [0]
        )

        XCTAssertEqual(value, [20])
    }

    func testExactTrimBoundaryPreservesTemporalAndSpatialBezierMetadata() {
        var boundary = TimelineKeyframe(
            frame: 30,
            property: "position",
            values: [30, 60],
            spatialInTangent: [-4, -8],
            spatialOutTangent: [6, 12],
            spatialBezierMode: .independent
        )
        boundary.setEase(dimension: 0, incomingSpeed: 2.5, incomingInfluence: 0.25)
        boundary.setEase(dimension: 0, outgoingSpeed: 5.5, outgoingInfluence: 0.4)

        let rebased = TimelineGraphEngine.rebasedKeyframes(
            [TimelineKeyframe(frame: 0, property: "position", values: [0, 0]), boundary],
            after: 30
        )
        let result = rebased.first { $0.frame == 0 }

        XCTAssertEqual(result?.id, boundary.id)
        XCTAssertEqual(result?.easeInSpeed, boundary.easeInSpeed)
        XCTAssertEqual(result?.easeInInfluence, boundary.easeInInfluence)
        XCTAssertEqual(result?.easeOutSpeed, boundary.easeOutSpeed)
        XCTAssertEqual(result?.easeOutInfluence, boundary.easeOutInfluence)
        XCTAssertEqual(result?.spatialInTangent, boundary.spatialInTangent)
        XCTAssertEqual(result?.spatialOutTangent, boundary.spatialOutTangent)
        XCTAssertEqual(result?.spatialBezierMode, boundary.spatialBezierMode)
    }
    func testCopyingIncludesOnlySelectedKeyframesAndPreservesSourceIDs() {
        let position = TimelineKeyframe(frame: 4, property: "position", values: [12, -8])
        let rotation = TimelineKeyframe(frame: 9, property: "rotation", values: [45])
        let opacity = TimelineKeyframe(frame: 12, property: "opacity", values: [70])

        let copied = TimelineKeyframeEditing.copying(
            [position, rotation, opacity],
            ids: [position.id, opacity.id]
        )

        XCTAssertEqual(copied.map(\.id), [position.id, opacity.id])
        XCTAssertEqual(copied.map(\.property), ["position", "opacity"])
    }

    func testPasteOffsetsKeyframesReplacesSamePropertyFrameAndCreatesNewIDs() {
        let sourcePosition = TimelineKeyframe(frame: 4, property: "position", values: [12, -8])
        let sourceRotation = TimelineKeyframe(frame: 9, property: "rotation", values: [45])
        let existingPosition = TimelineKeyframe(frame: 20, property: "position", values: [999, 999])
        let existingOpacity = TimelineKeyframe(frame: 20, property: "opacity", values: [70])

        let result = TimelineKeyframeEditing.pasting(
            [sourcePosition, sourceRotation],
            into: [existingPosition, existingOpacity],
            at: 20
        )

        XCTAssertEqual(result.pastedKeyframes.map(\.frame), [20, 25])
        XCTAssertNotEqual(result.pastedKeyframes[0].id, sourcePosition.id)
        XCTAssertNotEqual(result.pastedKeyframes[1].id, sourceRotation.id)
        XCTAssertEqual(result.pastedIDs, Set(result.pastedKeyframes.map(\.id)))
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "position" && $0.frame == 20 })?.values, [12, -8])
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "rotation" && $0.frame == 25 })?.values, [45])
        XCTAssertEqual(result.keyframes.first(where: { $0.property == "opacity" && $0.frame == 20 })?.values, [70])
    }

    func testPastingEmptyClipboardLeavesExistingKeyframesUnchanged() {
        let existing = [TimelineKeyframe(frame: 8, property: "position", values: [2, 3])]
        let result = TimelineKeyframeEditing.pasting([], into: existing, at: 30)

        XCTAssertEqual(result.keyframes, existing)
        XCTAssertTrue(result.pastedKeyframes.isEmpty)
        XCTAssertTrue(result.pastedIDs.isEmpty)
    }

    func testDeletingRemovesOnlySelectedKeyframes() {
        let position = TimelineKeyframe(frame: 4, property: "position", values: [12, -8])
        let rotation = TimelineKeyframe(frame: 9, property: "rotation", values: [45])
        let opacity = TimelineKeyframe(frame: 12, property: "opacity", values: [70])

        let remaining = TimelineKeyframeEditing.deleting(
            [position, rotation, opacity],
            ids: [position.id, opacity.id]
        )

        XCTAssertEqual(remaining, [rotation])
    }

    func testDeletingWithEmptySelectionPreservesAllKeyframes() {
        let keyframes = [
            TimelineKeyframe(frame: 4, property: "position", values: [12, -8]),
            TimelineKeyframe(frame: 9, property: "rotation", values: [45])
        ]

        XCTAssertEqual(TimelineKeyframeEditing.deleting(keyframes, ids: []), keyframes)
    }

    func testPropertyLaneOrderingIsStableAndKeepsTransformChannelsFirst() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "custom:z", values: [1]),
            TimelineKeyframe(frame: 0, property: "opacity", values: [100]),
            TimelineKeyframe(frame: 0, property: "rotation", values: [0]),
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 0, property: "custom:a", values: [1]),
            TimelineKeyframe(frame: 0, property: "scale", values: [100, 100])
        ]

        XCTAssertEqual(
            TimelineKeyframeLaneLayout.orderedProperties(in: keyframes),
            ["position", "scale", "rotation", "opacity", "custom:a", "custom:z"]
        )
        XCTAssertTrue(TimelineKeyframeLaneLayout.orderedProperties(in: []).isEmpty)
    }

    func testAnimationStateDistinguishesKeyedAnimatedAndStaticProperties() {
        let keyframes = [
            TimelineKeyframe(frame: 10, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 30, property: "position", values: [100, 50])
        ]

        XCTAssertEqual(
            TimelineKeyframeAnimationState.resolve(keyframes: keyframes, property: "position", frame: 10),
            .keyed
        )
        XCTAssertEqual(
            TimelineKeyframeAnimationState.resolve(keyframes: keyframes, property: "position", frame: 20),
            .interpolated
        )
        XCTAssertEqual(
            TimelineKeyframeAnimationState.resolve(keyframes: keyframes, property: "position", frame: 5),
            .interpolated
        )
        XCTAssertEqual(
            TimelineKeyframeAnimationState.resolve(keyframes: keyframes, property: "rotation", frame: 20),
            .staticValue
        )
    }


    func testEasingCurvePasteCopiesOnlyTheTargetSegmentTangents() {
        var sourceStart = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        sourceStart.setEase(dimension: 0, outgoingSpeed: 2.5, outgoingInfluence: 0.22)
        var sourceEnd = TimelineKeyframe(frame: 12, property: "opacity", values: [100])
        sourceEnd.setEase(dimension: 0, incomingSpeed: 7.5, incomingInfluence: 0.38)

        var targetStart = TimelineKeyframe(frame: 20, property: "opacity", values: [10])
        targetStart.setEase(dimension: 0, incomingSpeed: 1.25, incomingInfluence: 0.15)
        targetStart.temporalBezierMode = .continuous
        var targetEnd = TimelineKeyframe(frame: 40, property: "opacity", values: [90])
        targetEnd.setEase(dimension: 0, outgoingSpeed: 8.5, outgoingInfluence: 0.45)
        targetEnd.temporalBezierMode = .auto

        let result = TimelineKeyframeEditing.applyingEasingCurve(
            from: sourceStart,
            to: sourceEnd,
            in: [targetStart, targetEnd],
            targetStartID: targetStart.id,
            targetEndID: targetEnd.id
        )

        XCTAssertEqual(result[0].easeOutSpeed, sourceStart.easeOutSpeed)
        XCTAssertEqual(result[0].easeOutInfluence, sourceStart.easeOutInfluence)
        XCTAssertEqual(result[1].easeInSpeed, sourceEnd.easeInSpeed)
        XCTAssertEqual(result[1].easeInInfluence, sourceEnd.easeInInfluence)
        XCTAssertEqual(result[0].easeInSpeed, targetStart.easeInSpeed)
        XCTAssertEqual(result[0].easeInInfluence, targetStart.easeInInfluence)
        XCTAssertEqual(result[1].easeOutSpeed, targetEnd.easeOutSpeed)
        XCTAssertEqual(result[1].easeOutInfluence, targetEnd.easeOutInfluence)
        XCTAssertEqual(result[0].temporalBezierMode, .independent)
        XCTAssertEqual(result[1].temporalBezierMode, .independent)
        XCTAssertEqual(result.map(\.values), [targetStart.values, targetEnd.values])
        XCTAssertEqual(result.map(\.frame), [targetStart.frame, targetEnd.frame])
    }

    func testSpatialEasingCurvePasteCopiesSharedPathProgressHandles() {
        var sourceStart = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialBezierMode: .independent
        )
        sourceStart.setSpatialEase(outgoingSpeed: 2.75, outgoingInfluence: 0.24)
        var sourceEnd = TimelineKeyframe(
            frame: 12,
            property: "position",
            values: [100, 50],
            spatialBezierMode: .independent
        )
        sourceEnd.setSpatialEase(incomingSpeed: 1.5, incomingInfluence: 0.32)

        let targetStart = TimelineKeyframe(
            frame: 20,
            property: "position",
            values: [10, 15],
            spatialBezierMode: .independent
        )
        let targetEnd = TimelineKeyframe(
            frame: 40,
            property: "position",
            values: [70, 95],
            spatialBezierMode: .independent
        )
        let result = TimelineKeyframeEditing.applyingEasingCurve(
            from: sourceStart,
            to: sourceEnd,
            in: [targetStart, targetEnd],
            targetStartID: targetStart.id,
            targetEndID: targetEnd.id
        )

        XCTAssertEqual(result[0].spatialEaseOutSpeed, 2.75)
        XCTAssertEqual(result[0].spatialEaseOutInfluence, 0.24)
        XCTAssertEqual(result[1].spatialEaseInSpeed, 1.5)
        XCTAssertEqual(result[1].spatialEaseInInfluence, 0.32)
        XCTAssertEqual(result[0].spatialBezierMode, targetStart.spatialBezierMode)
        XCTAssertEqual(result[1].spatialBezierMode, targetEnd.spatialBezierMode)
        XCTAssertEqual(result.map(\.values), [targetStart.values, targetEnd.values])
    }

}
