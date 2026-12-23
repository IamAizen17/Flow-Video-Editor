import Foundation

struct CompositionPlaybackClock: Equatable {
    let frameRate: Int
    let durationFrames: Int
    private(set) var anchorFrame: Int
    private(set) var anchorHostTime: TimeInterval?
    var loopEnabled: Bool

    init(frameRate: Int, durationFrames: Int, initialFrame: Int = 0, loopEnabled: Bool = false) {
        self.frameRate = TimelineTimebase.normalizedFrameRate(frameRate)
        self.durationFrames = max(durationFrames, 1)
        self.anchorFrame = min(max(initialFrame, 0), max(durationFrames - 1, 0))
        self.anchorHostTime = nil
        self.loopEnabled = loopEnabled
    }

    var isPlaying: Bool { anchorHostTime != nil }

    mutating func play(at hostTime: TimeInterval) {
        guard anchorHostTime == nil, hostTime.isFinite else { return }
        anchorHostTime = hostTime
        FlowTimelineDiagnostics.event("PlaybackStart", detail: "frame=\(anchorFrame) fps=\(frameRate)")
    }

    @discardableResult
    mutating func pause(at hostTime: TimeInterval) -> Int {
        anchorFrame = frame(at: hostTime)
        anchorHostTime = nil
        FlowTimelineDiagnostics.event("PlaybackPause", detail: "frame=\(anchorFrame)")
        return anchorFrame
    }

    mutating func seek(to frame: Int, at hostTime: TimeInterval) {
        anchorFrame = min(max(frame, 0), durationFrames - 1)
        if anchorHostTime != nil, hostTime.isFinite {
            anchorHostTime = hostTime
        }
        FlowTimelineDiagnostics.event("PlaybackSeek", detail: "frame=\(anchorFrame)")
    }

    mutating func stop() {
        anchorFrame = 0
        anchorHostTime = nil
        FlowTimelineDiagnostics.event("PlaybackStop", detail: "frame=0")
    }

    func frame(at hostTime: TimeInterval) -> Int {
        guard let anchorHostTime, hostTime.isFinite else { return anchorFrame }
        let elapsed = max(hostTime - anchorHostTime, 0)
        let elapsedFrames = floor(elapsed * Double(frameRate))
        guard elapsedFrames.isFinite else { return loopEnabled ? anchorFrame : durationFrames - 1 }

        if loopEnabled {
            let remainder = elapsedFrames.truncatingRemainder(dividingBy: Double(durationFrames))
            let delta = remainder >= Double(Int.max) ? durationFrames - 1 : Int(remainder)
            let base = anchorFrame % durationFrames
            let framesUntilWrap = durationFrames - base
            return delta >= framesUntilWrap ? delta - framesUntilWrap : base + delta
        }

        let remaining = durationFrames - 1 - anchorFrame
        guard elapsedFrames < Double(remaining) else { return durationFrames - 1 }
        return anchorFrame + Int(elapsedFrames)
    }
}
