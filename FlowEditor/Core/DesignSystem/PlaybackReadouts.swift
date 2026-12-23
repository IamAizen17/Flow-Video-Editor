import SwiftUI

struct PlaybackTimecodeView: View {
    let currentTime: Double
    @ObservedObject var playbackState: CompositionPlaybackState
    let frameRate: Int

    var body: some View {
        let frame = playbackState.isPlaying
            ? playbackState.frame
            : TimelineTimebase.frame(for: currentTime, frameRate: frameRate)
        Text(TimelineTimebase.timecode(for: frame, frameRate: frameRate))
    }
}

struct PlaybackScrubber: View {
    @Binding var currentTime: Double
    @ObservedObject var playbackState: CompositionPlaybackState
    let frameRate: Int
    let duration: Double
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        Slider(
            value: Binding(
                get: {
                    playbackState.isPlaying
                        ? TimelineTimebase.seconds(for: playbackState.frame, frameRate: frameRate)
                        : currentTime
                },
                set: { currentTime = $0 }
            ),
            in: 0...max(duration, 0.1),
            onEditingChanged: onEditingChanged
        )
    }
}
