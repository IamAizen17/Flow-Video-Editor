import SwiftUI

private struct AspectPreset: Identifiable {
    let title: String
    let width: Int
    let height: Int
    var id: String { title }
}

struct NewProjectPanel: View {
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("flow.defaults.aspect") private var defaultAspect = "1:1"
    @AppStorage("flow.defaults.resolution") private var defaultResolution = "1080p"
    @AppStorage("flow.defaults.fps") private var defaultFPS = 30
    @AppStorage("flow.defaults.background") private var defaultBackground = "#090B0F"
    @AppStorage("flow.customization.reduceMotion") private var reduceMotion = false

    let onCreated: (EditorProject) -> Void
    @State private var name = ""
    @State private var aspect = "1:1"
    @State private var resolution = "1080p"
    @State private var frameRate = 30
    @State private var background = "#090B0F"
    @State private var customWidth = "1080"
    @State private var customHeight = "1080"
    @State private var didLoadDefaults = false
    @State private var showingCustomBackgroundPicker = false

    private let aspects = [
        AspectPreset(title: "16:9", width: 16, height: 9),
        AspectPreset(title: "9:16", width: 9, height: 16),
        AspectPreset(title: "4:5", width: 4, height: 5),
        AspectPreset(title: "1:1", width: 1, height: 1),
        AspectPreset(title: "4:3", width: 4, height: 3),
        AspectPreset(title: "Custom", width: 1, height: 1)
    ]
    private let resolutions = ["480p", "720p", "1080p", "1440p", "4K"]
    private let frameRates = [24, 25, 30, 48, 50, 60, 90, 120]
    private let backgrounds = ["#090B0F", "#000000", "#FFFFFF", "#202B36", "#163A2B", "#382020"]

