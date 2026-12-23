import Combine
import QuartzCore
import UIKit

@MainActor
final class CompositionPlaybackState: ObservableObject {
    @Published fileprivate(set) var frame = 0
    @Published fileprivate(set) var isPlaying = false
}

@MainActor
final class CompositionPlaybackDriver: NSObject {
    let state = CompositionPlaybackState()
    var frame: Int { state.frame }
    var isPlaying: Bool { state.isPlaying }

    private var clock = CompositionPlaybackClock(frameRate: 30, durationFrames: 1)
    private var displayLink: CADisplayLink?

    func configure(frameRate: Int, durationFrames: Int, initialFrame: Int, loopEnabled: Bool) {
        stop()
        clock = CompositionPlaybackClock(
            frameRate: frameRate,
            durationFrames: durationFrames,
            initialFrame: initialFrame,
            loopEnabled: loopEnabled
        )
        state.frame = clock.anchorFrame
    }

    func play() {
        guard !isPlaying else { return }
        if !clock.loopEnabled, frame >= clock.durationFrames - 1 {
            clock.seek(to: 0, at: CACurrentMediaTime())
            state.frame = 0
        }
        clock.play(at: CACurrentMediaTime())
        state.isPlaying = true
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        let preferredFrameRate = Float(min(max(clock.frameRate, 1), 120))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 1,
            maximum: 120,
            preferred: preferredFrameRate
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func pause() {
        guard isPlaying else {
            displayLink?.invalidate()
            displayLink = nil
            return
        }
        state.frame = clock.pause(at: CACurrentMediaTime())
        state.isPlaying = false
        displayLink?.invalidate()
        displayLink = nil
    }

    func seek(to frame: Int) {
        clock.seek(to: frame, at: CACurrentMediaTime())
        state.frame = clock.frame(at: CACurrentMediaTime())
    }

    func setLoopEnabled(_ enabled: Bool) {
        clock.loopEnabled = enabled
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        clock.stop()
        state.frame = 0
        state.isPlaying = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Schedule the composition frame for the upcoming display deadline.
        let nextFrame = clock.frame(at: link.targetTimestamp)
        if nextFrame != state.frame {
            state.frame = nextFrame
        }
        if !clock.loopEnabled, nextFrame >= clock.durationFrames - 1 {
            clock.seek(to: nextFrame, at: CACurrentMediaTime())
            pause()
        }
    }
}
