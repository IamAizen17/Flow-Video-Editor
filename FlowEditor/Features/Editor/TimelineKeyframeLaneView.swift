import SwiftUI

struct TimelineKeyframeLaneView: View {
    let keyframes: [TimelineKeyframe]
    let layerStartFrame: Int
    let frameRate: Int
    let layout: TimelineCoordinateSpace
    @Binding var isMultiSelectEnabled: Bool
    @Binding var selectedKeyframeIDs: Set<UUID>
    @Binding var selectedKeyframeProperty: String
    let onSeek: (Double) -> Void
    let onSelect: (TimelineKeyframe) -> Void
    let onOpenGraphEditor: (String, Set<UUID>) -> Void

    private var orderedProperties: [String] {
        TimelineKeyframeLaneLayout.orderedProperties(in: keyframes)
    }

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 6) {
                Text("PROPERTY LANES")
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
                .accessibilityLabel(isMultiSelectEnabled ? "Finish keyframe multi-select" : "Enable keyframe multi-select")
            }
            .frame(height: 18)
            .padding(.leading, 12)
            .padding(.trailing, 6)

            ForEach(orderedProperties, id: \.self) { property in
                propertyLane(property)
            }
        }
        .background(FlowTheme.surface.opacity(0.65))
        .accessibilityIdentifier("editor.timeline.propertyKeyframeLanes")
    }

    private func propertyLane(_ property: String) -> some View {
        let propertyKeyframes = keyframes.filter { $0.property == property }
        let isCurrentProperty = selectedKeyframeProperty == property

        return HStack(spacing: 0) {
            Button {
                selectedKeyframeProperty = property
                let ids = Set(propertyKeyframes.map(\.id))
                if !isMultiSelectEnabled {
                    selectedKeyframeIDs = []
                } else {
                    selectedKeyframeIDs.formIntersection(ids)
                }
            } label: {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(isCurrentProperty ? FlowTheme.accent : FlowTheme.secondaryText.opacity(0.45))
                        .frame(width: 2, height: 10)
                    Text(property.uppercased())
                        .font(.system(size: 7, weight: isCurrentProperty ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(isCurrentProperty ? FlowTheme.primaryText : FlowTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Text(String(propertyKeyframes.count))
                        .font(.system(size: 6, weight: .medium, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText.opacity(0.8))
                }
                .frame(width: 124, height: 22, alignment: .leading)
                .padding(.leading, 12)
                .padding(.trailing, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("\(property) property lane")

            Button {
                selectedKeyframeProperty = property
                selectedKeyframeIDs = Set(propertyKeyframes.map(\.id))
                onOpenGraphEditor(property, Set(propertyKeyframes.map(\.id)))
            } label: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isCurrentProperty ? FlowTheme.accent : FlowTheme.secondaryText)
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            .accessibilityLabel("Open Easing Curve for \(property)")
            .accessibilityIdentifier("editor.timeline.graph.\(property)")

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(isCurrentProperty ? FlowTheme.accent.opacity(0.28) : FlowTheme.accent.opacity(0.12))
                    .frame(height: 1)

                ForEach(propertyKeyframes) { keyframe in
                    let compositionFrame = layout.compositionFrame(
                        forLocalFrame: keyframe.frame,
                        layerStartFrame: layerStartFrame
                    )
                    let selected = selectedKeyframeIDs.contains(keyframe.id)
                    Button {
                        onSelect(keyframe)
                        onSeek(TimelineTimebase.seconds(for: compositionFrame, frameRate: frameRate))
                    } label: {
                        Image(systemName: "diamond.fill")
                            .font(.system(size: selected ? 9 : 7, weight: .bold))
                            .foregroundStyle(selected ? FlowTheme.primaryText : FlowTheme.accent)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .offset(x: layout.centeredX(forFrame: compositionFrame, frameRate: frameRate, itemWidth: 18))
                    .accessibilityLabel("\(property) keyframe at frame \(keyframe.frame)")
                    .accessibilityValue(selected ? "Selected" : "Not selected")
                }
            }
            .frame(width: layout.laneWidth, height: 22)
            .clipped()
        }
        .background(isCurrentProperty ? FlowTheme.accent.opacity(0.06) : Color.clear)
    }
}
