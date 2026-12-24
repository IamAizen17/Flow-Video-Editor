import Foundation

struct TimelineClip: Codable, Identifiable, Equatable {
    var id: UUID
    var mediaID: UUID
    var trackIndex: Int
    var startFrame: Int
    var sourceStartFrame: Int
    var sourceFramePhase: Double
    var durationFrames: Int
    var playbackRate: Double
    var isReversed: Bool?
    var isHoldFrame: Bool?
    var sourceDurationFrames: Int?

    var reversesPlayback: Bool { isReversed == true }
    var holdsSourceFrame: Bool { isHoldFrame == true }
    var endFrame: Int {
        let (end, overflow) = max(startFrame, 0).addingReportingOverflow(max(durationFrames, 0))
        return overflow ? Int.max : end
    }

    private var safePlaybackRate: Double {
        guard playbackRate.isFinite, playbackRate > 0 else { return 1 }
        return min(max(playbackRate, 0.05), 16)
    }

    private enum CodingKeys: String, CodingKey {
        case id, mediaID, trackIndex, startFrame, sourceStartFrame, sourceFramePhase, durationFrames
        case playbackRate, isReversed, isHoldFrame, sourceDurationFrames
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        mediaID = try values.decode(UUID.self, forKey: .mediaID)
        trackIndex = try values.decodeIfPresent(Int.self, forKey: .trackIndex) ?? 0
        startFrame = max(try values.decodeIfPresent(Int.self, forKey: .startFrame) ?? 0, 0)
        sourceStartFrame = max(try values.decodeIfPresent(Int.self, forKey: .sourceStartFrame) ?? 0, 0)
        let decodedPhase = try values.decodeIfPresent(Double.self, forKey: .sourceFramePhase) ?? 0
        sourceFramePhase = decodedPhase.isFinite ? min(max(decodedPhase, -0.5), 0.5) : 0
        durationFrames = max(try values.decodeIfPresent(Int.self, forKey: .durationFrames) ?? 1, 1)
        let decodedRate = try values.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 1
        playbackRate = decodedRate.isFinite ? min(max(decodedRate, 0.05), 16) : 1
        isReversed = try values.decodeIfPresent(Bool.self, forKey: .isReversed)
        isHoldFrame = try values.decodeIfPresent(Bool.self, forKey: .isHoldFrame)
        sourceDurationFrames = try values.decodeIfPresent(Int.self, forKey: .sourceDurationFrames).map { max($0, 1) }
    }

    func sourceFrame(atDestinationOffset offset: Int) -> Int? {
        guard offset >= 0 else { return nil }
        return sourceFrame(atSignedDestinationOffset: offset)
    }

    func sourcePosition(atSignedDestinationOffset offset: Int) -> (frame: Int, phase: Double)? {
        guard sourceStartFrame >= 0, sourceFramePhase.isFinite else { return nil }
        if holdsSourceFrame {
            guard sourceDurationFrames.map({ sourceStartFrame < $0 }) ?? true else { return nil }
            return (sourceStartFrame, 0)
        }
        guard playbackRate.isFinite, playbackRate > 0 else { return nil }
        let scaledOffset = Double(offset) * safePlaybackRate
        guard scaledOffset.isFinite else { return nil }
        let direction = reversesPlayback ? -1.0 : 1.0
        let exactSourcePosition = Double(sourceStartFrame) + sourceFramePhase + direction * scaledOffset
        guard exactSourcePosition.isFinite else { return nil }
        let roundedSourcePosition = exactSourcePosition.rounded()
        guard roundedSourcePosition >= 0,
              roundedSourcePosition < Double(Int.max) else { return nil }
        let frame = Int(roundedSourcePosition)
        guard sourceDurationFrames.map({ frame < $0 }) ?? true else { return nil }
        return (frame, exactSourcePosition - roundedSourcePosition)
    }

    func sourceFrame(atSignedDestinationOffset offset: Int) -> Int? {
        sourcePosition(atSignedDestinationOffset: offset)?.frame
    }

    var maximumLeadingExtensionFrames: Int {
        guard startFrame > 0 else { return 0 }
        if reversesPlayback, !holdsSourceFrame, sourceDurationFrames == nil { return 0 }

        var lower = 0
        var upper = startFrame
        while lower < upper {
            let distance = upper - lower
            let midpoint = lower + distance / 2 + distance % 2
            if sourceFrame(atSignedDestinationOffset: -midpoint) != nil {
                lower = midpoint
            } else {
                upper = midpoint - 1
            }
        }
        return lower
    }

    var minimumStartFrame: Int {
        max(startFrame - maximumLeadingExtensionFrames, 0)
    }

    var maximumEndFrame: Int {
        let (end, overflow) = startFrame.addingReportingOverflow(maximumSourceBoundedDurationFrames)
        return overflow ? Int.max : end
    }

    var maximumPlayableDurationFrames: Int {
        var lower = 0
        var upper = max(durationFrames, 0)
        while lower < upper {
            let midpoint = lower + (upper - lower) / 2
            if sourceFrame(atDestinationOffset: midpoint) != nil {
                lower = midpoint + 1
            } else {
                upper = midpoint
            }
        }
        return lower
    }

    var maximumSourceBoundedDurationFrames: Int {
        if holdsSourceFrame {
            guard sourceFrame(atDestinationOffset: 0) != nil else { return 0 }
            return Int.max - max(startFrame, 0)
        }
        guard playbackRate.isFinite, playbackRate > 0 else { return 0 }

        let availableSourceFrames: Int
        if reversesPlayback {
            if let sourceDurationFrames, sourceStartFrame >= sourceDurationFrames { return 0 }
            let (available, overflow) = sourceStartFrame.addingReportingOverflow(1)
            guard !overflow else { return 0 }
            availableSourceFrames = available
        } else {
            guard let sourceDurationFrames else { return max(durationFrames, 0) }
            guard sourceStartFrame < sourceDurationFrames else { return 0 }
            availableSourceFrames = sourceDurationFrames - sourceStartFrame
        }

        guard availableSourceFrames > 0 else { return 0 }
        let estimate = ceil(Double(availableSourceFrames) / safePlaybackRate) + 2
        guard estimate.isFinite, estimate < Double(Int.max) else { return 0 }
        var boundedClip = self
        boundedClip.durationFrames = max(Int(estimate), 1)
        return boundedClip.maximumPlayableDurationFrames
    }

    init(
        id: UUID = UUID(),
        mediaID: UUID,
        trackIndex: Int,
        startFrame: Int = 0,
        sourceStartFrame: Int = 0,
        sourceFramePhase: Double = 0,
        durationFrames: Int,
        playbackRate: Double = 1,
        isReversed: Bool = false,
        isHoldFrame: Bool = false,
        sourceDurationFrames: Int? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.trackIndex = trackIndex
        self.startFrame = max(startFrame, 0)
        self.sourceStartFrame = max(sourceStartFrame, 0)
        self.sourceFramePhase = sourceFramePhase.isFinite ? min(max(sourceFramePhase, -0.5), 0.5) : 0
        self.durationFrames = max(durationFrames, 1)
        self.playbackRate = playbackRate.isFinite ? min(max(playbackRate, 0.05), 16) : 1
        self.isReversed = isReversed ? true : nil
        self.isHoldFrame = isHoldFrame ? true : nil
        self.sourceDurationFrames = sourceDurationFrames.map { max($0, 1) }
    }
}

struct TimelineMarker: Codable, Identifiable, Equatable {
    var id: UUID
    var frame: Int
    var title: String
    var color: String

    var positionInFrames: Int { frame }

    init(id: UUID = UUID(), frame: Int, title: String = "", color: String = "Orange") {
        self.id = id
        self.frame = max(frame, 0)
        self.title = title
        self.color = color
    }

    func timeSeconds(frameRate: Int) -> Double {
        TimelineTimebase.seconds(for: frame, frameRate: frameRate)
    }
}

enum TimelineTimebase {
    static func normalizedFrameRate(_ frameRate: Int) -> Int {
        min(max(frameRate, 1), 240)
    }

