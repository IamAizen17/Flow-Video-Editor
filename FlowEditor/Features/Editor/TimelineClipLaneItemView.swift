import SwiftUI

struct TimelineClipLaneItemView: View {
    let asset: MediaAsset
    let clip: TimelineClip
    let frameRate: Int
    let width: CGFloat
    let selected: Bool
    let tint: Color
    let waveform: AudioWaveformData?

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? tint.opacity(0.24) : tint.opacity(0.12))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(selected ? 0.18 : 0.10), tint.opacity(0.025)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            if asset.kind == .audio, let waveform {
                let fps = Double(TimelineTimebase.normalizedFrameRate(frameRate))
                let startFraction = min(
                    max(Double(clip.sourceStartFrame) / fps / max(waveform.durationSeconds, 0.001), 0),
                    1
                )
                let sourceDuration = Double(clip.durationFrames) * clip.playbackRate / fps
                let endFraction = min(
                    max(startFraction + sourceDuration / max(waveform.durationSeconds, 0.001), startFraction),
                    1
                )
                AudioWaveformShape(
                    samples: waveform.samples,
                    startFraction: startFraction,
                    endFraction: endFraction,
                    reversed: clip.reversesPlayback
                )
                .stroke(tint.opacity(selected ? 0.95 : 0.72), lineWidth: 0.8)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            HStack(spacing: 5) {
                Capsule().fill(tint).frame(width: 3, height: 20)
                if asset.kind == .audio {
                    Image(systemName: "waveform").font(.system(size: 9, weight: .bold))
                }
                if asset.previewProxyPath != nil {
                    Text("P")
                        .font(.system(size: 6, weight: .heavy, design: .monospaced))
                        .foregroundStyle(FlowTheme.accent)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 2)
                        .background(FlowTheme.accent.opacity(0.14), in: Capsule())
                        .accessibilityLabel("540p preview proxy available")
                }
                Text(asset.originalName)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .foregroundStyle(selected ? tint : FlowTheme.primaryText)
            .padding(.horizontal, 6)
        }
        .frame(width: width, height: 34)
        .shadow(color: selected ? tint.opacity(0.16) : .clear, radius: 5, y: 1)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(selected ? tint : tint.opacity(0.38), lineWidth: selected ? 1.6 : 0.75)
        )
    }
}

private struct AudioWaveformShape: Shape {
    let samples: [Float]
    let startFraction: Double
    let endFraction: Double
    let reversed: Bool

    func path(in rect: CGRect) -> Path {
        guard !samples.isEmpty, endFraction > startFraction else { return Path() }
        let start = min(max(Int((startFraction * Double(samples.count)).rounded(.down)), 0), samples.count - 1)
        let end = min(max(Int((endFraction * Double(samples.count)).rounded(.up)), start + 1), samples.count)
        var visible = Array(samples[start..<end])
        if reversed { visible.reverse() }
        let step = rect.width / CGFloat(max(visible.count, 1))
        var path = Path()
        for (index, value) in visible.enumerated() {
            let amplitude = max(CGFloat(min(max(value, 0), 1)), 0.025) * rect.height * 0.46
            let x = rect.minX + (CGFloat(index) + 0.5) * step
            path.move(to: CGPoint(x: x, y: rect.midY - amplitude))
            path.addLine(to: CGPoint(x: x, y: rect.midY + amplitude))
        }
        return path
    }
}
