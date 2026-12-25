import Foundation

enum TimelineViewportFollowMode: String, Codable, CaseIterable {
    case off
    case centered
    case edge
}

/// Value-type viewport state. Timeline coordinates are derived from this single
/// state snapshot; playhead movement and viewport navigation remain independent.
struct TimelineViewportModel: Equatable {
    static let minimumZoomScale = 0.1
    static let maximumZoomScale = 64.0
    static let defaultPointsPerSecond = 34.0
    static let maximumTimeSeconds = Double(Int.max / 240)

    private(set) var centerTime: Double
    private(set) var offset: Double
    private(set) var zoomScale: Double
    private(set) var visibleTimeRange: ClosedRange<Double>
    private(set) var playheadFrame: Int
    private(set) var laneWidth: Double
    private(set) var isConfigured: Bool
    var followMode: TimelineViewportFollowMode

    init(
        centerTime: Double = 0,
        zoomScale: Double = 1,
        playheadFrame: Int = 0,
        followMode: TimelineViewportFollowMode = .off
    ) {
        let safeCenter = Self.clampedTime(centerTime)
        self.centerTime = safeCenter
        self.zoomScale = Self.clampedZoom(zoomScale)
        self.playheadFrame = max(playheadFrame, 0)
        self.followMode = followMode
        self.laneWidth = 1
        self.isConfigured = false
        self.offset = safeCenter
        self.visibleTimeRange = safeCenter...safeCenter
    }

    var pointsPerSecond: Double {
        Self.defaultPointsPerSecond * zoomScale
    }

    mutating func updateGeometry(laneWidth: Double, frameRate: Int, duration: Double) {
        let width = laneWidth.isFinite ? max(laneWidth, 1) : 1
        let geometryChanged = !isConfigured || abs(self.laneWidth - width) > 0.5
        self.laneWidth = width
        self.isConfigured = true
        if geometryChanged {
            FlowTimelineDiagnostics.event("ViewportGeometry", detail: "width=\(Int(width)) fps=\(TimelineTimebase.normalizedFrameRate(frameRate))")
        }
        if followMode != .off {
            applyPlaybackFollow(frame: playheadFrame, frameRate: frameRate)
        } else {
            refreshVisibleRange()
        }
        clampToDuration(duration)
    }

    mutating func pan(horizontalPoints: Double, duration: Double? = nil) {
        guard horizontalPoints.isFinite, horizontalPoints != 0 else { return }
        followMode = .off
        setOffset(offset - horizontalPoints / max(pointsPerSecond, 0.001))
        if let duration { clampToDuration(duration) }
        FlowTimelineDiagnostics.event("ViewportPan", detail: "offset=\(offset) delta=\(horizontalPoints)")
    }

    mutating func zoom(by factor: Double, anchorX: Double, duration: Double? = nil) {
        guard factor.isFinite, factor > 0, anchorX.isFinite else { return }
        let oldScale = zoomScale
        let newScale = Self.clampedZoom(oldScale * factor)
        guard newScale != oldScale else { return }
        let anchor = min(max(anchorX, 0), laneWidth)
        let anchoredTime = offset + anchor / max(Self.defaultPointsPerSecond * oldScale, 0.001)
        zoomScale = newScale
        setOffset(anchoredTime - anchor / max(pointsPerSecond, 0.001))
        followMode = .off
        if let duration { clampToDuration(duration) }
        FlowTimelineDiagnostics.event("ViewportZoom", detail: "scale=\(zoomScale) anchorX=\(anchor) anchorTime=\(anchoredTime)")
    }

    mutating func seek(to frame: Int) {
        let nextFrame = max(frame, 0)
        guard nextFrame != playheadFrame else { return }
        playheadFrame = nextFrame
        FlowTimelineDiagnostics.event("TimelineSeek", detail: "frame=\(playheadFrame)")
    }

