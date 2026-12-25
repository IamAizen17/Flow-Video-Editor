import XCTest
@testable import FlowEditor

final class TimelineGraphEngineTests: XCTestCase {
    func testValueGraphSamplesUseVisibleRangeAndCompiledEvaluator() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0], interpolation: .linear),
            TimelineKeyframe(frame: 20, property: "opacity", values: [100], interpolation: .linear)
        ]
        let samples = TimelineGraphEngine.valueGraphSamples(
            keyframes: keyframes,
            property: "opacity",
            dimension: 0,
            frameRange: 5...15,
            sampleCount: 4
        )
        XCTAssertEqual(samples.count, 5)
        XCTAssertEqual(samples.first?.frame, 5)
        XCTAssertEqual(samples.last?.frame, 15)
        XCTAssertEqual(samples[2].value, 50, accuracy: 0.0001)
    }

    func testSpeedGraphSamplesPreserveSignedVelocityInUnitsPerSecond() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "rotation", values: [10], interpolation: .linear),
            TimelineKeyframe(frame: 10, property: "rotation", values: [0], interpolation: .linear)
        ]
        let samples = TimelineGraphEngine.speedGraphSamples(
            keyframes: keyframes,
            property: "rotation",
            dimension: 0,
            frameRange: 0...10,
            frameRate: 30,
            sampleCount: 4
        )
        XCTAssertEqual(samples.count, 5)
        for sample in samples {
            XCTAssertEqual(sample.value, -30, accuracy: 0.0001)
        }
    }

    func testSpatialSpeedGraphSamplesUseVectorMagnitudePerSecond() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0], interpolation: .linear),
            TimelineKeyframe(frame: 30, property: "position", values: [30, 40], interpolation: .linear)
        ]
        let samples = TimelineGraphEngine.speedGraphSamples(
            keyframes: keyframes,
            property: "position",
            dimension: 0,
            frameRange: 0...30,
            frameRate: 30,
            sampleCount: 4
        )
        XCTAssertEqual(samples.count, 5)
        for sample in samples {
            XCTAssertEqual(sample.value, 50, accuracy: 0.0001)
        }
    }

    func testTypedKeyframeValuesPreserveScalarAndVectorSemanticsAcrossSerialization() throws {
        let original = [
            TimelineKeyframe(frame: 0, property: "position", values: [12, -8]),
            TimelineKeyframe(frame: 10, property: "opacity", values: [75])
        ]

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([TimelineKeyframe].self, from: encoded)

        XCTAssertEqual(decoded[0].typedValue, .vector2(12, -8))
        XCTAssertEqual(decoded[1].typedValue, .scalar(75))
    }

    func testKeyframeValueKindIsPersistedAndLegacyDataInfersIt() throws {
        let keyframe = TimelineKeyframe(frame: 4, property: "position", values: [18, -6])
        let encoded = try JSONEncoder().encode(keyframe)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])

        XCTAssertEqual(object["valueKind"] as? String, "vector2")

        var legacyObject = object
        legacyObject.removeValue(forKey: "valueKind")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let decoded = try JSONDecoder().decode(TimelineKeyframe.self, from: legacyData)
        XCTAssertEqual(decoded.valueKind, .vector2)
        XCTAssertEqual(decoded.typedValue, .vector2(18, -6))
    }

    func testTypedKeyframeCreationUsesTheCanonicalEvaluator() {
        let keyframes = TimelineGraphEngine.addKeyframe(
            [],
            property: "position",
            frame: 12,
            value: .vector2(120, -48),
            interpolation: .linear
        )

        XCTAssertEqual(keyframes.first?.typedValue, .vector2(120, -48))
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(keyframes: keyframes, property: "position", at: 12, fallback: [0, 0]),
            [120, -48]
        )
    }

    func testIndependentSegmentEasingSurvivesProjectSerialization() throws {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.easingPreset = .easeIn
        var middle = TimelineKeyframe(frame: 10, property: "opacity", values: [50])
        middle.easingPreset = .easeOut
        let last = TimelineKeyframe(frame: 20, property: "opacity", values: [100])
        let original = [first, middle, last]

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([TimelineKeyframe].self, from: encoded)

        XCTAssertEqual(decoded[0].easingPreset, .easeIn)
        XCTAssertEqual(decoded[1].easingPreset, .easeOut)
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(keyframes: original, property: "opacity", at: 5, fallback: [0]),
            TimelineGraphEngine.evaluate(keyframes: decoded, property: "opacity", at: 5, fallback: [0])
        )
        XCTAssertEqual(
            TimelineGraphEngine.evaluate(keyframes: original, property: "opacity", at: 15, fallback: [0]),
            TimelineGraphEngine.evaluate(keyframes: decoded, property: "opacity", at: 15, fallback: [0])
        )
        XCTAssertNotEqual(
            TimelineGraphEngine.evaluate(keyframes: decoded, property: "opacity", at: 5, fallback: [0]),
            TimelineGraphEngine.evaluate(keyframes: decoded, property: "opacity", at: 15, fallback: [0])
        )
    }

    func testLinearTrackEvaluatesExactEndpointsAndMidpoint() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0], interpolation: .linear),
            TimelineKeyframe(frame: 20, property: "opacity", values: [100], interpolation: .linear)
        ]

        XCTAssertEqual(TimelineGraphEngine.evaluate(keyframes: keyframes, property: "opacity", at: 0, fallback: [42]), [0])
        XCTAssertEqual(TimelineGraphEngine.evaluate(keyframes: keyframes, property: "opacity", at: 10, fallback: [42])[0], 50, accuracy: 0.0001)
        XCTAssertEqual(TimelineGraphEngine.evaluate(keyframes: keyframes, property: "opacity", at: 20, fallback: [42]), [100])
    }

    func testBezierEvaluatorIsFiniteAndBoundedForMonotonicHandles() {
        var first = TimelineKeyframe(frame: 0, property: "position", values: [0, 10])
        first.setEase(dimension: 0, outgoingSpeed: 0, outgoingInfluence: 0.42)
        var last = TimelineKeyframe(frame: 30, property: "position", values: [300, 40])
        last.setEase(dimension: 0, incomingSpeed: 0, incomingInfluence: 0.42)
        let keyframes = [first, last]

        for frame in stride(from: 0.0, through: 30.0, by: 0.25) {
            let value = TimelineGraphEngine.evaluate(keyframes: keyframes, property: "position", at: frame, fallback: [0, 0])
            XCTAssertEqual(value.count, 2)
            XCTAssertTrue(value.allSatisfy(\.isFinite))
            XCTAssertGreaterThanOrEqual(value[0], -0.001)
            XCTAssertLessThanOrEqual(value[0], 300.001)
        }
    }

    func testEasingPresetsPreserveNormalizedEndpoints() {
        for preset in TimelineEasingPreset.allCases {
            XCTAssertEqual(TimelineGraphEngine.easingValue(preset, progress: 0), 0, accuracy: 0.0001, "preset: \(preset)")
            XCTAssertEqual(TimelineGraphEngine.easingValue(preset, progress: 1), 1, accuracy: 0.0001, "preset: \(preset)")
        }
    }

    func testAdaptiveSamplingHonorsMaximumIntervalAndBoundaries() {
        let samples = TimelineGraphEngine.adaptiveSampleFrames(
            between: [0, 37],
            maximumInterval: 5,
            tolerance: 0.0001,
            valueAt: { Double($0 * $0) }
        )

        XCTAssertEqual(samples.first, 0)
        XCTAssertEqual(samples.last, 37)
        for pair in zip(samples, samples.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.1 - pair.0, 5)
        }
    }


    func testLayerSoloAndShySwitchesPersistAndLegacyLayersDecode() throws {
        let layer = TimelineLayer(name: "Persisted switches", trackIndex: 0, source: .shape, isSolo: true, isShy: true)
        let decoded = try JSONDecoder().decode(TimelineLayer.self, from: JSONEncoder().encode(layer))
        XCTAssertEqual(decoded.isSolo, true)
        XCTAssertEqual(decoded.isShy, true)

        var legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            TimelineLayer(name: "Legacy", trackIndex: 0, source: .shape)
        )) as? [String: Any])
        legacyObject.removeValue(forKey: "isSolo")
        legacyObject.removeValue(forKey: "isShy")
        let legacy = try JSONDecoder().decode(TimelineLayer.self, from: JSONSerialization.data(withJSONObject: legacyObject))
        XCTAssertNil(legacy.isSolo)
        XCTAssertNil(legacy.isShy)
    }

    func testSpatialBezierPathAndTemporalProgressAreIndependent() {
        let start = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialOutTangent: [0, 10],
            spatialBezierMode: .independent,
            spatialEaseOutSpeed: 1,
            spatialEaseOutInfluence: 1.0 / 3.0
        )
        let end = TimelineKeyframe(
            frame: 10,
            property: "position",
            values: [10, 0],
            spatialInTangent: [0, -10],
            spatialBezierMode: .independent,
            spatialEaseInSpeed: 1,
            spatialEaseInInfluence: 1.0 / 3.0
        )
        let linear = TimelineGraphEngine.evaluate(
            keyframes: [start, end], property: "position", at: 5, fallback: [0, 0]
        )
        var easedStart = start
        easedStart.easingPreset = .easeIn
        let eased = TimelineGraphEngine.evaluate(
            keyframes: [easedStart, end], property: "position", at: 5, fallback: [0, 0]
        )
        XCTAssertEqual(linear[0], 5, accuracy: 0.0001)
        XCTAssertEqual(linear[1], 7.5, accuracy: 0.0001)
        XCTAssertLessThan(eased[0], linear[0])
        XCTAssertLessThan(eased[1], linear[1])
    }

    func testComponentTemporalEditClearsScalarSpatialVelocityOverrides() {
        var keyframe = TimelineKeyframe(
            frame: 10,
            property: "position",
            values: [10, 10],
            spatialBezierMode: .independent,
            spatialEaseInSpeed: 2,
            spatialEaseInInfluence: 0.2,
            spatialEaseOutSpeed: 3,
            spatialEaseOutInfluence: 0.4
        )
        keyframe.setEase(dimension: 0, outgoingSpeed: 1, outgoingInfluence: 0.3)
        XCTAssertNil(keyframe.spatialEaseInSpeed)
        XCTAssertNil(keyframe.spatialEaseInInfluence)
        XCTAssertNil(keyframe.spatialEaseOutSpeed)
        XCTAssertNil(keyframe.spatialEaseOutInfluence)
    }

    func testApplyingPositionTemporalModeClearsScalarVelocityOverrides() {
        let first = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialEaseOutSpeed: 20,
            spatialEaseOutInfluence: 0.8
        )
        let second = TimelineKeyframe(
            frame: 10,
            property: "position",
            values: [10, 10],
            spatialEaseInSpeed: 20,
            spatialEaseInInfluence: 0.8
        )
        let result = TimelineGraphEngine.applyTemporalBezierMode(
            .continuous,
            to: [first, second],
            property: "position",
            keyframeIDs: [first.id, second.id]
        )
        XCTAssertNil(result[0].spatialEaseOutSpeed)
        XCTAssertNil(result[0].spatialEaseOutInfluence)
        XCTAssertNil(result[1].spatialEaseInSpeed)
        XCTAssertNil(result[1].spatialEaseInInfluence)
        XCTAssertEqual(result[0].temporalBezierMode, .continuous)
        XCTAssertEqual(result[1].temporalBezierMode, .continuous)
    }


    func testTimelineTransformDecodesLegacyDataWithoutSkew() throws {
        let data = Data("""
        {
          "anchorX": 0.5,
          "anchorY": 0.5,
          "positionX": 12,
          "positionY": -8,
          "scaleX": 125,
          "scaleY": 90,
          "rotation": 24,
          "opacity": 80
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(TimelineTransform.self, from: data)
        XCTAssertEqual(decoded.skewX, 0)
        XCTAssertEqual(decoded.skewY, 0)
        XCTAssertEqual(decoded.positionX, 12)
        XCTAssertEqual(decoded.rotation, 24)
    }

    func testSkewKeyframesEvaluateBothAxes() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "skew", values: [0, 0]),
            TimelineKeyframe(frame: 10, property: "skew", values: [30, -20])
        ]
        let values = TimelineGraphEngine.evaluate(
            keyframes: keyframes,
            property: "skew",
            at: 5,
            fallback: [0, 0]
        )
        XCTAssertEqual(values[0], 15, accuracy: 0.0001)
        XCTAssertEqual(values[1], -10, accuracy: 0.0001)
    }

    func testBuiltInEffectParametersEvaluateKeyframes() {
        var effect = TimelineEffect(
            kind: .brightnessContrast,
            parameters: ["brightness": 0, "contrast": 1]
        )
        effect.keyframes = [
            TimelineKeyframe(frame: 0, property: "brightness", values: [0], interpolation: .linear),
            TimelineKeyframe(frame: 10, property: "brightness", values: [1], interpolation: .linear)
        ]
        XCTAssertEqual(effect.evaluatedParameters(atFrame: 5)["brightness"] ?? .nan, 0.5, accuracy: 0.0001)
        XCTAssertEqual(effect.evaluatedParameters(atFrame: 5)["contrast"] ?? .nan, 1, accuracy: 0.0001)
    }

    func testBuiltInEffectKeyframesRoundTrip() throws {
        let effect = TimelineEffect(
            kind: .brightnessContrast,
            parameters: ["brightness": 0, "contrast": 1],
            keyframes: [
                TimelineKeyframe(frame: 0, property: "brightness", values: [0]),
                TimelineKeyframe(frame: 12, property: "brightness", values: [0.8])
            ]
        )
        let data = try JSONEncoder().encode(effect)
        let decoded = try JSONDecoder().decode(TimelineEffect.self, from: data)
        XCTAssertEqual(decoded.keyframes?.count, 2)
        XCTAssertEqual(decoded.evaluatedParameters(atFrame: 6)["brightness"] ?? .nan, 0.4, accuracy: 0.0001)
    }

    func testSpatialTemporalVelocityFieldsRoundTrip() throws {
        let source = TimelineKeyframe(
            frame: 12,
            property: "position",
            values: [20, 40],
            spatialBezierMode: .independent,
            spatialEaseInSpeed: 2.5,
            spatialEaseInInfluence: 0.2,
            spatialEaseOutSpeed: -1.25,
            spatialEaseOutInfluence: 0.45
        )
        let data = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(TimelineKeyframe.self, from: data)
        XCTAssertEqual(decoded.spatialEaseInSpeed, 2.5)
        XCTAssertEqual(decoded.spatialEaseInInfluence, 0.2)
        XCTAssertEqual(decoded.spatialEaseOutSpeed, -1.25)
        XCTAssertEqual(decoded.spatialEaseOutInfluence, 0.45)
    }

    func testNewSpatialTracksDefaultToAutoBezierAndGenerateTangents() {
        let first = TimelineGraphEngine.addKeyframe(
            [],
            property: "position",
            frame: 0,
            values: [0, 0]
        )
        XCTAssertEqual(first.first?.spatialBezierMode, .auto)

        let second = TimelineGraphEngine.addKeyframe(
            first,
            property: "position",
            frame: 10,
            values: [10, 10]
        )
        XCTAssertEqual(second.count, 2)
        XCTAssertTrue(second.allSatisfy { $0.spatialBezierMode == .auto })
        XCTAssertNotNil(second.first?.spatialOutTangent)
        XCTAssertNotNil(second.last?.spatialInTangent)
    }

    func testRovingKeyframesUseSpatialArcLengthInsteadOfChordDistance() {
        let keyframes = [
            TimelineKeyframe(
                frame: 0,
                property: "position",
                values: [0, 0],
                spatialOutTangent: [0, 10],
                spatialBezierMode: .independent
            ),
            TimelineKeyframe(
                frame: 50,
                property: "position",
                values: [5, 0],
                isRoving: true,
                spatialInTangent: [0, -10],
                spatialBezierMode: .independent
            ),
            TimelineKeyframe(
                frame: 100,
                property: "position",
                values: [10, 0],
                spatialBezierMode: .linear
            )
        ]
        let result = TimelineGraphEngine.reflowRovingKeyframes(keyframes, property: "position")
        XCTAssertGreaterThan(result[1].frame, 50)
    }

    func testSpatialPathEvaluationSupportsAnchorPointProperties() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "anchor", values: [0, 0], spatialBezierMode: .linear),
            TimelineKeyframe(frame: 10, property: "anchor", values: [10, 0], spatialBezierMode: .linear)
        ]
        let value = TimelineGraphEngine.evaluate(
            keyframes: keyframes,
            property: "anchor",
            at: 5,
            fallback: [0, 0]
        )
        XCTAssertEqual(value[0], 5, accuracy: 0.0001)
        XCTAssertEqual(value[1], 0, accuracy: 0.0001)
        XCTAssertEqual(
            TimelineGraphEngine.spatialSpeedMagnitude(keyframes: keyframes, property: "anchor", at: 5),
            1,
            accuracy: 0.0001
        )
    }

    func testSpatialSpeedMagnitudeUsesVectorDerivative() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0], spatialBezierMode: .linear),
            TimelineKeyframe(frame: 10, property: "position", values: [10, 0], spatialBezierMode: .linear)
        ]
        XCTAssertEqual(
            TimelineGraphEngine.spatialSpeedMagnitude(keyframes: keyframes, at: 5),
            1,
            accuracy: 0.0001
        )
    }

    func testLinearSpatialModeRemovesSpatialTangents() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0], spatialOutTangent: [0, 10]),
            TimelineKeyframe(frame: 10, property: "position", values: [10, 0], spatialInTangent: [0, -10])
        ]
        let result = TimelineGraphEngine.applySpatialBezierMode(.linear, to: keyframes, property: "position")
        XCTAssertNil(result[0].spatialOutTangent)
        XCTAssertNil(result[1].spatialInTangent)
        XCTAssertEqual(result[0].spatialBezierMode, .linear)
    }

    func testAnalyticEasingDerivativesMatchFiniteDifferenceForSmoothPresets() {
        let presets: [TimelineEasingPreset] = [
            .linear, .easeIn, .easeOut, .easeInOut, .back, .bounce,
            .elastic, .cyclic, .random, .spring
        ]
        let samplePoints = [0.17, 0.37, 0.63, 0.83]
        let step = 0.000001
        for preset in presets {
            for progress in samplePoints {
                let lower = progress - step
                let upper = progress + step
                let finiteDifference = (
                    TimelineGraphEngine.easingValue(preset, progress: upper)
                    - TimelineGraphEngine.easingValue(preset, progress: lower)
                ) / (upper - lower)
                XCTAssertEqual(
                    TimelineGraphEngine.easingDerivative(preset, progress: progress),
                    finiteDifference,
                    accuracy: 0.002,
                    "\(preset) derivative at \(progress)"
                )
            }
        }
    }

    func testHoldAndStepEasingHaveZeroDerivativeBetweenDiscontinuities() {
        XCTAssertEqual(TimelineGraphEngine.easingDerivative(.hold, progress: 0.4), 0)
        XCTAssertEqual(TimelineGraphEngine.easingDerivative(.steps, progress: 0.4), 0)
    }

    func testPresetVelocityUsesAnalyticDerivativeInValuePerFrame() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0], easingPreset: .easeIn),
            TimelineKeyframe(frame: 10, property: "opacity", values: [100])
        ]
        XCTAssertEqual(
            TimelineGraphEngine.velocity(keyframes: keyframes, property: "opacity", at: 5, dimension: 0),
            7.5,
            accuracy: 0.0001
        )
    }

    func testCurveProgressClampsUnlessOvershootIsExplicitlyEnabled() {
        XCTAssertEqual(TimelineGraphEngine.curveProgress(-0.25, allowsOvershoot: false), 0)
        XCTAssertEqual(TimelineGraphEngine.curveProgress(1.25, allowsOvershoot: false), 1)
        XCTAssertEqual(TimelineGraphEngine.curveProgress(-0.25, allowsOvershoot: true), -0.25)
        XCTAssertEqual(TimelineGraphEngine.curveProgress(1.25, allowsOvershoot: true), 1.25)
        XCTAssertEqual(TimelineGraphEngine.curveProgress(.nan, allowsOvershoot: true), 0)
        XCTAssertEqual(TimelineGraphEngine.curveProgress(.infinity, allowsOvershoot: false), 0)
    }

    func testBezierEvaluatorPreservesIntentionalValueOvershoot() {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 2, outgoingInfluence: 0.4)
        var last = TimelineKeyframe(frame: 10, property: "opacity", values: [1])
        last.setEase(dimension: 0, incomingSpeed: 0, incomingInfluence: 0.2)

        let value = TimelineGraphEngine.evaluate(
            keyframes: [first, last],
            property: "opacity",
            at: 5.0,
            fallback: [0]
        )[0]

        XCTAssertGreaterThan(value, 1, "Custom Bezier handles must be able to overshoot the keyframe value range")
        XCTAssertTrue(value.isFinite)
    }

    func testVelocityPreservesNegativeDirection() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "rotation", values: [100], interpolation: .linear),
            TimelineKeyframe(frame: 20, property: "rotation", values: [0], interpolation: .linear)
        ]

        XCTAssertEqual(
            TimelineGraphEngine.velocity(keyframes: keyframes, property: "rotation", at: 10, dimension: 0),
            -5,
            accuracy: 0.0001
        )
    }

    func testBezierVelocityMatchesIncomingAndOutgoingTemporalHandles() {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 2, outgoingInfluence: 0.2)
        var last = TimelineKeyframe(frame: 40, property: "opacity", values: [100])
        last.setEase(dimension: 0, incomingSpeed: 1, incomingInfluence: 0.4)
        let keyframes = [first, last]

        XCTAssertEqual(
            TimelineGraphEngine.velocity(keyframes: keyframes, property: "opacity", at: 0, dimension: 0),
            2,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            TimelineGraphEngine.velocity(keyframes: keyframes, property: "opacity", at: 40, dimension: 0),
            1,
            accuracy: 0.0001
        )
        for frame in stride(from: 0.0, through: 40.0, by: 0.25) {
            XCTAssertTrue(
                TimelineGraphEngine.velocity(keyframes: keyframes, property: "opacity", at: frame, dimension: 0).isFinite
            )
        }
    }


    func testLinearVelocityIsConstantAcrossTheSegment() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "rotation", values: [10], interpolation: .linear),
            TimelineKeyframe(frame: 40, property: "rotation", values: [110], interpolation: .linear)
        ]
        for frame in stride(from: 0.0, through: 40.0, by: 0.5) {
            XCTAssertEqual(
                TimelineGraphEngine.velocity(keyframes: keyframes, property: "rotation", at: frame, dimension: 0),
                2.5,
                accuracy: 0.0001
            )
        }
    }

    func testHoldSegmentHasZeroVelocityUntilNextKeyframe() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [25], interpolation: .hold),
            TimelineKeyframe(frame: 20, property: "opacity", values: [100])
        ]
        XCTAssertEqual(
            TimelineGraphEngine.velocity(keyframes: keyframes, property: "opacity", at: 10, dimension: 0),
            0,
            accuracy: 0.0001
        )
    }


    func testContinuousTemporalModeLinksIncomingAndOutgoingVelocity() {
        let source = [
            TimelineKeyframe(frame: 0, property: "position", values: [0]),
            TimelineKeyframe(frame: 10, property: "position", values: [40]),
            TimelineKeyframe(frame: 20, property: "position", values: [100])
        ]
        let result = TimelineGraphEngine.applyTemporalBezierMode(.continuous, to: source, property: "position")
        let middle = try! XCTUnwrap(result.first(where: { $0.frame == 10 && $0.property == "position" }))
        XCTAssertEqual(middle.temporalBezierMode, .continuous)
        XCTAssertEqual(middle.easeInSpeed[0], middle.easeOutSpeed[0], accuracy: 0.0001)
    }

    func testAutoTemporalModeFlattensTangentAtDirectionChange() {
        let source = [
            TimelineKeyframe(frame: 0, property: "opacity", values: [0]),
            TimelineKeyframe(frame: 10, property: "opacity", values: [100]),
            TimelineKeyframe(frame: 20, property: "opacity", values: [50])
        ]
        let result = TimelineGraphEngine.applyTemporalBezierMode(.auto, to: source, property: "opacity")
        let middle = result.first(where: { $0.frame == 10 && $0.property == "opacity" })
        XCTAssertEqual(middle?.temporalBezierMode, .auto)
        XCTAssertEqual(middle?.easeInSpeed.first ?? .nan, 0, accuracy: 0.0001)
        XCTAssertEqual(middle?.easeOutSpeed.first ?? .nan, 0, accuracy: 0.0001)
    }


    func testBezierEvaluatorPreservesIntentionalOvershoot() {
        var first = TimelineKeyframe(frame: 0, property: "scale", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 0.4, outgoingInfluence: 0.5)
        var last = TimelineKeyframe(frame: 10, property: "scale", values: [1])
        last.setEase(dimension: 0, incomingSpeed: -0.4, incomingInfluence: 0.5)
        let value = TimelineGraphEngine.evaluate(
            keyframes: [first, last],
            property: "scale",
            at: 5,
            fallback: [0]
        )[0]
        XCTAssertGreaterThan(value, 1)
    }


    func testUpdatingExistingKeyframePreservesItsTemporalHandlesAndMode() {
        var existing = TimelineKeyframe(frame: 10, property: "opacity", values: [50])
        existing.setEase(dimension: 0, incomingSpeed: 1.5, incomingInfluence: 0.2, outgoingSpeed: 2.5, outgoingInfluence: 0.4)
        existing.temporalBezierMode = .continuous
        let updated = TimelineGraphEngine.addKeyframe(
            [existing],
            property: "opacity",
            frame: 10,
            values: [75],
            interpolation: .easeInOut
        )
        XCTAssertEqual(updated.count, 1)
        XCTAssertEqual(updated[0].values, [75])
        XCTAssertEqual(updated[0].easeInSpeed, [1.5])
        XCTAssertEqual(updated[0].easeOutSpeed, [2.5])
        XCTAssertEqual(updated[0].temporalBezierMode, .continuous)
    }

    func testAddingNewKeyframeDoesNotReplaceOtherTrackMetadata() {
        var existing = TimelineKeyframe(frame: 10, property: "position", values: [5, 10])
        existing.setEase(dimension: 0, outgoingSpeed: 3, outgoingInfluence: 0.4)
        let updated = TimelineGraphEngine.addKeyframe(
            [existing],
            property: "position",
            frame: 20,
            values: [20, 30],
            interpolation: .easeInOut
        )
        XCTAssertEqual(updated.count, 2)
        XCTAssertEqual(updated.first?.easeOutSpeed, [3])
        XCTAssertEqual(updated.last?.interpolation, .easeInOut)
    }


    func testAutoTemporalTangentsRecomputeWhenAnAdjacentKeyframeChanges() {
        let source = [
            TimelineKeyframe(frame: 0, property: "position", values: [0]),
            TimelineKeyframe(frame: 10, property: "position", values: [10]),
            TimelineKeyframe(frame: 20, property: "position", values: [20])
        ]
        let middleID = source[1].id
        let auto = TimelineGraphEngine.applyTemporalBezierMode(
            .auto,
            to: source,
            property: "position",
            keyframeIDs: [middleID]
        )
        let updated = TimelineGraphEngine.addKeyframe(
            auto,
            property: "position",
            frame: 20,
            values: [40],
            interpolation: .linear
        )
        let middle = updated.first(where: { $0.id == middleID })
        XCTAssertEqual(middle?.easeInSpeed.first ?? .nan, 1.5, accuracy: 0.0001)
        XCTAssertEqual(middle?.easeOutSpeed.first ?? .nan, 1.5, accuracy: 0.0001)
    }


    func testOffsetKeyframesMovesGroupTogetherWithoutDroppingMetadata() {
        var first = TimelineKeyframe(frame: 10, property: "position", values: [5, 10])
        first.setEase(dimension: 0, outgoingSpeed: 3, outgoingInfluence: 0.4)
        var second = TimelineKeyframe(frame: 20, property: "position", values: [15, 20])
        second.temporalBezierMode = .continuous
        let unrelated = TimelineKeyframe(frame: 30, property: "opacity", values: [75])

        let result = TimelineGraphEngine.offsetKeyframes(
            [first, second, unrelated],
            ids: [first.id, second.id],
            frameDelta: 5,
            valueDelta: 10,
            dimension: 0
        )
        let movedFirst = result.first(where: { $0.id == first.id })
        let movedSecond = result.first(where: { $0.id == second.id })
        let unchanged = result.first(where: { $0.id == unrelated.id })

        XCTAssertEqual(movedFirst?.frame, 15)
        XCTAssertEqual(movedSecond?.frame, 25)
        XCTAssertEqual(movedFirst?.values, [15, 10])
        XCTAssertEqual(movedSecond?.values, [25, 20])
        XCTAssertEqual(movedFirst?.easeOutSpeed, [3])
        XCTAssertEqual(movedSecond?.temporalBezierMode, .continuous)
        XCTAssertEqual(unchanged?.frame, 30)
        XCTAssertEqual(unchanged?.values, [75])
    }


    func testContinuousSpatialModeKeepsIncomingAndOutgoingTangentsCollinear() {
        let source = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 10, property: "position", values: [10, 10]),
            TimelineKeyframe(frame: 20, property: "position", values: [20, 0])
        ]
        let result = TimelineGraphEngine.applySpatialBezierMode(.continuous, to: source, property: "position")
        let middle = result.first(where: { $0.frame == 10 })!
        let incoming = middle.spatialInTangent ?? []
        let outgoing = middle.spatialOutTangent ?? []
        XCTAssertEqual(incoming.count, 2)
        XCTAssertEqual(outgoing.count, 2)
        XCTAssertLessThan(incoming[0] * outgoing[0] + incoming[1] * outgoing[1], 0)
    }

    func testAutoSpatialTangentsRecomputeWhenAdjacentPositionChanges() {
        let source = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 10, property: "position", values: [10, 10]),
            TimelineKeyframe(frame: 20, property: "position", values: [20, 20])
        ]
        let auto = TimelineGraphEngine.applySpatialBezierMode(.auto, to: source, property: "position")
        let updated = TimelineGraphEngine.addKeyframe(
            auto,
            property: "position",
            frame: 20,
            values: [20, 0],
            interpolation: .linear
        )
        let middle = updated.first(where: { $0.frame == 10 })!
        XCTAssertEqual(middle.spatialOutTangent?.last ?? .nan, 0, accuracy: 0.0001)
    }

    func testRovingKeyframesAreReflowedBetweenAnchors() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 0]),
            TimelineKeyframe(frame: 4, property: "position", values: [90, 0], isRoving: true),
            TimelineKeyframe(frame: 8, property: "position", values: [100, 0], isRoving: true),
            TimelineKeyframe(frame: 40, property: "position", values: [110, 0])
        ]

        let result = TimelineGraphEngine.reflowRovingKeyframes(keyframes, property: "position")
            .sorted { $0.frame < $1.frame }

        XCTAssertEqual(result.first?.frame, 0)
        XCTAssertEqual(result.last?.frame, 40)
        XCTAssertLessThan(result[1].frame, result[2].frame)
        XCTAssertTrue(result[1].isRoving == true)
        XCTAssertTrue(result[2].isRoving == true)
    }
    func testCompiledEvaluatorIsReusedForSameCompositionLayerAndProperty() {
        let compositionID = UUID()
        let layerID = UUID()
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "position", values: [0, 10], interpolation: .linear),
            TimelineKeyframe(frame: 20, property: "position", values: [200, 210], interpolation: .linear)
        ]

        let first = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 4,
            layerID: layerID,
            property: "position",
            keyframes: keyframes,
            fallback: [0, 10]
        )
        let second = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 4,
            layerID: layerID,
            property: "position",
            keyframes: keyframes,
            fallback: [0, 10]
        )

        XCTAssertTrue(first === second)
        XCTAssertEqual(first.value(at: 10), [100, 110])
    }

    func testCompiledEvaluatorSeparatesLayerRevisionAndDiscreteTracks() {
        let compositionID = UUID()
        let layerID = UUID()
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "mode", values: [0]),
            TimelineKeyframe(frame: 10, property: "mode", values: [1])
        ]

        let continuous = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 1,
            layerID: layerID,
            property: "mode",
            keyframes: keyframes,
            fallback: [0]
        )
        let otherLayer = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 1,
            layerID: UUID(),
            property: "mode",
            keyframes: keyframes,
            fallback: [0],
            forceHold: true
        )
        let discrete = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 1,
            layerID: layerID,
            property: "mode",
            keyframes: keyframes,
            fallback: [0],
            forceHold: true
        )
        let updatedRevision = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 2,
            layerID: layerID,
            property: "mode",
            keyframes: keyframes,
            fallback: [0],
            forceHold: true
        )

        XCTAssertFalse(continuous === discrete)
        XCTAssertFalse(discrete === otherLayer)
        XCTAssertFalse(discrete === updatedRevision)
        XCTAssertEqual(discrete.value(at: 5), [0])
        XCTAssertEqual(updatedRevision.value(at: 10), [1])
    }

    func testActiveCompositeLayersPreserveTrackOrderAndExcludeMatteSources() {
        let matteID = UUID()
        let background = TimelineLayer(name: "Background", trackIndex: 0, source: .shape, durationFrames: 30)
        let matte = TimelineLayer(id: matteID, name: "Matte", trackIndex: 1, source: .shape, durationFrames: 30)
        let adjustment = TimelineLayer(name: "Adjustment", trackIndex: 2, source: .adjustment, durationFrames: 30)
        let foreground = TimelineLayer(
            name: "Foreground",
            trackIndex: 3,
            source: .shape,
            durationFrames: 30,
            matteSourceLayerID: matteID,
            matteMode: .alpha
        )
        let composition = TimelineComposition(
            name: "Composite",
            width: 1920,
            height: 1080,
            frameRate: 60,
            durationFrames: 30,
            layers: [foreground, matte, adjustment, background]
        )

        let active = TimelineFrameScheduler.activeLayers(
            in: composition,
            at: 12,
            excluding: [matteID]
        )

        XCTAssertEqual(active.map(\.id), [background.id, adjustment.id, foreground.id])
        XCTAssertEqual(active.first?.trackIndex, 0)
        XCTAssertEqual(active.last?.matteSourceLayerID, matteID)
    }

    func testHiddenGroupSuppressesDescendantLayersInCompositeSchedule() {
        let groupID = UUID()
        let group = TimelineLayer(
            id: groupID,
            name: "Hidden Group",
            trackIndex: 0,
            source: .group,
            durationFrames: 30,
            isVisible: false
        )
        let child = TimelineLayer(
            name: "Child",
            trackIndex: 1,
            source: .shape,
            durationFrames: 30,
            parentLayerID: groupID
        )
        let independent = TimelineLayer(name: "Independent", trackIndex: 2, source: .shape, durationFrames: 30)
        let composition = TimelineComposition(
            name: "Grouped Composite",
            width: 1280,
            height: 720,
            frameRate: 30,
            durationFrames: 30,
            layers: [group, child, independent]
        )

        let active = TimelineFrameScheduler.activeLayers(in: composition, at: 4)

        XCTAssertEqual(active.map(\.id), [independent.id])
    }

    func testCompiledEvaluatorPreservesTemporalBezierAndSpatialTangents() {
        let compositionID = UUID()
        let layerID = UUID()
        var first = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            interpolation: .linear,
            spatialOutTangent: [0, 12],
            spatialBezierMode: .independent
        )
        first.setEase(dimension: 0, outgoingSpeed: 2, outgoingInfluence: 0.4)
        var last = TimelineKeyframe(
            frame: 20,
            property: "position",
            values: [200, 0],
            interpolation: .linear,
            spatialInTangent: [0, -12],
            spatialBezierMode: .independent
        )
        last.setEase(dimension: 0, incomingSpeed: 0, incomingInfluence: 0.35)
        let keyframes = [first, last]
        let expected = TimelineGraphEngine.evaluate(
            keyframes: keyframes,
            property: "position",
            at: 8,
            fallback: [0, 0]
        )
        let compiled = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 12,
            layerID: layerID,
            property: "position",
            keyframes: keyframes,
            fallback: [0, 0]
        ).value(at: 8)

        XCTAssertEqual(compiled.count, expected.count)
        for index in expected.indices {
            XCTAssertEqual(compiled[index], expected[index], accuracy: 0.0001)
        }
    }

    func testCompiledTimeRemapMatchesUncachedFrameSampling() {
        let keyframes = [
            TimelineKeyframe(frame: 0, property: "timeRemap", values: [2], interpolation: .linear),
            TimelineKeyframe(frame: 20, property: "timeRemap", values: [42], interpolation: .linear)
        ]
        let layer = TimelineLayer(
            name: "Remapped source",
            trackIndex: 0,
            source: .media,
            timeRemapKeyframes: keyframes,
            timeRemapInterpolation: .frameBlend,
            startFrame: 0,
            durationFrames: 30
        )
        let evaluator = TimelineGraphEngine.compiledEvaluator(
            compositionID: UUID(),
            compositionRevision: 1,
            layerID: layer.id,
            property: "timeRemap",
            keyframes: keyframes,
            fallback: [0]
        )

        XCTAssertEqual(
            TimelineFrameScheduler.sourceFrameSample(for: layer, at: 8),
            TimelineFrameScheduler.sourceFrameSample(for: layer, at: 8, compiledTimeRemapEvaluator: evaluator)
        )
    }


    func testEasingCurvePresetSamplesAreDeterministicAndFinite() {
        for preset in TimelineEasingPreset.allCases {
            for progress in stride(from: 0.0, through: 1.0, by: 0.01) {
                let first = TimelineGraphEngine.easingValue(preset, progress: progress)
                let second = TimelineGraphEngine.easingValue(preset, progress: progress)
                XCTAssertTrue(first.isFinite, "Non-finite curve sample for \(preset) at \(progress)")
                XCTAssertEqual(first, second, accuracy: 0.000000000001)
            }
        }
    }

    func testCustomEasingCurveHandlesRoundTripAndPreservePreviewEvaluation() throws {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 2.4, outgoingInfluence: 0.28)
        var last = TimelineKeyframe(frame: 30, property: "opacity", values: [100])
        last.setEase(dimension: 0, incomingSpeed: 0.35, incomingInfluence: 0.24)
        let original = [first, last]

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([TimelineKeyframe].self, from: data)

        XCTAssertEqual(decoded[0].easeOutSpeed, [2.4])
        XCTAssertEqual(decoded[0].easeOutInfluence, [0.28])
        XCTAssertEqual(decoded[1].easeInSpeed, [0.35])
        XCTAssertEqual(decoded[1].easeInInfluence, [0.24])
        XCTAssertNil(decoded[0].legacyInterpolation)
        XCTAssertNil(decoded[1].legacyInterpolation)

        for frame in stride(from: 0.0, through: 30.0, by: 0.25) {
            let originalValue = TimelineGraphEngine.evaluate(
                keyframes: original,
                property: "opacity",
                at: frame,
                fallback: [0]
            )
            let decodedValue = TimelineGraphEngine.evaluate(
                keyframes: decoded,
                property: "opacity",
                at: frame,
                fallback: [0]
            )
            XCTAssertEqual(decodedValue[0], originalValue[0], accuracy: 0.000001)
            XCTAssertTrue(decodedValue[0].isFinite)
        }
    }

    func testSpatialEasingCurveRoundTripPreservesSharedProgressAndRenderedPosition() throws {
        var first = TimelineKeyframe(
            frame: 0,
            property: "position",
            values: [0, 0],
            spatialOutTangent: [0, 18],
            spatialBezierMode: .independent
        )
        first.setSpatialEase(outgoingSpeed: 0.85, outgoingInfluence: 0.27)
        var last = TimelineKeyframe(
            frame: 24,
            property: "position",
            values: [120, 48],
            spatialInTangent: [-14, -6],
            spatialBezierMode: .independent
        )
        last.setSpatialEase(incomingSpeed: 0.62, incomingInfluence: 0.31)
        let original = [first, last]

        let decoded = try JSONDecoder().decode(
            [TimelineKeyframe].self,
            from: JSONEncoder().encode(original)
        )

        XCTAssertNil(decoded[0].legacyInterpolation)
        XCTAssertNil(decoded[1].legacyInterpolation)
        XCTAssertEqual(decoded[0].spatialEaseOutSpeed, 0.85)
        XCTAssertEqual(decoded[1].spatialEaseInSpeed, 0.62)

        for frame in stride(from: 0.0, through: 24.0, by: 0.25) {
            let originalProgress = TimelineGraphEngine.spatialProgress(from: original[0], to: original[1], at: frame)
            let decodedProgress = TimelineGraphEngine.spatialProgress(from: decoded[0], to: decoded[1], at: frame)
            XCTAssertEqual(decodedProgress, originalProgress, accuracy: 0.000001)
            let originalPosition = TimelineGraphEngine.evaluate(
                keyframes: original,
                property: "position",
                at: frame,
                fallback: [0, 0]
            )
            let decodedPosition = TimelineGraphEngine.evaluate(
                keyframes: decoded,
                property: "position",
                at: frame,
                fallback: [0, 0]
            )
            XCTAssertEqual(decodedPosition[0], originalPosition[0], accuracy: 0.000001)
            XCTAssertEqual(decodedPosition[1], originalPosition[1], accuracy: 0.000001)
        }
    }


    func testOvershootPresetsRetainTheirEngineDefinedOutput() {
        XCTAssertGreaterThan(TimelineGraphEngine.easingValue(.back, progress: 0.7), 1)
        XCTAssertGreaterThan(TimelineGraphEngine.easingValue(.elastic, progress: 0.2), 1)
        XCTAssertGreaterThan(TimelineGraphEngine.easingValue(.spring, progress: 0.3), 1)
    }


    func testCompiledPreviewExportEvaluatorMatchesSerializedEasingCurve() throws {
        var first = TimelineKeyframe(frame: 0, property: "opacity", values: [0])
        first.setEase(dimension: 0, outgoingSpeed: 2.1, outgoingInfluence: 0.23)
        var middle = TimelineKeyframe(frame: 12, property: "opacity", values: [55])
        middle.setEase(dimension: 0, incomingSpeed: 0.4, incomingInfluence: 0.29)
        middle.setEase(dimension: 0, outgoingSpeed: 1.6, outgoingInfluence: 0.31)
        var last = TimelineKeyframe(frame: 24, property: "opacity", values: [100])
        last.setEase(dimension: 0, incomingSpeed: 0.2, incomingInfluence: 0.26)
        let decoded = try JSONDecoder().decode(
            [TimelineKeyframe].self,
            from: JSONEncoder().encode([first, middle, last])
        )
        let compositionID = UUID()
        let layerID = UUID()
        let compiled = TimelineGraphEngine.compiledEvaluator(
            compositionID: compositionID,
            compositionRevision: 7,
            layerID: layerID,
            property: "opacity",
            keyframes: decoded,
            fallback: [0]
        )

        for frame in stride(from: 0.0, through: 24.0, by: 0.25) {
            let expected = TimelineGraphEngine.evaluate(
                keyframes: decoded,
                property: "opacity",
                at: frame,
                fallback: [0]
            )
            let rendered = compiled.value(at: frame)
            XCTAssertEqual(rendered[0], expected[0], accuracy: 0.000001)
            XCTAssertTrue(rendered[0].isFinite)
        }
    }

}
