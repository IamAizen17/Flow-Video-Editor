import SwiftUI

private struct LayerPanelAction: Identifiable {
    let title: String
    let symbol: String
    let identifier: String
    var isActive = false
    var isAvailable = true
    var unavailableReason: String?
    var unavailableLabel: String = "NO ENGINE"
    var id: String { identifier }
}

struct LayerActionPanel: View {
    let asset: MediaAsset
    var isLocked: Bool = false
    var hasAudio: Bool = false
    @Binding var isExpanded: Bool
    let onAction: (String) -> Void

    private var supportsSpeed: Bool { asset.kind == .video || asset.kind == .audio }
    private var supportsClipEditing: Bool { asset.kind == .video || asset.kind == .image || asset.kind == .audio }
    private var supportsVolume: Bool { asset.kind == .audio || (asset.kind == .video && hasAudio) }

    private var actions: [LayerPanelAction] {
        if asset.kind == .precomposition {
            return [
                .init(title: "Undo Precomp", symbol: "arrow.uturn.backward", identifier: "Undo Precomp", isAvailable: false, unavailableReason: "A targeted un-precompose command is not implemented.", unavailableLabel: "NO COMMAND"),
                .init(title: "Border & Shadow", symbol: "square.on.square", identifier: "Border and Shadow"),
                .init(title: "Blend & Opacity", symbol: "circle.lefthalf.filled", identifier: "Blending and Opacity"),
                .init(title: "Mask", symbol: "square.on.square.dashed", identifier: "Mask", isAvailable: false, unavailableReason: "General layer-mask authoring is not implemented.", unavailableLabel: "NO UI"),
                .init(title: "Transform", symbol: "move.3d", identifier: "Move and Transform"),
                .init(title: "Motion Sculpt", symbol: "waveform.path", identifier: "Motion Sculpt", isAvailable: false, unavailableReason: "No motion-sculpt engine is available."),
                .init(title: "Edit Group", symbol: "square.stack.3d.down.right", identifier: "Open Precomposition"),
                .init(title: "Presets", symbol: "square.grid.2x2", identifier: "Presets"),
                .init(title: "Effects", symbol: "slider.horizontal.3", identifier: "Effects")
            ]
        }

        var values: [LayerPanelAction] = []
        if supportsSpeed { values.append(.init(title: "Speed", symbol: "speedometer", identifier: "Speed")) }
        if asset.kind == .text { values.append(.init(title: "Text", symbol: "textformat", identifier: "Edit Text")) }
        values += [
            .init(title: "Trim", symbol: "scissors", identifier: "Cut From Left"),
            .init(title: "Split", symbol: "arrow.triangle.branch", identifier: "Split From Center"),
            .init(title: "Volume", symbol: "speaker.wave.2", identifier: "Volume"),
            .init(title: "Keyframe", symbol: "diamond.fill", identifier: "Add Keyframe"),
            .init(title: "Transform", symbol: "move.3d", identifier: "Move and Transform"),
            .init(title: "Effects", symbol: "slider.horizontal.3", identifier: "Effects"),
            .init(title: "Blend", symbol: "circle.lefthalf.filled", identifier: "Blending and Opacity"),
            .init(title: "Shadow", symbol: "square.on.square", identifier: "Border and Shadow"),
            .init(title: "Presets", symbol: "square.grid.2x2", identifier: "Presets")
        ]
        return values.filter { action in
            if action.identifier == "Volume" { return supportsVolume }
            if action.identifier == "Cut From Left" || action.identifier == "Split From Center" {
                return supportsClipEditing
            }
            return true
        }
    }

    private var visibleActions: [LayerPanelAction] {
        asset.kind == .precomposition || isExpanded ? actions : Array(actions.prefix(5))
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 0), count: 5)
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(FlowTheme.secondaryText.opacity(0.5))
                .frame(width: 32, height: 3)
                .padding(.top, 5)
                .padding(.bottom, 5)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { isExpanded.toggle() }
                }

            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .frame(width: 26, height: 26)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.kind == .precomposition ? "PRE-COMPOSITION" : "SELECTED LAYER")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(FlowTheme.secondaryText)
                    Text(asset.originalName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(asset.kind == .precomposition ? "ACTIONS" : (isExpanded ? "TOOLS" : "LAYER"))
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            LazyVGrid(columns: gridColumns, spacing: 0) {
                ForEach(visibleActions) { action in
                    if action.isAvailable {
                        Button { onAction(action.identifier) } label: {
                            VStack(spacing: 5) {
                                Image(systemName: action.symbol)
                                    .font(.system(size: 15, weight: .semibold))
                                Text(action.title)
                                    .font(.system(size: 7, weight: .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                            }
                            .foregroundStyle(isLocked ? FlowTheme.subtleText : (action.isActive ? FlowTheme.accent : FlowTheme.primaryText))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(action.isActive ? FlowTheme.accent.opacity(0.15) : FlowTheme.elevated.opacity(0.52))
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        action.isActive ? FlowTheme.accent.opacity(0.55) : FlowTheme.separator,
                                        lineWidth: action.isActive ? 1 : 0.7
                                    )
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .disabled(isLocked)
                        .accessibilityIdentifier("editor.layerAction.\(action.identifier)")
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 14, weight: .semibold))
                            Text(action.title)
                                .font(.system(size: 7, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Text(action.unavailableLabel)
                                .font(.system(size: 5, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(FlowTheme.subtleText)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(FlowTheme.surface.opacity(0.65)))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(FlowTheme.separator, style: StrokeStyle(lineWidth: 0.7, dash: [2, 2]))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(action.title), unavailable. \(action.unavailableReason ?? "Engine not implemented.")")
                    }
                }
            }
            .padding(.bottom, 6)
        }
        .background(FlowTheme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.layerActionPanel")
        .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    if value.translation.height < -24 {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { isExpanded = true }
                    } else if value.translation.height > 24 {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { isExpanded = false }
                    }
                }
        )
    }
}