    /// Seeks the playhead and keeps the viewport transform synchronized when
    /// follow mode is active. Manual navigation remains independent in .off mode.
    mutating func seek(to frame: Int, frameRate: Int) {
        let nextFrame = max(frame, 0)
        playheadFrame = nextFrame
        if followMode != .off {
            applyPlaybackFollow(frame: nextFrame, frameRate: frameRate)
        }
        FlowTimelineDiagnostics.event("TimelineSeek", detail: "frame=\(playheadFrame)")
    }

    mutating func updatePlayback(frame: Int, frameRate: Int) {
        playheadFrame = max(frame, 0)
        applyPlaybackFollow(frame: playheadFrame, frameRate: frameRate)
    }

    mutating func setFollowMode(_ mode: TimelineViewportFollowMode, frameRate: Int) {
        followMode = mode
        if mode != .off {
            applyPlaybackFollow(frame: playheadFrame, frameRate: frameRate)
        }
    }

    mutating func fit(range: ClosedRange<Double>, duration: Double, laneWidth: Double) {
        let lower = Self.clampedTime(range.lowerBound)
        let upper = max(Self.clampedTime(range.upperBound), lower + 1.0 / 240.0)
        self.laneWidth = laneWidth.isFinite ? max(laneWidth, 1) : 1
        let span = max(upper - lower, 1.0 / 240.0)
        zoomScale = Self.clampedZoom(self.laneWidth / (span * Self.defaultPointsPerSecond))
        centerTime = lower + span / 2
        setOffset(lower)
        followMode = .off
        clampToDuration(duration)
    }

    mutating func fitComposition(duration: Double, laneWidth: Double) {
        let end = max(Self.clampedTime(duration), 1.0 / 240.0)
        fit(range: 0...end, duration: end, laneWidth: laneWidth)
    }

    mutating func stepFrames(_ amount: Int) {
        let (next, overflow) = playheadFrame.addingReportingOverflow(amount)
        playheadFrame = overflow ? (amount >= 0 ? Int.max : 0) : max(next, 0)
    }

    mutating func stepSeconds(_ amount: Int, frameRate: Int) {
        let fps = TimelineTimebase.normalizedFrameRate(frameRate)
        let (delta, overflow) = amount.multipliedReportingOverflow(by: fps)
        stepFrames(overflow ? (amount >= 0 ? Int.max : Int.min) : delta)
    }

    mutating func autoScroll(
        pointerX: Double,
        edgeMargin: Double = 28,
        maximumStep: Double = 18,
        duration: Double? = nil
    ) {
        guard pointerX.isFinite, edgeMargin.isFinite, maximumStep.isFinite,
              laneWidth > edgeMargin * 2, edgeMargin > 0 else { return }
        if pointerX < edgeMargin {
            let strength = min(max((edgeMargin - pointerX) / edgeMargin, 0), 1)
            pan(horizontalPoints: maximumStep * strength, duration: duration)
        } else if pointerX > laneWidth - edgeMargin {
            let strength = min(max((pointerX - (laneWidth - edgeMargin)) / edgeMargin, 0), 1)
            pan(horizontalPoints: -maximumStep * strength, duration: duration)
        }
    }

    func makeTransform(laneWidth requestedWidth: Double? = nil, frameRate: Int) -> TimelineViewportTransform {
        let width = requestedWidth.flatMap { $0.isFinite ? max($0, 1) : nil } ?? max(laneWidth, 1)
        let scale = max(pointsPerSecond, 0.001)
        let lower = Self.clampedTime(offset)
        let upper = Self.clampedTime(offset + width / scale)
        return TimelineViewportTransform(
            offset: offset,
            pointsPerSecond: scale,
            laneWidth: width,
            frameRate: TimelineTimebase.normalizedFrameRate(frameRate),
            visibleTimeRange: lower...max(upper, lower)
        )
    }