    static func frame(for seconds: Double, frameRate: Int) -> Int {
        guard seconds.isFinite else { return 0 }
        let scaledFrame = max(seconds, 0) * Double(normalizedFrameRate(frameRate))
        guard scaledFrame.isFinite, scaledFrame < Double(Int.max) else { return Int.max }
        return max(Int(scaledFrame.rounded()), 0)
    }

    static func seconds(for frame: Int, frameRate: Int) -> Double {
        Double(max(frame, 0)) / Double(normalizedFrameRate(frameRate))
    }

    static func timecode(for frame: Int, frameRate: Int) -> String {
        let fps = normalizedFrameRate(frameRate)
        let safeFrame = max(frame, 0)
        let totalSeconds = safeFrame / fps
        return String(format: "%02d:%02d:%02d:%02d", totalSeconds / 3600, (totalSeconds / 60) % 60, totalSeconds % 60, safeFrame % fps)
    }
}

/// Legacy easing names are retained only for decoding and source compatibility.
/// New animation data is represented by per-dimension temporal handles.
enum TimelineInterpolation: String, Codable, CaseIterable {
    case hold
    case linear
    case easeIn
    case easeOut
    case easeInOut
}

enum TimelineSpatialBezierMode: String, Codable, CaseIterable, Identifiable {
    case linear
    case independent
    case continuous
    case auto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .linear: return "Linear"
        case .independent: return "Bezier"
        case .continuous: return "Continuous Bezier"
        case .auto: return "Auto Bezier"
        }
    }
}

enum TimelineTemporalBezierMode: String, Codable, CaseIterable, Identifiable {
    case independent
    case continuous
    case auto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .independent: return "Independent"
        case .continuous: return "Continuous"
        case .auto: return "Auto Bezier"
        }
    }
}

enum TimelineEasingPreset: String, Codable, CaseIterable, Identifiable {
    case custom
    case hold
    case linear
    case easeIn
    case easeOut
    case easeInOut
    case bounce
    case elastic
    case back
    case steps
    case cyclic
    case random
    case spring

    var id: String { rawValue }

    var title: String {
        switch self {
        case .custom: return "Custom Bezier"
        case .hold: return "Hold"
        case .linear: return "Linear"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        case .easeInOut: return "Ease In-Out"
        case .bounce: return "Bounce"
        case .elastic: return "Elastic"
        case .back: return "Back / Overshoot"
        case .steps: return "Steps"
        case .cyclic: return "Cyclic"
        case .random: return "Random"
        case .spring: return "Spring"
        }
    }
}

enum TimelineKeyframeValueKind: String, Codable {
    case scalar
    case vector2
    case vector3
    case vector4
    case components
}

enum TimelineKeyframeValue: Equatable {
    case scalar(Double)
    case vector2(Double, Double)
    case vector3(Double, Double, Double)
    case vector4(Double, Double, Double, Double)
    case components([Double])

    init(property: String, components: [Double]) {
        switch (property, components.count) {
        case ("position", 2), ("anchor", 2), ("scale", 2), ("skew", 2):
            self = .vector2(components[0], components[1])
        case (_, 1):
            self = .scalar(components[0])
        case (_, 2):
            self = .vector2(components[0], components[1])
        case (_, 3):
            self = .vector3(components[0], components[1], components[2])
        case (_, 4):
            self = .vector4(components[0], components[1], components[2], components[3])
        default:
            self = .components(components)
        }
    }

    var components: [Double] {
        switch self {
        case .scalar(let value): return [value]
        case .vector2(let x, let y): return [x, y]
        case .vector3(let x, let y, let z): return [x, y, z]
        case .vector4(let x, let y, let z, let w): return [x, y, z, w]
        case .components(let values): return values
        }
    }

    var kind: TimelineKeyframeValueKind {
        switch self {
        case .scalar: return .scalar
        case .vector2: return .vector2
        case .vector3: return .vector3
        case .vector4: return .vector4
        case .components: return .components
        }
    }
}

struct TimelineKeyframe: Codable, Identifiable, Equatable {
    var id: UUID
    var frame: Int
    var property: String
    var values: [Double]
    var typedValue: TimelineKeyframeValue {
        get { TimelineKeyframeValue(property: property, components: values) }
        set { values = newValue.components.map { $0.isFinite ? $0 : 0 } }
    }
    var valueKind: TimelineKeyframeValueKind { typedValue.kind }
    var easeInSpeed: [Double]
    var easeInInfluence: [Double]
    var easeOutSpeed: [Double]
    var easeOutInfluence: [Double]
    var isHold: Bool
    var legacyInterpolation: TimelineInterpolation?
    var easingPreset: TimelineEasingPreset?
    var isRoving: Bool?
    var spatialInTangent: [Double]?
    var spatialOutTangent: [Double]?
    var spatialBezierMode: TimelineSpatialBezierMode?
    var temporalBezierMode: TimelineTemporalBezierMode?
    var spatialEaseInSpeed: Double?
    var spatialEaseInInfluence: Double?
    var spatialEaseOutSpeed: Double?
    var spatialEaseOutInfluence: Double?

    /// Compatibility adapter for older call sites and v1 project data.
    /// The renderer evaluates the handle arrays, never this enum.
    var interpolation: TimelineInterpolation {
        get { legacyInterpolation ?? (isHold ? .hold : .linear) }
        set {
            legacyInterpolation = newValue
            isHold = newValue == .hold
            easingPreset = nil
            easeInSpeed = []
            easeInInfluence = []
            easeOutSpeed = []
            easeOutInfluence = []
            spatialEaseInSpeed = nil
            spatialEaseInInfluence = nil
            spatialEaseOutSpeed = nil
            spatialEaseOutInfluence = nil
        }
    }

