import SwiftUI

private enum ProjectSettingsTab: String, CaseIterable, Identifiable {
    case format = "Format"
    case preview = "Preview & Render"
    case editing = "Editing"
    case mediaImport = "Import"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .format: return "aspectratio"
        case .preview: return "eye"
        case .editing: return "slider.horizontal.3"
        case .mediaImport: return "square.and.arrow.down"
        }
    }
}

struct ProjectSettingsPanel: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var project: EditorProject
    @State private var selectedTab: ProjectSettingsTab = .format
    @State private var customWidth = ""
    @State private var customHeight = ""
    @State private var selectedAspect = "1:1"

    private let backgrounds = ["#090B0F", "#000000", "#FFFFFF", "#202B36", "#163A2B", "#382020"]

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Color.white.opacity(0.2)).frame(width: 38, height: 4).padding(.top, 10)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Project Settings").font(.system(size: 17, weight: .bold))
                    Text(project.name).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .frame(width: 32, height: 32).background(FlowTheme.elevated, in: Circle())
                }
                .accessibilityLabel("Close project settings")
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ProjectSettingsTab.allCases) { tab in
                        Button { selectedTab = tab } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.symbol).font(.system(size: 11, weight: .semibold))
                                Text(tab.rawValue).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                            }
                            .foregroundStyle(selectedTab == tab ? FlowTheme.accent : FlowTheme.secondaryText)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(selectedTab == tab ? FlowTheme.accent.opacity(0.12) : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(selectedTab == tab ? FlowTheme.accent.opacity(0.55) : FlowTheme.separator, lineWidth: 0.7))
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 9)
            }

            Rectangle().fill(FlowTheme.separator).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .format: formatContent
                    case .preview: previewContent
                    case .editing: editingContent
                    case .mediaImport: importContent
                    }
                }
                .padding(18)
            }
        }
        .background(FlowTheme.surface)
        .onAppear {
            customWidth = String(project.width)
            customHeight = String(project.height)
            selectedAspect = project.aspectPreset
        }
    }

    private var formatContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("COMPOSITION FORMAT")
            HStack(spacing: 12) {
                CompositionAspectPreview(ratio: aspectValue(selectedAspect)).frame(width: 62, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedAspect == "Custom" ? "Custom composition" : "\(selectedAspect) composition").font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                    Text("\(project.width) × \(project.height) pixels").font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer(minLength: 0)
                Menu {
                    ForEach(["16:9", "9:16", "4:5", "1:1", "4:3", "Custom"], id: \.self) { aspect in
                        Button { selectedAspect = aspect; applyAspect(aspect) } label: {
                            if selectedAspect == aspect { Label(aspect, systemImage: "checkmark") } else { Text(aspect) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) { Text("Change"); Image(systemName: "chevron.down") }
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                        .padding(.horizontal, 11).frame(height: 34)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
                }
            }
            .padding(11).background(FlowTheme.elevated.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            if selectedAspect == "Custom" {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("CUSTOM DIMENSIONS")
                    HStack(spacing: 10) {
                        dimensionField("Width", value: $customWidth)
                        dimensionField("Height", value: $customHeight)
                        Button("Apply") { applyCustomDimensions() }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FlowTheme.accent)
                    }
                    Text("Set a custom canvas size from 16 to 3,840 pixels.")
                        .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                }
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("RESOLUTION")
                    Menu {
                        ForEach(["480p", "720p", "1080p", "1440p", "4K"], id: \.self) { option in Button(option) { applyResolution(option) } }
                    } label: { formatSelectionButton(resolutionLabel) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("FRAME RATE")
                    Menu {
                        ForEach([24, 25, 30, 48, 50, 60, 90, 120], id: \.self) { value in Button("\(value) FPS") { project.frameRate = value } }
                    } label: { formatSelectionButton("\(project.frameRate) FPS") }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    settingLabel("Composition duration")
                    Spacer()
                    Text(durationLabel).font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                FlowRulerSlider(
                    title: "Duration",
                    value: Binding(
                        get: { project.duration },
                        set: { seconds in
                            var updatedProject = project
                            TimelineGraphEngine.setRootCompositionDuration(project: &updatedProject, seconds: seconds)
                            project = updatedProject
                        }
                    ),
                    range: 5...600,
                    step: 1,
                    suffix: "s",
                    tickCount: 25
                )
                Text("This is the configured minimum duration. Timeline content can extend beyond it, but deleting or trimming content will not reduce your configured duration.")
                    .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            }
            sectionTitle("BACKGROUND")
            HStack(spacing: 12) {
                ForEach(backgrounds, id: \.self) { color in
                    Button { project.backgroundHex = color } label: {
                        Circle().fill(Color(hex: color)).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(project.backgroundHex.uppercased() == color ? FlowTheme.accent : Color.white.opacity(0.2), lineWidth: project.backgroundHex.uppercased() == color ? 3 : 1))
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .accessibilityLabel(FlowColorPreset.name(for: color))
                }
            }
            FlowColorPicker(title: "Custom background", hex: $project.backgroundHex)
        }
    }

    private var previewContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 5) {
                sectionTitle("PREVIEW QUALITY")
                Text("Choose the preview resolution independently of final render quality. Auto adapts the preview scale using measured render cost and device headroom.")
                    .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                previewQualityOption("Auto", subtitle: "Adapts preview scale to render time and available device headroom.", symbol: "sparkles")
                previewQualityOption("Full", subtitle: "100% of the composition resolution. Sharpest preview, highest workload.", symbol: "viewfinder")
                previewQualityOption("Half", subtitle: "50% width and height. A balanced choice for most projects.", symbol: "square.resize")
                previewQualityOption("Quarter", subtitle: "25% width and height. Faster interaction on demanding compositions.", symbol: "square")
                previewQualityOption("Eighth", subtitle: "12.5% width and height. Lowest preview workload for heavy scenes.", symbol: "square.dashed")
                previewQualityOption("Sixteenth", subtitle: "6.25% width and height. Lowest preview workload for demanding scenes.", symbol: "square.dashed.inset.filled")
            }
            .padding(10)
            .background(FlowTheme.elevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("EFFECT COMPARISON PREVIEW")
                Text("Choose the source image used by the Effects panel's 50/50 original and processed comparison.")
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Preview Source", selection: $project.previewSettings.effectPreviewSource) {
                    Text("Current Frame").tag("Current Frame")
                    Text("Project Thumbnail").tag("Project Thumbnail")
                    Text("Flow Default").tag("Flow Default")
                }
                .pickerStyle(.segmented)
                .tint(FlowTheme.accent)
            }
            .padding(12)
            .background(FlowTheme.elevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            settingsToggle("Lock Composition Scale", detail: "Disable pinch zoom and double-tap reset in the composition viewer.", value: $project.previewSettings.lockCompositionScale)
            FlowUnavailableFeatureRow(
                title: "Motion Blur",
                detail: "Shutter and sample values are stored, but the preview and export renderers do not apply motion blur yet.",
                symbol: "circle.dashed",
                statusLabel: "NO RENDERER"
            )
        }
    }

    private var editingContent: some View {
        VStack(alignment: .leading, spacing: 17) {
            sectionTitle("TIMELINE BEHAVIOR")
            settingsToggle(
                "Clip Snapping",
                detail: "Snap moved and trimmed clip edges to neighboring clip boundaries.",
                value: $project.editingSettings.clipSnapping
            )
            settingsToggle(
                "Magnetic Timeline",
                detail: "Snap clips and trim edges to the playhead and timeline markers.",
                value: $project.editingSettings.magneticTimeline
            )

            sectionTitle("KEYFRAMES")
            settingsToggle(
                "Keyframe All Layers",
                detail: "Add transform keyframes to every unlocked layer when you add a keyframe.",
                value: $project.editingSettings.keyframeAllLayers
            )

            sectionTitle("TIMELINE TOOLS")
            VStack(alignment: .leading, spacing: 8) {
                Text("Remove Empty Gaps")
                    .font(.system(size: 12, weight: .semibold))
                Text("Close empty spaces between clips on each layer without changing source in-points, clip durations or overlaps.")
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.secondaryText)
                Button(action: removeEmptyGaps) {
                    Label("Remove Empty Gaps", systemImage: "arrow.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(FlowEditorControlButtonStyle())
                .foregroundStyle(FlowTheme.primaryText)
                .disabled(!hasEmptyGaps)
                .opacity(hasEmptyGaps ? 1 : 0.45)
            }
        }
    }

    private var importContent: some View {
        VStack(alignment: .leading, spacing: 17) {
            sectionTitle("VIDEO PROXY GENERATION")
            settingsToggle(
                "Use 540p Video Proxies",
                detail: "Generate disk-backed proxies for 1080p and high-bitrate clips. Proxies are preview-only; final renders always use original media.",
                value: $project.previewSettings.useVideoProxies
            )
            Text("Proxy generation is limited to high-resolution or high-bitrate video. Images, audio and smaller clips remain on their original media.")
                .font(.system(size: 10))
                .foregroundStyle(FlowTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hasEmptyGaps: Bool {
        project.compositions.contains { composition in
            composition.layers.contains { TimelineEngine.hasEmptyGaps(in: $0.clips) }
        }
    }

    private func removeEmptyGaps() {
        for compositionIndex in project.compositions.indices {
            var composition = project.compositions[compositionIndex]
            for layerIndex in composition.layers.indices {
                composition.layers[layerIndex].clips = TimelineEngine.removeEmptyGaps(
                    from: composition.layers[layerIndex].clips
                )
            }
            composition.revision += 1
            project.compositions[compositionIndex] = composition
        }
    }

    private func previewQualityOption(_ quality: String, subtitle: String, symbol: String) -> some View {
        let selected = project.previewSettings.quality == quality || (quality == "Sixteenth" && project.previewSettings.quality == "1/16")
        return Button {
            project.previewSettings.quality = quality
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.secondaryText)
                    .frame(width: 30, height: 30)
                    .background(selected ? FlowTheme.accent.opacity(0.12) : FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(quality).font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                    Text(subtitle).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.subtleText)
            }
            .padding(9)
            .background(selected ? FlowTheme.accent.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? FlowTheme.accent.opacity(0.45) : FlowTheme.separator, lineWidth: 1))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }

    private var isCustomAspect: Bool {
        !["16:9", "9:16", "4:5", "1:1", "4:3"].contains {
            abs(Double(project.width) / Double(max(project.height, 1)) - aspectValue($0)) < 0.015
        }
    }

    private func formatSelectionButton(_ value: String) -> some View {
        HStack(spacing: 6) {
            Text(value).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.primaryText)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(FlowTheme.secondaryText)
        }
        .padding(.horizontal, 10).frame(height: 38)
        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private var resolutionLabel: String {
        let shortSide = min(project.width, project.height)
        switch shortSide {
        case ..<600: return "480p"
        case ..<900: return "720p"
        case ..<1200: return "1080p"
        case ..<1900: return "1440p"
        default: return "4K"
        }
    }

    private var durationLabel: String {
        let seconds = Int(project.duration)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func aspectValue(_ aspect: String) -> Double {
        switch aspect {
        case "16:9": return 16.0 / 9.0
        case "9:16": return 9.0 / 16.0
        case "4:5": return 4.0 / 5.0
        case "4:3": return 4.0 / 3.0
        case "Custom": return Double(project.width) / Double(max(project.height, 1))
        default: return 1
        }
    }

    private func applyAspect(_ aspect: String) {
        project.aspectPreset = aspect
        guard aspect != "Custom" else { return }
        let dimensions: (Int, Int)
        switch aspect {
        case "16:9": dimensions = (16, 9)
        case "9:16": dimensions = (9, 16)
        case "4:5": dimensions = (4, 5)
        case "4:3": dimensions = (4, 3)
        default: dimensions = (1, 1)
        }
        let shortSide = min(project.width, project.height)
        if dimensions.0 >= dimensions.1 {
            project.width = max(1, Int((Double(shortSide) * Double(dimensions.0) / Double(dimensions.1)).rounded()))
            project.height = shortSide
        } else {
            project.width = shortSide
            project.height = max(1, Int((Double(shortSide) * Double(dimensions.1) / Double(dimensions.0)).rounded()))
        }
        customWidth = String(project.width)
        customHeight = String(project.height)
    }

    private func applyResolution(_ label: String) {
        let shortSide: Int
        switch label {
        case "480p": shortSide = 480
        case "720p": shortSide = 720
        case "1440p": shortSide = 1440
        case "4K": shortSide = 2160
        default: shortSide = 1080
        }
        let ratio = Double(project.width) / Double(max(project.height, 1))
        if ratio >= 1 {
            project.height = shortSide
            project.width = Int((Double(shortSide) * ratio).rounded())
        } else {
            project.width = shortSide
            project.height = Int((Double(shortSide) / ratio).rounded())
        }
        customWidth = String(project.width)
        customHeight = String(project.height)
    }

    private func applyCustomDimensions() {
        guard let width = Int(customWidth), let height = Int(customHeight),
              (16...3840).contains(width), (16...3840).contains(height) else { return }
        project.width = width
        project.height = height
        project.aspectPreset = "Custom"
    }

    private func numericSetting(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, suffix: String) -> some View {
        FlowRulerSlider(title: title, value: value, range: range, step: step, suffix: suffix)
    }

    private func settingsToggle(_ title: String, detail: String, value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            }
        }
        .tint(FlowTheme.accent)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 9, weight: .bold)).tracking(1.3).foregroundStyle(FlowTheme.secondaryText)
    }

    private func settingLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .medium))
    }

    private func dimensionField(_ title: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
            TextField(title, text: value).keyboardType(.numberPad)
                .padding(9).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct NumericEntry: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let suffix: String
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text)
            .keyboardType(.decimalPad)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            .onAppear { syncText() }
            .onChange(of: value) { if !isFocused { syncText() } }
            .onChange(of: text) { _, newValue in if let parsed = Double(newValue), range.contains(parsed) { value = parsed } }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
            .onSubmit { commit(); isFocused = false }
                }

    private func syncText() {
        text = value.rounded() == value ? String(Int(value)) + suffix : String(format: "%.1f%@", value, suffix)
    }

    private func commit() {
        let cleaned = text.replacingOccurrences(of: suffix, with: "")
        if let parsed = Double(cleaned) { value = min(max(parsed, range.lowerBound), range.upperBound) }
        syncText()
    }
}


private struct CompositionAspectPreview: View {
    let ratio: Double
    var body: some View {
        GeometryReader { geometry in
            let safeRatio = min(max(ratio, 0.25), 4)
            let width = safeRatio >= 1 ? geometry.size.width : geometry.size.height * safeRatio
            let height = safeRatio >= 1 ? geometry.size.width / safeRatio : geometry.size.height
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(FlowTheme.accent.opacity(0.16))
                .frame(width: min(width, geometry.size.width), height: min(height, geometry.size.height))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(FlowTheme.accent, lineWidth: 1.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.spring(response: 0.32, dampingFraction: 0.74), value: safeRatio)
        }
    }
}