    func localFrameRange(relativeTo layerStartFrame: Int, frameRate: Int) -> ClosedRange<Double> {
        makeTransform(frameRate: frameRate).localFrameRange(relativeTo: layerStartFrame)
    }

    func frame(atX x: Double, frameRate: Int) -> Int {
        makeTransform(frameRate: frameRate).frame(atX: x)
    }

    func x(forFrame frame: Int, frameRate: Int) -> Double {
        makeTransform(frameRate: frameRate).x(forFrame: frame)
    }

    static func frame(fromTimecode value: String, frameRate: Int) -> Int? {
        let fps = TimelineTimebase.normalizedFrameRate(frameRate)
        let components = value.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 4,
              let hours = Int(components[0]), let minutes = Int(components[1]),
              let seconds = Int(components[2]), let frames = Int(components[3]),
              hours >= 0, (0..<60).contains(minutes), (0..<60).contains(seconds),
              (0..<fps).contains(frames) else { return nil }
        let (hourFrames, hourOverflow) = hours.multipliedReportingOverflow(by: 3600 * fps)
        let (minuteFrames, minuteOverflow) = minutes.multipliedReportingOverflow(by: 60 * fps)
        let (secondFrames, secondOverflow) = seconds.multipliedReportingOverflow(by: fps)
        guard !hourOverflow, !minuteOverflow, !secondOverflow else { return nil }
        let (partial, partialOverflow) = hourFrames.addingReportingOverflow(minuteFrames)
        let (whole, wholeOverflow) = partial.addingReportingOverflow(secondFrames)
        let (result, resultOverflow) = whole.addingReportingOverflow(frames)
        return partialOverflow || wholeOverflow || resultOverflow ? nil : result
    }

    private mutating func applyPlaybackFollow(frame: Int, frameRate: Int) {
        guard followMode != .off else { return }
        let time = TimelineTimebase.seconds(for: frame, frameRate: frameRate)
        if followMode == .centered {
            centerTime = Self.clampedTime(time)
            setOffset(centerTime - laneWidth / (2 * max(pointsPerSecond, 0.001)))
        } else {
            let x = (time - offset) * pointsPerSecond
            let trailingThreshold = laneWidth * 0.85
            let leadingThreshold = laneWidth * 0.15
            if x > trailingThreshold {
                setOffset(time - laneWidth * 0.7 / pointsPerSecond)
            } else if x < leadingThreshold {
                setOffset(time - laneWidth * 0.3 / pointsPerSecond)
            }
        }
    }

    private mutating func clampToDuration(_ duration: Double) {
        let safeDuration = max(Self.clampedTime(duration), 0)
        let halfSpan = laneWidth / (2 * max(pointsPerSecond, 0.001))
        centerTime = min(max(centerTime, 0), safeDuration + halfSpan)
        setOffset(min(max(offset, -halfSpan), safeDuration))
    }

    private mutating func setOffset(_ value: Double) {
        let minimumOffset = -laneWidth / (2 * max(pointsPerSecond, 0.001))
        offset = Self.clampedTime(max(value, minimumOffset))
        centerTime = Self.clampedTime(offset + laneWidth / (2 * max(pointsPerSecond, 0.001)))
        refreshVisibleRange()
    }

    private mutating func refreshVisibleRange() {
        let safeScale = max(pointsPerSecond, 0.001)
        centerTime = Self.clampedTime(offset + laneWidth / (2 * safeScale))
        let left = Self.clampedTime(offset)
        let right = Self.clampedTime(offset + laneWidth / safeScale)
        visibleTimeRange = left...max(right, left)
    }

    private static func clampedTime(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -maximumTimeSeconds), maximumTimeSeconds)
    }

    private static func clampedZoom(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max(value, minimumZoomScale), maximumZoomScale)
    }
}