    init(
        id: UUID = UUID(),
        frame: Int,
        property: String,
        values: [Double],
        interpolation: TimelineInterpolation = .linear,
        easeInSpeed: [Double] = [],
        easeInInfluence: [Double] = [],
        easeOutSpeed: [Double] = [],
        easeOutInfluence: [Double] = [],
        isHold: Bool = false,
        easingPreset: TimelineEasingPreset? = nil,
        isRoving: Bool = false,
        spatialInTangent: [Double]? = nil,
        spatialOutTangent: [Double]? = nil,
        spatialBezierMode: TimelineSpatialBezierMode? = nil,
        temporalBezierMode: TimelineTemporalBezierMode? = nil,
        spatialEaseInSpeed: Double? = nil,
        spatialEaseInInfluence: Double? = nil,
        spatialEaseOutSpeed: Double? = nil,
        spatialEaseOutInfluence: Double? = nil
    ) {
        self.id = id
        self.frame = max(frame, 0)
        self.property = property
        self.values = values.map { $0.isFinite ? $0 : 0 }
        self.easeInSpeed = Self.finiteValues(easeInSpeed)
        self.easeInInfluence = Self.normalizedInfluences(easeInInfluence)
        self.easeOutSpeed = Self.finiteValues(easeOutSpeed)
        self.easeOutInfluence = Self.normalizedInfluences(easeOutInfluence)
        self.isHold = isHold || interpolation == .hold
        self.legacyInterpolation = interpolation
        self.easingPreset = easingPreset
        self.isRoving = isRoving ? true : nil
        self.spatialInTangent = spatialInTangent.map(Self.finiteValues)
        self.spatialOutTangent = spatialOutTangent.map(Self.finiteValues)
        self.spatialBezierMode = spatialBezierMode
        self.temporalBezierMode = temporalBezierMode
        self.spatialEaseInSpeed = spatialEaseInSpeed.flatMap { $0.isFinite ? $0 : nil }
        self.spatialEaseInInfluence = spatialEaseInInfluence.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        self.spatialEaseOutSpeed = spatialEaseOutSpeed.flatMap { $0.isFinite ? $0 : nil }
        self.spatialEaseOutInfluence = spatialEaseOutInfluence.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        if !easeInSpeed.isEmpty || !easeInInfluence.isEmpty || !easeOutSpeed.isEmpty || !easeOutInfluence.isEmpty
            || spatialEaseInSpeed != nil || spatialEaseInInfluence != nil
            || spatialEaseOutSpeed != nil || spatialEaseOutInfluence != nil {
            self.legacyInterpolation = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, frame, property, values, valueKind, interpolation
        case easeInSpeed, easeInInfluence, easeOutSpeed, easeOutInfluence, isHold
        case easingPreset, isRoving, spatialInTangent, spatialOutTangent, spatialBezierMode, temporalBezierMode
        case spatialEaseInSpeed, spatialEaseInInfluence, spatialEaseOutSpeed, spatialEaseOutInfluence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        frame = max(try container.decodeIfPresent(Int.self, forKey: .frame) ?? 0, 0)
        property = try container.decodeIfPresent(String.self, forKey: .property) ?? ""
        values = Self.finiteValues(try container.decodeIfPresent([Double].self, forKey: .values) ?? [])
        easeInSpeed = Self.finiteValues(try container.decodeIfPresent([Double].self, forKey: .easeInSpeed) ?? [])
        easeInInfluence = Self.normalizedInfluences(try container.decodeIfPresent([Double].self, forKey: .easeInInfluence) ?? [])
        easeOutSpeed = Self.finiteValues(try container.decodeIfPresent([Double].self, forKey: .easeOutSpeed) ?? [])
        easeOutInfluence = Self.normalizedInfluences(try container.decodeIfPresent([Double].self, forKey: .easeOutInfluence) ?? [])
        isHold = try container.decodeIfPresent(Bool.self, forKey: .isHold) ?? false
        legacyInterpolation = try container.decodeIfPresent(TimelineInterpolation.self, forKey: .interpolation)
        easingPreset = try container.decodeIfPresent(TimelineEasingPreset.self, forKey: .easingPreset)
        isRoving = try container.decodeIfPresent(Bool.self, forKey: .isRoving)
        spatialInTangent = Self.finiteValues(try container.decodeIfPresent([Double].self, forKey: .spatialInTangent) ?? [])
        spatialOutTangent = Self.finiteValues(try container.decodeIfPresent([Double].self, forKey: .spatialOutTangent) ?? [])
        spatialBezierMode = try container.decodeIfPresent(TimelineSpatialBezierMode.self, forKey: .spatialBezierMode)
        temporalBezierMode = try container.decodeIfPresent(TimelineTemporalBezierMode.self, forKey: .temporalBezierMode)
        spatialEaseInSpeed = try container.decodeIfPresent(Double.self, forKey: .spatialEaseInSpeed).flatMap { $0.isFinite ? $0 : nil }
        spatialEaseInInfluence = try container.decodeIfPresent(Double.self, forKey: .spatialEaseInInfluence).flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        spatialEaseOutSpeed = try container.decodeIfPresent(Double.self, forKey: .spatialEaseOutSpeed).flatMap { $0.isFinite ? $0 : nil }
        spatialEaseOutInfluence = try container.decodeIfPresent(Double.self, forKey: .spatialEaseOutInfluence).flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        if spatialInTangent?.isEmpty == true { spatialInTangent = nil }
        if spatialOutTangent?.isEmpty == true { spatialOutTangent = nil }
        if legacyInterpolation == .hold {
            isHold = true
        } else if !easeInSpeed.isEmpty || !easeInInfluence.isEmpty || !easeOutSpeed.isEmpty || !easeOutInfluence.isEmpty
            || spatialEaseInSpeed != nil || spatialEaseInInfluence != nil
            || spatialEaseOutSpeed != nil || spatialEaseOutInfluence != nil {
            legacyInterpolation = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(frame, forKey: .frame)
        try container.encode(property, forKey: .property)
        try container.encode(values, forKey: .values)
        try container.encode(valueKind, forKey: .valueKind)
        try container.encodeIfPresent(legacyInterpolation ?? (isHold ? .hold : nil), forKey: .interpolation)
        try container.encodeIfPresent(easeInSpeed.isEmpty ? nil : easeInSpeed, forKey: .easeInSpeed)
        try container.encodeIfPresent(easeInInfluence.isEmpty ? nil : easeInInfluence, forKey: .easeInInfluence)
        try container.encodeIfPresent(easeOutSpeed.isEmpty ? nil : easeOutSpeed, forKey: .easeOutSpeed)
        try container.encodeIfPresent(easeOutInfluence.isEmpty ? nil : easeOutInfluence, forKey: .easeOutInfluence)
        try container.encodeIfPresent(isHold ? true : nil, forKey: .isHold)
        try container.encodeIfPresent(easingPreset, forKey: .easingPreset)
        try container.encodeIfPresent(isRoving, forKey: .isRoving)
        try container.encodeIfPresent(spatialInTangent, forKey: .spatialInTangent)
        try container.encodeIfPresent(spatialOutTangent, forKey: .spatialOutTangent)
        try container.encodeIfPresent(spatialBezierMode, forKey: .spatialBezierMode)
        try container.encodeIfPresent(temporalBezierMode, forKey: .temporalBezierMode)
        try container.encodeIfPresent(spatialEaseInSpeed, forKey: .spatialEaseInSpeed)
        try container.encodeIfPresent(spatialEaseInInfluence, forKey: .spatialEaseInInfluence)
        try container.encodeIfPresent(spatialEaseOutSpeed, forKey: .spatialEaseOutSpeed)
        try container.encodeIfPresent(spatialEaseOutInfluence, forKey: .spatialEaseOutInfluence)
    }

    mutating func setEase(
        dimension: Int,
        incomingSpeed: Double? = nil,
        incomingInfluence: Double? = nil,
        outgoingSpeed: Double? = nil,
        outgoingInfluence: Double? = nil
    ) {
        guard dimension >= 0 else { return }
        func assign(_ array: inout [Double], _ value: Double?) {
            guard let value, value.isFinite else { return }
            if array.count <= dimension { array.append(contentsOf: repeatElement(0, count: dimension + 1 - array.count)) }
            array[dimension] = value
        }
        assign(&easeInSpeed, incomingSpeed)
        assign(&easeInInfluence, incomingInfluence.map { min(max($0, 0), 1) })
        assign(&easeOutSpeed, outgoingSpeed)
        assign(&easeOutInfluence, outgoingInfluence.map { min(max($0, 0), 1) })
        isHold = false
        easingPreset = nil
        legacyInterpolation = nil
        temporalBezierMode = .independent
        spatialEaseInSpeed = nil
        spatialEaseInInfluence = nil
        spatialEaseOutSpeed = nil
        spatialEaseOutInfluence = nil
    }

    mutating func setSpatialEase(
        incomingSpeed: Double? = nil,
        incomingInfluence: Double? = nil,
        outgoingSpeed: Double? = nil,
        outgoingInfluence: Double? = nil
    ) {
        if let incomingSpeed, incomingSpeed.isFinite { spatialEaseInSpeed = incomingSpeed }
        if let incomingInfluence, incomingInfluence.isFinite { spatialEaseInInfluence = min(max(incomingInfluence, 0), 1) }
        if let outgoingSpeed, outgoingSpeed.isFinite { spatialEaseOutSpeed = outgoingSpeed }
        if let outgoingInfluence, outgoingInfluence.isFinite { spatialEaseOutInfluence = min(max(outgoingInfluence, 0), 1) }
        isHold = false
        easingPreset = nil
        legacyInterpolation = nil
    }

    private static func finiteValues(_ values: [Double]) -> [Double] {
        values.map { $0.isFinite ? $0 : 0 }
    }

    private static func normalizedInfluences(_ values: [Double]) -> [Double] {
        values.map { $0.isFinite ? min(max($0, 0), 1) : 1.0 / 3.0 }
    }
}

struct TimelineTransform: Codable, Equatable {
    var anchorX: Double = 0.5
    var anchorY: Double = 0.5
    var positionX: Double = 0
    var positionY: Double = 0
    var scaleX: Double = 100
    var scaleY: Double = 100
    var rotation: Double = 0
    var opacity: Double = 100
    var skewX: Double = 0
    var skewY: Double = 0

    private enum CodingKeys: String, CodingKey {
        case anchorX, anchorY, positionX, positionY, scaleX, scaleY, rotation, opacity, skewX, skewY
    }

    init(
        anchorX: Double = 0.5,
        anchorY: Double = 0.5,
        positionX: Double = 0,
        positionY: Double = 0,
        scaleX: Double = 100,
        scaleY: Double = 100,
        rotation: Double = 0,
        opacity: Double = 100,
        skewX: Double = 0,
        skewY: Double = 0
    ) {
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.positionX = positionX
        self.positionY = positionY
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.rotation = rotation
        self.opacity = opacity
        self.skewX = skewX
        self.skewY = skewY
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys, fallback: Double) throws -> Double {
            let decoded = try container.decodeIfPresent(Double.self, forKey: key) ?? fallback
            return decoded.isFinite ? decoded : fallback
        }
        anchorX = try value(.anchorX, fallback: 0.5)
        anchorY = try value(.anchorY, fallback: 0.5)
        positionX = try value(.positionX, fallback: 0)
        positionY = try value(.positionY, fallback: 0)
        scaleX = try value(.scaleX, fallback: 100)
        scaleY = try value(.scaleY, fallback: 100)
        rotation = try value(.rotation, fallback: 0)
        opacity = try value(.opacity, fallback: 100)
        skewX = try value(.skewX, fallback: 0)
        skewY = try value(.skewY, fallback: 0)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(anchorX, forKey: .anchorX)
        try container.encode(anchorY, forKey: .anchorY)
        try container.encode(positionX, forKey: .positionX)
        try container.encode(positionY, forKey: .positionY)
        try container.encode(scaleX, forKey: .scaleX)
        try container.encode(scaleY, forKey: .scaleY)
        try container.encode(rotation, forKey: .rotation)
        try container.encode(opacity, forKey: .opacity)
        try container.encode(skewX, forKey: .skewX)
        try container.encode(skewY, forKey: .skewY)
    }

    static let identity = TimelineTransform()
}

enum TimelineShapeKind: String, Codable, CaseIterable, Identifiable {
    case rectangle
    case roundedRectangle
    case ellipse
    case triangle
    case rightTriangle
    case diamond
    case pentagon
    case hexagon
    case octagon
    case star
    case starburst
    case heart
    case arrow
    case chevron
    case cross
    case plus
    case ring
    case line
    case speechBubble
    case trapezoid
    case parallelogram
    case polygon
    case path

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangle: return "Rectangle"
        case .roundedRectangle: return "Rounded Rectangle"
        case .ellipse: return "Ellipse"
        case .triangle: return "Triangle"
        case .rightTriangle: return "Right Triangle"
        case .diamond: return "Diamond"
        case .pentagon: return "Pentagon"
        case .hexagon: return "Hexagon"
        case .octagon: return "Octagon"
        case .star: return "Star"
        case .starburst: return "Starburst"
        case .heart: return "Heart"
        case .arrow: return "Arrow"
        case .chevron: return "Chevron"
        case .cross: return "Cross"
        case .plus: return "Plus"
        case .ring: return "Ring"
        case .line: return "Line"
        case .speechBubble: return "Speech Bubble"
        case .trapezoid: return "Trapezoid"
        case .parallelogram: return "Parallelogram"
        case .polygon: return "Polygon"
        case .path: return "Path"
        }
    }

    var defaultPoints: [[Double]] {
        func regular(_ count: Int, radius: Double = 0.48, rotation: Double = -.pi / 2) -> [[Double]] {
            (0..<count).map { index in
                let angle = Double(index) * 2 * .pi / Double(count) + rotation
                return [0.5 + cos(angle) * radius, 0.5 + sin(angle) * radius]
            }
        }
        switch self {
        case .triangle: return [[0.5, 0.02], [0.98, 0.96], [0.02, 0.96]]
        case .rightTriangle: return [[0.04, 0.04], [0.04, 0.96], [0.96, 0.96]]
        case .diamond: return [[0.5, 0.02], [0.98, 0.5], [0.5, 0.98], [0.02, 0.5]]
        case .pentagon: return regular(5)
        case .hexagon, .polygon: return regular(6)
        case .octagon: return regular(8)
        case .star:
            return (0..<10).map { index in
                let angle = Double(index) * .pi / 5 - .pi / 2
                let radius = index.isMultiple(of: 2) ? 0.49 : 0.21
                return [0.5 + cos(angle) * radius, 0.5 + sin(angle) * radius]
            }
        case .starburst:
            return (0..<24).map { index in
                let angle = Double(index) * .pi / 12 - .pi / 2
                let radius = index.isMultiple(of: 2) ? 0.49 : 0.32
                return [0.5 + cos(angle) * radius, 0.5 + sin(angle) * radius]
            }
        case .heart: return [[0.5, 0.92], [0.08, 0.52], [0.05, 0.28], [0.18, 0.08], [0.36, 0.08], [0.5, 0.27], [0.64, 0.08], [0.82, 0.08], [0.95, 0.28], [0.92, 0.52]]
        case .arrow: return [[0.5, 0.02], [0.98, 0.48], [0.68, 0.48], [0.68, 0.98], [0.32, 0.98], [0.32, 0.48], [0.02, 0.48]]
        case .chevron: return [[0.12, 0.02], [0.58, 0.02], [0.98, 0.5], [0.58, 0.98], [0.12, 0.98], [0.52, 0.5]]
        case .cross, .plus: return [[0.38, 0.02], [0.62, 0.02], [0.62, 0.38], [0.98, 0.38], [0.98, 0.62], [0.62, 0.62], [0.62, 0.98], [0.38, 0.98], [0.38, 0.62], [0.02, 0.62], [0.02, 0.38], [0.38, 0.38]]
        case .speechBubble: return [[0.08, 0.08], [0.92, 0.08], [0.92, 0.72], [0.58, 0.72], [0.38, 0.98], [0.38, 0.72], [0.08, 0.72]]
        case .trapezoid: return [[0.25, 0.04], [0.75, 0.04], [0.98, 0.96], [0.02, 0.96]]
        case .parallelogram: return [[0.25, 0.04], [0.98, 0.04], [0.75, 0.96], [0.02, 0.96]]
        case .rectangle, .roundedRectangle, .ellipse, .ring, .line, .path: return regular(6)
        }
    }

    var symbol: String {
        switch self {
        case .rectangle: return "square"
        case .roundedRectangle: return "rectangle.roundedtop"
        case .ellipse: return "circle"
        case .triangle: return "triangle"
        case .rightTriangle: return "triangle.lefthalf.filled"
        case .diamond: return "diamond"
        case .pentagon: return "pentagon"
        case .hexagon: return "hexagon"
        case .octagon: return "octagon"
        case .star: return "star"
        case .starburst: return "sun.max"
        case .heart: return "heart"
        case .arrow: return "arrow.up"
        case .chevron: return "chevron.right"
        case .cross, .plus: return "plus"
        case .ring: return "circle"
        case .line: return "line.diagonal"
        case .speechBubble: return "bubble.left"
        case .trapezoid: return "trapezoid.and.line.vertical"
        case .parallelogram: return "parallelogram"
        case .polygon, .path: return "point.topleft.down.to.point.bottomright.curvepath"
        }
    }
}