    private var selectedAspectDimensions: (Int, Int) {
        if aspect == "Custom" { return (Int(customWidth) ?? 1080, Int(customHeight) ?? 1080) }
        let preset = aspects.first { $0.title == aspect } ?? aspects[3]
        return (preset.width, preset.height)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("NEW PROJECT")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(FlowTheme.accent)
                        Text("New composition")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        FlowSectionLabel(title: "Project Name")
                        TextField("Untitled Project", text: $name)
                            .font(.system(size: 13, weight: .medium))
                            .textInputAutocapitalization(.words)
                            .padding(.horizontal, 11)
                            .frame(height: 38)
                            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        FlowSectionLabel(title: "ASPECT RATIO")
                        HStack(spacing: 11) {
                            AspectPreview(width: selectedAspectDimensions.0, height: selectedAspectDimensions.1, selected: true)
                                .frame(width: 58, height: 42)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(aspect).font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text("\(resolvedDimensions().width) × \(resolvedDimensions().height)")
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundStyle(FlowTheme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Menu {
                                ForEach(aspects) { preset in
                                    Button {
                                        if reduceMotion { aspect = preset.title }
                                        else { withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) { aspect = preset.title } }
                                    } label: {
                                        if aspect == preset.title { Label(preset.title, systemImage: "checkmark") }
                                        else { Text(preset.title) }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text("Change")
                                    Image(systemName: "chevron.down")
                                }
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                                .padding(.horizontal, 11).frame(height: 34)
                                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
                            }
                            .accessibilityLabel("Change aspect ratio")
                        }
                        .padding(10)
                        .background(FlowTheme.elevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(FlowTheme.separator, lineWidth: 0.8))
                        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.76), value: aspect)
                    }

                    if aspect == "Custom" {
                        HStack(spacing: 9) {
                            dimensionField("Width", value: $customWidth)
                            dimensionField("Height", value: $customHeight)
                        }
                    }

                    HStack(spacing: 9) {
                        VStack(alignment: .leading, spacing: 6) {
                            FlowSectionLabel(title: "Resolution")
                            Menu {
                                ForEach(resolutions, id: \.self) { value in
                                    Button(value) { resolution = value }
                                }
                            } label: { settingValue(resolution) }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            FlowSectionLabel(title: "Frame Rate")
                            Menu {
                                ForEach(frameRates, id: \.self) { value in
                                    Button("\(value) FPS") { frameRate = value }
                                }
                            } label: { settingValue("\(frameRate) FPS") }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        FlowSectionLabel(title: "Background")
                        HStack(spacing: 12) {
                            ForEach(backgrounds, id: \.self) { color in
                                Button { background = color } label: {
                                    Circle()
                                        .fill(Color(hex: color))
                                        .frame(width: 27, height: 27)
                                        .overlay(Circle().stroke(background == color ? FlowTheme.accent : FlowTheme.separator, lineWidth: background == color ? 2 : 1))
                                        .overlay {
                                            if background == color {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundStyle(color == "#FFFFFF" ? .black : .white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Background \(FlowColorPreset.name(for: color))")
                            }
                            Button { showingCustomBackgroundPicker = true } label: {
                                Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(FlowTheme.primaryText).frame(width: 27, height: 27)
                                    .background(FlowTheme.elevated, in: Circle())
                                    .overlay(Circle().stroke(FlowTheme.accent.opacity(0.7), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Choose custom background colour")
                            .popover(isPresented: $showingCustomBackgroundPicker) {
                                FlowColorPicker(title: "Custom background", hex: $background)
                                    .padding(14).frame(width: 280)
                                    .presentationCompactAdaptation(.popover)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    if let error = store.lastError {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(FlowTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: createProject) {
                    HStack {
                        Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                        Text("Create Composition").font(.system(size: 12, weight: .bold))
                        Spacer()
                        Text(dimensionsLabel)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .opacity(0.8)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(!isConfigurationValid)
                .opacity(isConfigurationValid ? 1 : 0.45)
                .padding(.horizontal, 16)
                .padding(.top, 9)
                .padding(.bottom, 7)
                .background(FlowTheme.surface)
                .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 0.8) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .frame(width: 36, height: 36)
                            .background(FlowTheme.surface, in: Circle())
                            .overlay(Circle().stroke(FlowTheme.separator, lineWidth: 1))
                    }
                    .accessibilityLabel("Close new project")
                }
                ToolbarItem(placement: .principal) {
                    Text("NEW COMPOSITION")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(FlowTheme.secondaryText)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            guard !didLoadDefaults else { return }
            aspect = defaultAspect
            resolution = defaultResolution
            frameRate = defaultFPS
            background = defaultBackground
            didLoadDefaults = true
        }
    }

    private var isConfigurationValid: Bool {
        let dimensions = resolvedDimensions()
        return dimensions.width >= 16 && dimensions.height >= 16
            && dimensions.width <= 3840 && dimensions.height <= 3840
            && (1...120).contains(frameRate)
    }

    private var dimensionsLabel: String {
        let dimensions = resolvedDimensions()
        return "\(dimensions.width) × \(dimensions.height) · \(frameRate) FPS"
    }

    private func createProject() {
        guard isConfigurationValid else { return }
        let dimensions = resolvedDimensions()
        let project = store.createProject(
            name: name,
            width: dimensions.width,
            height: dimensions.height,
            frameRate: frameRate,
            backgroundHex: background,
            aspectPreset: aspect
        )
        if let project { onCreated(project) }
    }

    private func resolvedDimensions() -> (width: Int, height: Int) {
        if aspect == "Custom" {
            return (Int(customWidth) ?? 0, Int(customHeight) ?? 0)
        }
        let preset = aspects.first { $0.title == aspect } ?? aspects[3]
        let shortSide: Int
        switch resolution {
        case "480p": shortSide = 480
        case "720p": shortSide = 720
        case "1440p": shortSide = 1440
        case "4K": shortSide = 2160
        default: shortSide = 1080
        }
        if preset.width >= preset.height {
            return (max(1, Int((Double(shortSide) * Double(preset.width) / Double(preset.height)).rounded())), shortSide)
        }
        return (shortSide, max(1, Int((Double(shortSide) * Double(preset.height) / Double(preset.width)).rounded())))
    }

    private func settingValue(_ value: String) -> some View {
        HStack(spacing: 6) {
            Text(value).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.primaryText)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(FlowTheme.secondaryText)
        }
        .padding(.horizontal, 10)
        .frame(height: 39)
        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func dimensionField(_ title: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            FlowSectionLabel(title: title)
            TextField(title, text: value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .keyboardType(.numberPad)
                .padding(10)
                .frame(height: 39)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
    }
}

private struct AspectPreview: View {
    @AppStorage("flow.customization.reduceMotion") private var reduceMotion = false
    let width: Int
    let height: Int
    let selected: Bool

    var body: some View {
        GeometryReader { geometry in
            let ratio = CGFloat(width) / CGFloat(max(height, 1))
            let frameWidth = ratio >= 1 ? geometry.size.width : geometry.size.height * ratio
            let frameHeight = ratio >= 1 ? geometry.size.width / ratio : geometry.size.height
            RoundedRectangle(cornerRadius: 3)
                .fill(selected ? FlowTheme.accent.opacity(0.18) : FlowTheme.elevated)
                .frame(width: min(frameWidth, geometry.size.width), height: min(frameHeight, geometry.size.height))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(selected ? FlowTheme.accent : FlowTheme.secondaryText.opacity(0.35), lineWidth: selected ? 2 : 1))
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.74), value: ratio)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