/// Immutable mapping snapshot shared by the timeline lanes and Graph Editor.
struct TimelineViewportTransform: Equatable {
    let offset: Double
    let pointsPerSecond: Double
    let laneWidth: Double
    let frameRate: Int
    let visibleTimeRange: ClosedRange<Double>

    var centerTime: Double {
        offset + laneWidth / (2 * max(pointsPerSecond, 0.001))
    }

    func time(atX x: Double) -> Double {
        let safeX = x.isFinite ? x : 0
        let value = offset + safeX / max(pointsPerSecond, 0.001)
        guard value.isFinite else { return safeX < 0 ? -TimelineViewportModel.maximumTimeSeconds : TimelineViewportModel.maximumTimeSeconds }
        return min(max(value, -TimelineViewportModel.maximumTimeSeconds), TimelineViewportModel.maximumTimeSeconds)
    }

    func frame(atX x: Double) -> Int {
        TimelineTimebase.frame(for: time(atX: x), frameRate: frameRate)
    }

    func x(forTime seconds: Double) -> Double {
        let safeTime = seconds.isFinite ? max(seconds, 0) : 0
        return (safeTime - offset) * pointsPerSecond
    }

    func x(forFrame frame: Int) -> Double {
        x(forTime: TimelineTimebase.seconds(for: frame, frameRate: frameRate))
    }

    func localFrameRange(relativeTo layerStartFrame: Int) -> ClosedRange<Double> {
        let lower = TimelineTimebase.frame(for: visibleTimeRange.lowerBound, frameRate: frameRate)
        let upper = TimelineTimebase.frame(for: visibleTimeRange.upperBound, frameRate: frameRate)
        let localLower = TimelineKeyframeEditing.localFrame(
            compositionFrame: lower,
            layerStartFrame: layerStartFrame
        )
        let localUpper = max(
            TimelineKeyframeEditing.localFrame(compositionFrame: upper, layerStartFrame: layerStartFrame),
            localLower + 1
        )
        return Double(localLower)...Double(localUpper)
    }

    func frameDelta(forTranslation translation: Double, frameRate overrideFrameRate: Int? = nil) -> Int {
        guard translation.isFinite else { return 0 }
        let fps = TimelineTimebase.normalizedFrameRate(overrideFrameRate ?? frameRate)
        let raw = (translation / max(pointsPerSecond, 0.001)) * Double(fps)
        guard raw.isFinite else { return raw.sign == .minus ? Int.min : Int.max }
        let rounded = raw.rounded()
        if rounded >= Double(Int.max) { return Int.max }
        if rounded <= Double(Int.min) { return Int.min }
        return Int(rounded)
    }
}


/// Chooses ruler divisions from a 1-2-5 progression while preserving frame alignment
/// at high zoom levels. The minimum on-screen spacing prevents label collisions.
enum TimelineRulerMetrics {
    static let minimumLabelSpacing: Double = 64

    static func tickInterval(pointsPerSecond: Double, frameRate: Int, minimumSpacing: Double = minimumLabelSpacing) -> Double {
        let scale = pointsPerSecond.isFinite ? max(pointsPerSecond, 0.001) : 0.001
        let spacing = minimumSpacing.isFinite ? max(minimumSpacing, minimumLabelSpacing) : minimumLabelSpacing
        let requiredSeconds = spacing / scale
        let fps = Double(TimelineTimebase.normalizedFrameRate(frameRate))
        let requiredFrames = max(requiredSeconds * fps, 1)

        if requiredSeconds <= 1 {
            let frameCount = niceDivision(atLeast: requiredFrames)
            return Double(frameCount) / fps
        }

        return niceDivision(atLeast: requiredSeconds)
    }

    private static func niceDivision(atLeast value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 1 }
        let exponent = floor(log10(value))
        let magnitude = pow(10, exponent)
        for multiplier in [1.0, 2.0, 5.0, 10.0] {
            let candidate = multiplier * magnitude
            if candidate >= value { return candidate }
        }
        return 10 * magnitude
    }
}