enum TimelineShapeOperatorKind: String, Codable, CaseIterable {
    case trimPaths
}

struct TimelineShapeOperator: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: TimelineShapeOperatorKind
    var isEnabled: Bool
    var startPercent: Double
    var endPercent: Double
    var offsetPercent: Double
    var keyframes: [TimelineKeyframe]?

    init(
        id: UUID = UUID(),
        kind: TimelineShapeOperatorKind = .trimPaths,
        isEnabled: Bool = true,
        startPercent: Double = 0,
        endPercent: Double = 100,
        offsetPercent: Double = 0,
        keyframes: [TimelineKeyframe] = []
    ) {
        self.id = id
        self.kind = kind
        self.isEnabled = isEnabled
        self.startPercent = Self.percent(startPercent)
        self.endPercent = Self.percent(endPercent)
        self.offsetPercent = offsetPercent.isFinite ? offsetPercent.truncatingRemainder(dividingBy: 100) : 0
        self.keyframes = keyframes.isEmpty ? nil : keyframes.sorted { $0.frame < $1.frame }
    }

    private static func percent(_ value: Double) -> Double {
        min(max(value.isFinite ? value : 0, 0), 100)
    }
}

struct TimelineShape: Codable, Equatable {
    var kind: TimelineShapeKind
    var width: Double
    var height: Double
    var fillHex: String
    var strokeHex: String?
    var strokeWidth: Double
    var cornerRadius: Double
    var points: [[Double]]
    var operators: [TimelineShapeOperator]?

