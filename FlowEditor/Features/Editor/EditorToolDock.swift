import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case select, shape, media, audio, text, elements, captions, presets, threeD, drawing, vector

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Select"
        case .shape: return "Shapes"
        case .media: return "Media"
        case .audio: return "Audio"
        case .text: return "Text"
        case .elements: return "Element"
        case .captions: return "Captions"
        case .presets: return "Presets"
        case .threeD: return "3D"
        case .drawing: return "Drawing"
        case .vector: return "Vector"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .shape: return "square.on.circle"
        case .media: return "photo"
        case .audio: return "waveform"
        case .text: return "textformat"
        case .elements: return "square.grid.2x2"
        case .captions: return "text.bubble"
        case .presets: return "square.grid.2x2.fill"
        case .threeD: return "cube"
        case .drawing: return "pencil.tip.crop.circle"
        case .vector: return "point.topleft.down.to.point.bottomright.curvepath"
        }
    }

    var isAvailable: Bool {
        switch self {
        case .captions, .threeD, .drawing: return false
        default: return true
        }
    }
}

struct EditorToolDock: View {
    @Binding var selection: EditorTool
    let onImportMedia: () -> Void
    let onImportPhotosAction: () -> Void
    let onImportPhotos: () -> Void
    let onImportAudio: () -> Void
    let onMore: () -> Void
    let onSelectTool: (EditorTool) -> Void

    private let tools: [EditorTool] = [
        .shape, .media, .audio, .text, .elements, .captions, .presets, .threeD, .drawing, .vector
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(tools) { tool in
                    if !tool.isAvailable {
                        toolButton(tool)
                            .opacity(0.36)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(tool.title), unavailable because its engine is not implemented")
                    } else if tool == .media {
                        Menu {
                            Button { selection = .media; onImportPhotosAction() } label: {
                                Label("Import from Photos", systemImage: "photo.on.rectangle")
                            }
                            Button { selection = .media; onImportMedia() } label: {
                                Label("Import from Files", systemImage: "folder")
                            }
                        } label: {
                            toolButton(tool)
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .accessibilityLabel("Import Media")
                    } else {
                        Button {
                            selection = tool
                            switch tool {
                            case .audio: onImportAudio()
                            case .vector: onMore()
                            default: onSelectTool(tool)
                            }
                        } label: {
                            toolButton(tool)
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .accessibilityLabel(tool.title)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
        }
        .background(Capsule(style: .continuous).fill(FlowTheme.background))
        .overlay(Capsule(style: .continuous).stroke(FlowTheme.separator, lineWidth: 0.9))
        .padding(.vertical, 5)
        .background(FlowTheme.background)
    }

    private func toolButton(_ tool: EditorTool) -> some View {
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: tool.symbol)
                    .font(.system(size: EditorWorkspaceLayoutMetrics.toolDockIconSize, weight: .regular))
                    .frame(width: 28, height: 23)
                if !tool.isAvailable {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 6, weight: .bold))
                        .offset(x: 5, y: -3)
                }
            }
            Text(tool.title)
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(selection == tool ? FlowTheme.accent : FlowTheme.secondaryText)
        .frame(width: EditorWorkspaceLayoutMetrics.toolDockButtonWidth, height: EditorWorkspaceLayoutMetrics.toolDockButtonHeight)
        .background(selection == tool ? FlowTheme.accent.opacity(0.15) : Color.clear, in: Capsule())
        .contentShape(Rectangle())
    }
}
