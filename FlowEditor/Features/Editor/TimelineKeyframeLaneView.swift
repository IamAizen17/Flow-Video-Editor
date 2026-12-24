import SwiftUI

struct TimelineKeyframeLaneView: View {
    let keyframes: [TimelineKeyframe]
    let layerStartFrame: Int
    let frameRate: Int
    let layout: TimelineCoordinateSpace
    @Binding var isMultiSelectEnabled: Bool
    @Binding var selectedKeyframeIDs: Set<UUID>
    let onSeek: (Double) -> Void

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("KEYFRAMES")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer(minLength: 0)
                Button(isMultiSelectEnabled ? "DONE" : "MULTI") {
                    isMultiSelectEnabled.toggle()
                    if !isMultiSelectEnabled, selectedKeyframeIDs.count > 1 {
                        selectedKeyframeIDs = selectedKeyframeIDs.sorted { $0.uuidString < $1.uuidString }.first.map { Set([$0]) } ?? []
                    }
                }
                .font(.system(size: 6, weight: .bold, design: .monospaced))
                .foregroundStyle(isMultiSelectEnabled ? FlowTheme.accent : FlowTheme.secondaryText)
            }
            .frame(width: 148, alignment: .leading)
            .padding(.leading, 12)
            .padding(.trailing, 6)

            ZStack(alignment: .leading) {
                Rectangle().fill(FlowTheme.accent.opacity(0.22)).frame(height: 1)
                ForEach(keyframes) { keyframe in
                    let compositionFrame = layout.compositionFrame(
                        forLocalFrame: keyframe.frame,
                        layerStartFrame: layerStartFrame
                    )
                    Button {
                        onSeek(TimelineTimebase.seconds(for: compositionFrame, frameRate: frameRate))
                    } label: {
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(FlowTheme.accent)
                            .frame(width: 14, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .offset(x: layout.centeredX(forFrame: compositionFrame, frameRate: frameRate, itemWidth: 14))
                    .accessibilityLabel("\(keyframe.property) keyframe at frame \(keyframe.frame)")
                }
            }
            .frame(width: layout.laneWidth, height: 22)
            .clipped()
        }
        .background(FlowTheme.surface.opacity(0.65))
    }
}