    init(
        kind: TimelineShapeKind,
        width: Double = 400,
        height: Double = 400,
        fillHex: String = "#3185FF",
        strokeHex: String? = nil,
        strokeWidth: Double = 0,
        cornerRadius: Double = 24,
        points: [[Double]] = [],
        operators: [TimelineShapeOperator] = []
    ) {
        self.kind = kind
        self.width = max(width, 1)
        self.height = max(height, 1)
        self.fillHex = fillHex
        self.strokeHex = strokeHex
        self.strokeWidth = max(strokeWidth, 0)
        self.cornerRadius = max(cornerRadius, 0)
        self.points = points.filter { $0.count >= 2 && $0.allSatisfy(\.isFinite) }
        self.operators = operators.isEmpty ? nil : operators
    }
}

enum TimelineTextRangeUnits: String, Codable, CaseIterable {
    case percentage
    case characters
}

struct TimelineTextRangeSelector: Codable, Equatable {
    var start: Double
    var end: Double
    var offset: Double
    var units: TimelineTextRangeUnits

    init(start: Double = 0, end: Double = 100, offset: Double = 0, units: TimelineTextRangeUnits = .percentage) {
        self.start = start.isFinite ? start : 0
        self.end = end.isFinite ? end : 100
        self.offset = offset.isFinite ? offset : 0
        self.units = units
    }

    func amount(atCharacterIndex characterIndex: Int, characterCount: Int) -> Double {
        guard characterCount > 0, characterIndex >= 0, characterIndex < characterCount else { return 0 }
        switch units {
        case .percentage:
            let span = end - start
            if span >= 100 { return 1 }
            if span <= -100 || span == 0 { return 0 }
            func wrap(_ value: Double) -> Double {
                let remainder = value.truncatingRemainder(dividingBy: 100)
                return remainder < 0 ? remainder + 100 : remainder
            }
            let position = (Double(characterIndex) + 0.5) / Double(characterCount) * 100
            let wrappedStart = wrap(start + offset)
            let wrappedEnd = wrap(end + offset)
            if wrappedStart <= wrappedEnd {
                return position >= wrappedStart && position < wrappedEnd ? 1 : 0
            }
            return position >= wrappedStart || position < wrappedEnd ? 1 : 0
        case .characters:
            let count = Double(characterCount)
            let lower = min(max(start + offset, 0), count)
            let upper = min(max(end + offset, 0), count)
            guard upper > lower else { return 0 }
            let position = Double(characterIndex)
            return position >= lower && position < upper ? 1 : 0
        }
    }
}

struct TimelineTextAnimator: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var rangeSelector: TimelineTextRangeSelector
    var opacity: Double
    var positionX: Double
    var positionY: Double
    var scaleX: Double
    var scaleY: Double
    var tracking: Double
    var keyframes: [TimelineKeyframe]?

    init(
        id: UUID = UUID(),
        name: String = "Animator",
        isEnabled: Bool = true,
        rangeSelector: TimelineTextRangeSelector = TimelineTextRangeSelector(),
        opacity: Double = 100,
        positionX: Double = 0,
        positionY: Double = 0,
        scaleX: Double = 100,
        scaleY: Double = 100,
        tracking: Double = 0,
        keyframes: [TimelineKeyframe] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.rangeSelector = rangeSelector
        self.opacity = min(max(opacity.isFinite ? opacity : 100, 0), 100)
        self.positionX = positionX.isFinite ? positionX : 0
        self.positionY = positionY.isFinite ? positionY : 0
        self.scaleX = min(max(scaleX.isFinite ? scaleX : 100, 0), 500)
        self.scaleY = min(max(scaleY.isFinite ? scaleY : 100, 0), 500)
        self.tracking = tracking.isFinite ? tracking : 0
        self.keyframes = keyframes.isEmpty ? nil : keyframes.sorted { $0.frame < $1.frame }
    }
}

enum TimelineLayerSource: String, Codable {
    case media
    case shape
    case text
    case precomposition
    case null
    case adjustment
    case group
    case camera
}

enum TimelineEffectKind: String, Codable, CaseIterable, Identifiable {
    case radialBlur
    case gaussianBlur
    case brightnessContrast
    case saturation
    case vignette
    case hueShift
    case colorInvert

    var id: String { rawValue }

    var builtInPackageID: String {
        let slug = rawValue.replacingOccurrences(
            of: "([a-z0-9])([A-Z])",
            with: "$1-$2",
            options: .regularExpression
        ).lowercased()
        return "com.flow.builtin.\(slug)"
    }

    var title: String {
        switch self {
        case .radialBlur: return "Radial Blur"
        case .gaussianBlur: return "Gaussian Blur"
        case .brightnessContrast: return "Brightness & Contrast"
        case .saturation: return "Saturation"
        case .vignette: return "Vignette"
        case .hueShift: return "Hue/Saturation"
        case .colorInvert: return "Invert"
        }
    }

    var categoryGroup: TimelineEffectCategory {
        switch self {
        case .radialBlur, .gaussianBlur: return .blurAndSharpen
        case .colorInvert: return .channel
        case .vignette: return .stylize
        case .brightnessContrast, .saturation, .hueShift: return .colorCorrection
        }
    }

    var category: String { categoryGroup.rawValue }

    var symbol: String {
        switch self {
        case .radialBlur: return "camera.filters"
        case .gaussianBlur: return "drop.halffull"
        case .brightnessContrast: return "sun.max"
        case .saturation: return "slider.horizontal.3"
        case .vignette: return "circle.dashed"
        case .hueShift: return "paintpalette"
        case .colorInvert: return "circle.lefthalf.filled"
        }
    }

    var defaultParameters: [String: Double] {
        switch self {
        case .radialBlur: return ["radius": 18]
        case .gaussianBlur: return ["radius": 8]
        case .brightnessContrast: return ["brightness": 0, "contrast": 1]
        case .saturation: return ["saturation": 1]
        case .vignette: return ["intensity": 0.7, "radius": 1.2]
        case .hueShift: return ["angle": 0]
        case .colorInvert: return [:]
        }
    }

    var parameterDefinitions: [EffectParameterDefinition] {
        switch self {
        case .radialBlur: return [.init(key: "radius", title: "Amount", range: 0...100, step: 1, suffix: "")]
        case .gaussianBlur: return [.init(key: "radius", title: "Blurriness", range: 0...80, step: 0.5, suffix: " px")]
        case .brightnessContrast:
            return [.init(key: "brightness", title: "Brightness", range: -1...1, step: 0.01, suffix: ""),
                    .init(key: "contrast", title: "Contrast", range: 0...3, step: 0.01, suffix: "")]
        case .saturation: return [.init(key: "saturation", title: "Saturation", range: 0...2, step: 0.01, suffix: "")]
        case .vignette:
            return [.init(key: "intensity", title: "Intensity", range: 0...2, step: 0.01, suffix: ""),
                    .init(key: "radius", title: "Radius", range: 0...3, step: 0.01, suffix: "")]
        case .hueShift: return [.init(key: "angle", title: "Angle", range: -180...180, step: 1, suffix: "°")]
        case .colorInvert: return []
        }
    }
}

struct EffectParameterDefinition: Identifiable {
    let key: String
    let title: String
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String
    var supportsAnimation: Bool = true
    var id: String { key }
}

struct TimelineEffect: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: TimelineEffectKind
    var isEnabled: Bool
    var parameters: [String: Double]
    var keyframes: [TimelineKeyframe]?

    init(
        id: UUID = UUID(),
        kind: TimelineEffectKind,
        isEnabled: Bool = true,
        parameters: [String: Double]? = nil,
        keyframes: [TimelineKeyframe]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.isEnabled = isEnabled
        self.parameters = parameters ?? kind.defaultParameters
        self.keyframes = keyframes?.isEmpty == true ? nil : keyframes
    }

    func evaluatedParameters(atFrame frame: Int) -> [String: Double] {
        var evaluated = kind.defaultParameters.merging(parameters) { _, supplied in supplied }
        guard let keyframes, !keyframes.isEmpty else { return evaluated }
        let animatedKeys = Set(keyframes.map(\.property))
        let allKeys = Set(evaluated.keys).union(animatedKeys)
        for key in allKeys {
            let value = evaluated[key] ?? kind.defaultParameters[key] ?? 0
            let result = TimelineGraphEngine.evaluate(
                keyframes: keyframes,
                property: key,
                at: Double(frame),
                fallback: [value]
            )
            if let first = result.first, first.isFinite {
                evaluated[key] = first
            }
        }
        return evaluated
    }
}

enum TimelineTextAlignment: String, Codable, CaseIterable, Hashable {
    case left
    case center
    case right
}

struct TimelineTextStyle: Codable, Equatable {
    var fontSize: Double = 72
    var fontFamilyName: String? = nil
    var fontPostScriptName: String? = nil
    var colorHex: String = "#FFFFFF"
    var isBold = true
    var isItalic = false
    var alignment: TimelineTextAlignment = .center
    var letterSpacing: Double = 0
    var lineSpacing: Double = 1
    var shadowEnabled = false
}

enum TimelineMatteMode: String, Codable {
    case alpha
    case alphaInverted
    case luma
    case lumaInverted
}

enum AudioEffectPackageKind: String, Codable, CaseIterable, Identifiable {
    case parametricEQ
    case reverb
    case delay

    var id: String { rawValue }

    var packageID: String {
        "com.flow.audio.\(rawValue)"
    }

    var title: String {
        switch self {
        case .parametricEQ: return "Parametric EQ"
        case .reverb: return "Reverb"
        case .delay: return "Delay"
        }
    }
}

struct AudioEffectPackage: Codable, Identifiable, Equatable {
    var id: UUID
    var packageID: String
    var packageVersion: String
    var kind: AudioEffectPackageKind
    var isEnabled: Bool
    var parameters: [String: Double]

    init(
        id: UUID = UUID(),
        kind: AudioEffectPackageKind,
        packageVersion: String = "1.0.0",
        isEnabled: Bool = true,
        parameters: [String: Double]? = nil
    ) {
        self.id = id
        self.packageID = kind.packageID
        self.packageVersion = packageVersion
        self.kind = kind
        self.isEnabled = isEnabled
        self.parameters = parameters ?? Self.defaults(for: kind)
    }

    private static func defaults(for kind: AudioEffectPackageKind) -> [String: Double] {
        switch kind {
        case .parametricEQ:
            return [
                "band1Enabled": 1, "band1Frequency": 120, "band1Bandwidth": 1, "band1BoostCut": 0,
                "band2Enabled": 1, "band2Frequency": 1_000, "band2Bandwidth": 1, "band2BoostCut": 0,
                "band3Enabled": 1, "band3Frequency": 8_000, "band3Bandwidth": 1, "band3BoostCut": 0
            ]
        case .reverb:
            return ["preset": 1, "wetDryMix": 25]
        case .delay:
            return ["delayTime": 0.35, "feedback": 20, "lowPassCutoff": 15_000, "wetDryMix": 25]
        }
    }
}

struct TimelineAudioSettings: Codable, Equatable {
    var volume: Double
    var isMuted: Bool
    var fadeInFrames: Int
    var fadeOutFrames: Int
    var volumeKeyframes: [TimelineKeyframe]?
    var effects: [AudioEffectPackage]?

    init(
        volume: Double = 1,
        isMuted: Bool = false,
        fadeInFrames: Int = 0,
        fadeOutFrames: Int = 0,
        volumeKeyframes: [TimelineKeyframe]? = nil,
        effects: [AudioEffectPackage]? = nil
    ) {
        self.volume = volume.isFinite ? min(max(volume, 0), 4) : 1
        self.isMuted = isMuted
        self.fadeInFrames = max(fadeInFrames, 0)
        self.fadeOutFrames = max(fadeOutFrames, 0)
        self.volumeKeyframes = volumeKeyframes?.isEmpty == false ? volumeKeyframes : nil
        self.effects = effects?.isEmpty == false ? effects : nil
    }
}

struct TimelinePackageEffect: Codable, Identifiable, Equatable {
    var id: UUID
    var packageID: String
    var packageVersion: String
    var isEnabled: Bool
    var parameters: [String: Double]
    var typedParameters: [String: EffectParameterValue]?
    var keyframes: [TimelineKeyframe]?

    init(
        id: UUID = UUID(),
        packageID: String,
        packageVersion: String,
        isEnabled: Bool = true,
        parameters: [String: Double] = [:],
        typedParameters: [String: EffectParameterValue]? = nil,
        keyframes: [TimelineKeyframe] = []
    ) {
        self.id = id
        self.packageID = packageID
        self.packageVersion = packageVersion
        self.isEnabled = isEnabled
        self.parameters = parameters
        self.typedParameters = typedParameters
        self.keyframes = keyframes.isEmpty ? nil : keyframes
    }
}

enum TimelineBlendMode: String, Codable, CaseIterable, Identifiable {
    case normal
    case multiply
    case screen
    case overlay
    case darken
    case lighten
    case difference
    case add

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .darken: return "Darken"
        case .lighten: return "Lighten"
        case .difference: return "Difference"
        case .add: return "Add"
        }
    }
}

struct TimelineLayerBorder: Codable, Equatable {
    var colorHex: String
    var width: Double
    var cornerRadius: Double

    init(colorHex: String = "#FFFFFF", width: Double = 2, cornerRadius: Double = 0) {
        self.colorHex = colorHex
        self.width = max(width.isFinite ? width : 0, 0)
        self.cornerRadius = max(cornerRadius.isFinite ? cornerRadius : 0, 0)
    }
}

struct TimelineLayerShadow: Codable, Equatable {
    var colorHex: String
    var opacity: Double
    var blurRadius: Double
    var offsetX: Double
    var offsetY: Double
    var isEnabled: Bool

    init(colorHex: String = "#000000", opacity: Double = 0.65, blurRadius: Double = 18, offsetX: Double = 0, offsetY: Double = 8, isEnabled: Bool = true) {
        self.colorHex = colorHex
        self.opacity = min(max(opacity.isFinite ? opacity : 0.65, 0), 1)
        self.blurRadius = max(blurRadius.isFinite ? blurRadius : 0, 0)
        self.offsetX = offsetX.isFinite ? offsetX : 0
        self.offsetY = offsetY.isFinite ? offsetY : 0
        self.isEnabled = isEnabled
    }
}

struct TimelineLayerPreset: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var transform: TimelineTransform
    var border: TimelineLayerBorder?
    var shadow: TimelineLayerShadow?
    var blendMode: TimelineBlendMode?
    var effects: [TimelineEffect]?
    var packageEffects: [TimelinePackageEffect]?
    var shape: TimelineShape?
    var textStyle: TimelineTextStyle?
    var createdAt: Date

    init(name: String, from layer: TimelineLayer) {
        self.id = UUID()
        self.name = name
        self.transform = layer.transform
        self.border = layer.border
        self.shadow = layer.shadow
        self.blendMode = layer.blendMode
        self.effects = layer.effects
        self.packageEffects = layer.packageEffects
        self.shape = layer.source == .shape ? layer.shape : nil
        self.textStyle = layer.source == .text ? layer.textStyle : nil
        self.createdAt = Date()
    }
}

enum TimelineTimeRemapInterpolation: String, Codable, CaseIterable {
    case nearest
    case frameBlend
}

struct TimelineLayer: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var trackIndex: Int
    var source: TimelineLayerSource
    var sourceMediaID: UUID?
    var precompositionID: UUID?
    var followsPrecompositionDuration: Bool?
    var shape: TimelineShape?
    var text: String?
    var clips: [TimelineClip]
    var transform: TimelineTransform
    var keyframes: [TimelineKeyframe]
    var timeRemapKeyframes: [TimelineKeyframe]?
    var timeRemapInterpolation: TimelineTimeRemapInterpolation?
    var textAnimators: [TimelineTextAnimator]?
    var startFrame: Int
    var durationFrames: Int
    var isVisible: Bool
    var isLocked: Bool
    var isSolo: Bool?
    var isShy: Bool?
    var parentLayerID: UUID?
    var matteSourceLayerID: UUID?
    var matteMode: TimelineMatteMode?
    var effects: [TimelineEffect]?
    var packageEffects: [TimelinePackageEffect]?
    var audioSettings: TimelineAudioSettings?
    var textStyle: TimelineTextStyle?
    var blendMode: TimelineBlendMode?
    var border: TimelineLayerBorder?
    var shadow: TimelineLayerShadow?

    init(
        id: UUID = UUID(),
        name: String,
        trackIndex: Int,
        source: TimelineLayerSource,
        sourceMediaID: UUID? = nil,
        precompositionID: UUID? = nil,
        followsPrecompositionDuration: Bool? = nil,
        shape: TimelineShape? = nil,
        text: String? = nil,
        clips: [TimelineClip] = [],
        transform: TimelineTransform = .identity,
        keyframes: [TimelineKeyframe] = [],
        timeRemapKeyframes: [TimelineKeyframe]? = nil,
        timeRemapInterpolation: TimelineTimeRemapInterpolation? = nil,
        textAnimators: [TimelineTextAnimator]? = nil,
        startFrame: Int = 0,
        durationFrames: Int = 900,
        isVisible: Bool = true,
        isLocked: Bool = false,
        isSolo: Bool = false,
        isShy: Bool = false,
        parentLayerID: UUID? = nil,
        matteSourceLayerID: UUID? = nil,
        matteMode: TimelineMatteMode? = nil,
        effects: [TimelineEffect]? = [],
        packageEffects: [TimelinePackageEffect]? = [],
        audioSettings: TimelineAudioSettings? = nil,
        textStyle: TimelineTextStyle? = nil,
        blendMode: TimelineBlendMode? = nil,
        border: TimelineLayerBorder? = nil,
        shadow: TimelineLayerShadow? = nil
    ) {
        self.id = id
        self.name = name
        self.trackIndex = trackIndex
        self.source = source
        self.sourceMediaID = sourceMediaID
        self.precompositionID = precompositionID
        self.followsPrecompositionDuration = followsPrecompositionDuration
        self.shape = shape
        self.text = text
        self.clips = clips
        self.transform = transform
        self.keyframes = keyframes.sorted { $0.frame < $1.frame }
        self.timeRemapKeyframes = timeRemapKeyframes?.sorted { $0.frame < $1.frame }
        self.timeRemapInterpolation = timeRemapKeyframes?.isEmpty == false ? (timeRemapInterpolation ?? .nearest) : nil
        self.textAnimators = textAnimators?.isEmpty == false ? textAnimators : nil
        self.startFrame = max(startFrame, 0)
        self.durationFrames = max(durationFrames, 1)
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.isSolo = isSolo ? true : nil
        self.isShy = isShy ? true : nil
        self.parentLayerID = parentLayerID
        self.matteSourceLayerID = matteSourceLayerID
        self.matteMode = matteMode
        self.effects = effects
        self.packageEffects = packageEffects
        self.audioSettings = audioSettings
        self.textStyle = textStyle
        self.blendMode = blendMode
        self.border = border
        self.shadow = shadow
    }

    var endFrame: Int {
        let (durationEnd, overflow) = max(startFrame, 0).addingReportingOverflow(max(durationFrames, 0))
        let baseEnd = overflow ? Int.max : durationEnd
        return max(baseEnd, clips.map(\.endFrame).max() ?? baseEnd)
    }

    var displayKeyframes: [TimelineKeyframe] {
        let builtInEffectKeyframes = (effects ?? []).flatMap { effect in
            (effect.keyframes ?? []).map { keyframe in
                var displayKeyframe = keyframe
                displayKeyframe.property = "effect:\(effect.id.uuidString):\(effect.kind.rawValue):\(keyframe.property)"
                return displayKeyframe
            }
        }
        let packageEffectKeyframes = (packageEffects ?? []).flatMap { effect in
            (effect.keyframes ?? []).map { keyframe in
                var displayKeyframe = keyframe
                displayKeyframe.property = "effect:\(effect.id.uuidString):\(effect.packageID):\(keyframe.property)"
                return displayKeyframe
            }
        }
        let remapKeyframes = (timeRemapKeyframes ?? []).map { keyframe in
            var displayKeyframe = keyframe
            displayKeyframe.property = "timeRemap:\(keyframe.property)"
            return displayKeyframe
        }
        let audioKeyframes = (audioSettings?.volumeKeyframes ?? []).map { keyframe in
            var displayKeyframe = keyframe
            displayKeyframe.property = "audio:\(keyframe.property)"
            return displayKeyframe
        }
        let animatorKeyframes = (textAnimators ?? []).flatMap { animator in
            (animator.keyframes ?? []).map { keyframe in
                var displayKeyframe = keyframe
                displayKeyframe.property = "textAnimator:\(animator.id.uuidString):\(keyframe.property)"
                return displayKeyframe
            }
        }
        let shapeKeyframes = (shape?.operators ?? []).flatMap { operation in
            (operation.keyframes ?? []).map { keyframe in
                var displayKeyframe = keyframe
                displayKeyframe.property = "shapeOperator:\(operation.id.uuidString):\(keyframe.property)"
                return displayKeyframe
            }
        }
        return TimelineKeyframeEditing.canonicalized(
            keyframes
                + builtInEffectKeyframes
                + packageEffectKeyframes
                + remapKeyframes
                + audioKeyframes
                + animatorKeyframes
                + shapeKeyframes
        )
    }

    mutating func applyDisplayKeyframes(_ inputKeyframes: [TimelineKeyframe]) {
        let displayKeyframes = TimelineKeyframeEditing.canonicalized(inputKeyframes)
        var base: [TimelineKeyframe] = []
        var remap: [TimelineKeyframe] = []
        var audio: [TimelineKeyframe] = []
        var builtInEffects: [UUID: [TimelineKeyframe]] = [:]
        var packageEffectsByID: [UUID: [TimelineKeyframe]] = [:]
        var animators: [UUID: [TimelineKeyframe]] = [:]
        var shapeOperators: [UUID: [TimelineKeyframe]] = [:]

        for displayKeyframe in displayKeyframes {
            let parts = displayKeyframe.property.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count >= 4, parts[0] == "effect",
               let effectID = UUID(uuidString: String(parts[1])) {
                var keyframe = displayKeyframe
                keyframe.property = parts.dropFirst(3).joined(separator: ":")
                if (effects ?? []).contains(where: { $0.id == effectID }) {
                    builtInEffects[effectID, default: []].append(keyframe)
                } else if (packageEffects ?? []).contains(where: { $0.id == effectID }) {
                    packageEffectsByID[effectID, default: []].append(keyframe)
                }
            } else if parts.count >= 2, parts[0] == "timeRemap" {
                var keyframe = displayKeyframe
                keyframe.property = parts.dropFirst().joined(separator: ":")
                remap.append(keyframe)
            } else if parts.count >= 2, parts[0] == "audio" {
                var keyframe = displayKeyframe
                keyframe.property = parts.dropFirst().joined(separator: ":")
                audio.append(keyframe)
            } else if parts.count >= 3, parts[0] == "textAnimator",
                      let animatorID = UUID(uuidString: String(parts[1])) {
                var keyframe = displayKeyframe
                keyframe.property = parts.dropFirst(2).joined(separator: ":")
                animators[animatorID, default: []].append(keyframe)
            } else if parts.count >= 3, parts[0] == "shapeOperator",
                      let operatorID = UUID(uuidString: String(parts[1])) {
                var keyframe = displayKeyframe
                keyframe.property = parts.dropFirst(2).joined(separator: ":")
                shapeOperators[operatorID, default: []].append(keyframe)
            } else {
                base.append(displayKeyframe)
            }
        }

        func ordered(_ values: [TimelineKeyframe]) -> [TimelineKeyframe] {
            values.sorted {
                if $0.frame != $1.frame { return $0.frame < $1.frame }
                if $0.property != $1.property { return $0.property < $1.property }
                return $0.id.uuidString < $1.id.uuidString
            }
        }

        keyframes = ordered(base)
        timeRemapKeyframes = remap.isEmpty ? nil : ordered(remap)
        timeRemapInterpolation = remap.isEmpty ? nil : (timeRemapInterpolation ?? .nearest)

        if audioSettings != nil || !audio.isEmpty {
            var settings = audioSettings ?? TimelineAudioSettings()
            settings.volumeKeyframes = audio.isEmpty ? nil : ordered(audio)
            audioSettings = settings
        }

        effects = effects?.map { effect in
            var updated = effect
            let values = builtInEffects[effect.id] ?? []
            updated.keyframes = values.isEmpty ? nil : ordered(values)
            return updated
        }
        packageEffects = packageEffects?.map { effect in
            var updated = effect
            let values = packageEffectsByID[effect.id] ?? []
            updated.keyframes = values.isEmpty ? nil : ordered(values)
            return updated
        }
        textAnimators = textAnimators?.map { animator in
            var updated = animator
            let values = animators[animator.id] ?? []
            updated.keyframes = values.isEmpty ? nil : ordered(values)
            return updated
        }
        if var updatedShape = shape {
            updatedShape.operators = updatedShape.operators?.map { operation in
                var updated = operation
                let values = shapeOperators[operation.id] ?? []
                updated.keyframes = values.isEmpty ? nil : ordered(values)
                return updated
            }
            shape = updatedShape
        }
    }

    mutating func rebaseKeyframes(from oldStartFrame: Int, to newStartFrame: Int) {
        let localFrameDelta = oldStartFrame - newStartFrame
        guard localFrameDelta != 0 else { return }

        func rebase(_ values: [TimelineKeyframe]?) -> [TimelineKeyframe]? {
            guard let values, !values.isEmpty else { return values }
            if localFrameDelta > 0 {
                let shifted = values.map { keyframe in
                    var updated = keyframe
                    updated.frame = TimelineEngine.destinationFrame(startFrame: keyframe.frame, offset: localFrameDelta)
                    return updated
                }
                return TimelineKeyframeEditing.canonicalized(shifted)
            }
            return TimelineKeyframeEditing.canonicalized(
                TimelineGraphEngine.rebasedKeyframes(values, after: -localFrameDelta)
            )
        }

        keyframes = rebase(keyframes) ?? []
        timeRemapKeyframes = rebase(timeRemapKeyframes)
        textAnimators = textAnimators?.map { animator in
            var updated = animator
            updated.keyframes = rebase(animator.keyframes)
            return updated
        }
        effects = effects?.map { effect in
            var updated = effect
            updated.keyframes = rebase(effect.keyframes)
            return updated
        }
        packageEffects = packageEffects?.map { effect in
            var updated = effect
            updated.keyframes = rebase(effect.keyframes)
            return updated
        }
        if var settings = audioSettings {
            settings.volumeKeyframes = rebase(settings.volumeKeyframes)
            audioSettings = settings
        }
        if var updatedShape = shape {
            updatedShape.operators = updatedShape.operators?.map { operation in
                var updated = operation
                updated.keyframes = rebase(operation.keyframes)
                return updated
            }
            shape = updatedShape
        }
    }

    mutating func regenerateKeyframeIDs() {
        func regenerated(_ values: [TimelineKeyframe]?) -> [TimelineKeyframe]? {
            values?.map { keyframe in
                var updated = keyframe
                updated.id = UUID()
                return updated
            }
        }

        keyframes = regenerated(keyframes) ?? []
        timeRemapKeyframes = regenerated(timeRemapKeyframes)
        textAnimators = textAnimators?.map { animator in
            var updated = animator
            updated.keyframes = regenerated(animator.keyframes)
            return updated
        }
        effects = effects?.map { effect in
            var updated = effect
            updated.keyframes = regenerated(effect.keyframes)
            return updated
        }
        packageEffects = packageEffects?.map { effect in
            var updated = effect
            updated.keyframes = regenerated(effect.keyframes)
            return updated
        }
        if var settings = audioSettings {
            settings.volumeKeyframes = regenerated(settings.volumeKeyframes)
            audioSettings = settings
        }
        if var updatedShape = shape {
            updatedShape.operators = updatedShape.operators?.map { operation in
                var updated = operation
                updated.keyframes = regenerated(operation.keyframes)
                return updated
            }
            shape = updatedShape
        }
    }

}

struct TimelineComposition: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var width: Int
    var height: Int
    var frameRate: Int
    var durationFrames: Int
    var minimumDurationFrames: Int
    var userDurationFrames: Int?
    var revision: Int
    var layers: [TimelineLayer]

    init(
        id: UUID = UUID(),
        name: String,
        width: Int,
        height: Int,
        frameRate: Int,
        durationFrames: Int,
        minimumDurationFrames: Int = 1,
        userDurationFrames: Int? = nil,
        revision: Int = 0,
        layers: [TimelineLayer] = []
    ) {
        self.id = id
        self.name = name
        self.width = min(max(width, 1), 3840)
        self.height = min(max(height, 1), 3840)
        self.frameRate = TimelineTimebase.normalizedFrameRate(frameRate)
        self.durationFrames = max(durationFrames, 1)
        self.minimumDurationFrames = max(minimumDurationFrames, 1)
        self.userDurationFrames = userDurationFrames.map { max($0, 1) }
        self.revision = max(revision, 0)
        self.layers = Self.stableTrackOrder(layers)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, width, height, frameRate, durationFrames, minimumDurationFrames, userDurationFrames, revision, layers
    }

    var contentExtentFrames: Int {
        max(layers.map(\.endFrame).max() ?? 0, 1)
    }

    mutating func recalculateDuration() {
        durationFrames = max(max(contentExtentFrames, minimumDurationFrames), max(userDurationFrames ?? 0, 1))
    }

    static func stableTrackOrder(_ layers: [TimelineLayer]) -> [TimelineLayer] {
        layers.enumerated().sorted {
            if $0.element.trackIndex != $1.element.trackIndex {
                return $0.element.trackIndex < $1.element.trackIndex
            }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        width = min(max(try values.decodeIfPresent(Int.self, forKey: .width) ?? 1, 1), 3840)
        height = min(max(try values.decodeIfPresent(Int.self, forKey: .height) ?? 1, 1), 3840)
        frameRate = TimelineTimebase.normalizedFrameRate(try values.decodeIfPresent(Int.self, forKey: .frameRate) ?? 30)
        durationFrames = max(try values.decodeIfPresent(Int.self, forKey: .durationFrames) ?? 1, 1)
        minimumDurationFrames = max(try values.decodeIfPresent(Int.self, forKey: .minimumDurationFrames) ?? 1, 1)
        userDurationFrames = try values.decodeIfPresent(Int.self, forKey: .userDurationFrames).map { max($0, 1) }
        if !values.contains(.userDurationFrames) {
            userDurationFrames = durationFrames
        }
        revision = max(try values.decodeIfPresent(Int.self, forKey: .revision) ?? 0, 0)
        layers = Self.stableTrackOrder(try values.decodeIfPresent([TimelineLayer].self, forKey: .layers) ?? [])
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(width, forKey: .width)
        try values.encode(height, forKey: .height)
        try values.encode(frameRate, forKey: .frameRate)
        try values.encode(durationFrames, forKey: .durationFrames)
        try values.encode(minimumDurationFrames, forKey: .minimumDurationFrames)
        try values.encode(userDurationFrames, forKey: .userDurationFrames)
        try values.encode(revision, forKey: .revision)
        try values.encode(layers, forKey: .layers)
    }
}


