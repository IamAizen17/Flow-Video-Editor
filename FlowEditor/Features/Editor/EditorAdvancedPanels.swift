import SwiftUI
import UniformTypeIdentifiers
import Photos
import UniformTypeIdentifiers

struct AudioLayerSettingsPanel: View {
    let settings: TimelineAudioSettings
    let frameRate: Int
    let currentFrame: Int
    let layerStartFrame: Int
    @Binding private var viewport: TimelineViewportModel
    let onSeekFrame: (Int) -> Void
    let onChange: (TimelineAudioSettings) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var volume: Double
    @State private var volumeKeyframes: [TimelineKeyframe]
    @State private var gainGraphViewportState = TimelineGraphViewportState()
    @State private var effects: [AudioEffectPackage]
    @State private var showingGainGraph = false
    @State private var isMuted: Bool
    @State private var fadeInFrames: Double
    @State private var fadeOutFrames: Double

    init(settings: TimelineAudioSettings, frameRate: Int, currentFrame: Int = 0, layerStartFrame: Int = 0, viewport: Binding<TimelineViewportModel>, onSeekFrame: @escaping (Int) -> Void = { _ in }, onChange: @escaping (TimelineAudioSettings) -> Void) {
        self.settings = settings
        self.frameRate = TimelineTimebase.normalizedFrameRate(frameRate)
        self.currentFrame = max(currentFrame, 0)
        self.layerStartFrame = max(layerStartFrame, 0)
        self._viewport = viewport
        self.onSeekFrame = onSeekFrame
        self.onChange = onChange
        _volume = State(initialValue: settings.volume)
        _volumeKeyframes = State(initialValue: settings.volumeKeyframes ?? [])
        _effects = State(initialValue: settings.effects ?? [])
        _isMuted = State(initialValue: settings.isMuted)
        _fadeInFrames = State(initialValue: Double(settings.fadeInFrames))
        _fadeOutFrames = State(initialValue: Double(settings.fadeOutFrames))
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform").font(.system(size: 18)).foregroundStyle(FlowTheme.accent)
                            .frame(width: 42, height: 42).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("AUDIO MIX").font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.2).foregroundStyle(FlowTheme.accent)
                            Text("Layer gain and timing").font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                        }
                        Spacer()
                        Text(isMuted ? "MUTED" : "ACTIVE")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(isMuted ? .red : FlowTheme.accent)
                    }
                    .padding(14)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 14))

                    EffectParameterControl(
                        parameter: EffectParameterDefinition(key: "volume", title: "Volume", range: 0...4, step: 0.01, suffix: "×"),
                        value: volume
                    ) { value in
                        volume = value
                        commit()
                    }

                    HStack(spacing: 10) {
                        Button {
                            if volumeKeyframes.isEmpty, currentFrame > 0 {
                                volumeKeyframes = TimelineGraphEngine.addKeyframe(
                                    volumeKeyframes,
                                    property: "audioVolume",
                                    frame: 0,
                                    values: [volume]
                                )
                            }
                            volumeKeyframes = TimelineGraphEngine.addKeyframe(
                                volumeKeyframes,
                                property: "audioVolume",
                                frame: currentFrame,
                                values: [volume]
                            )
                            commit()
                            showingGainGraph = true
                        } label: {
                            Label("Add Gain Keyframe", systemImage: "plus.diamond")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(FlowTheme.accent)

                        if !volumeKeyframes.isEmpty {
                            Button("Graph Editor") { showingGainGraph = true }
                                .buttonStyle(.bordered)
                        }
                        Spacer(minLength: 0)
                        Text("\(volumeKeyframes.count) keys")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("AUDIO EFFECT CHAIN")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(FlowTheme.secondaryText)
                            Spacer()
                            Menu {
                                ForEach(AudioEffectPackageKind.allCases) { kind in
                                    Button {
                                        effects.append(AudioEffectPackage(kind: kind))
                                        commit()
                                    } label: {
                                        Label(kind.title, systemImage: "waveform")
                                    }
                                }
                            } label: {
                                Label("Add Effect", systemImage: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        if effects.isEmpty {
                            Text("Add a parametric EQ, reverb or delay. Effects are ordered and processed per audio layer.")
                                .font(.system(size: 11))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                        ForEach(effects) { effect in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(effect.kind.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(FlowTheme.primaryText)
                                    Spacer()
                                    Toggle("Enabled", isOn: effectEnabledBinding(effect.id))
                                        .labelsHidden()
                                        .toggleStyle(FlowEffectToggleStyle())
                                    Button(role: .destructive) {
                                        effects.removeAll { $0.id == effect.id }
                                        commit()
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                }
                                if effect.isEnabled {
                                    switch effect.kind {
                                    case .parametricEQ:
                                        ForEach(1...3, id: \.self) { band in
                                            VStack(alignment: .leading, spacing: 7) {
                                                Toggle("Band \(band)", isOn: parameterBoolBinding(effect.id, key: "band\(band)Enabled"))
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .toggleStyle(FlowEffectToggleStyle())
                                                if effect.parameters["band\(band)Enabled", default: 1] >= 0.5 {
                                                    FlowRulerSlider(title: "Frequency", value: parameterBinding(effect.id, key: "band\(band)Frequency", fallback: [120, 1_000, 8_000][band - 1]), range: 20...24_000, step: 1, suffix: " Hz")
                                                    FlowRulerSlider(title: "Bandwidth", value: parameterBinding(effect.id, key: "band\(band)Bandwidth", fallback: 1), range: 0.05...5, step: 0.05, suffix: " oct")
                                                    FlowRulerSlider(title: "Boost / Cut", value: parameterBinding(effect.id, key: "band\(band)BoostCut", fallback: 0), range: -96...24, step: 0.5, suffix: " dB")
                                                }
                                            }
                                        }
                                    case .reverb:
                                        Picker("Room", selection: presetBinding(effect.id)) {
                                            Text("Small Room").tag(0.0)
                                            Text("Medium Room").tag(1.0)
                                            Text("Large Room").tag(2.0)
                                            Text("Medium Hall").tag(3.0)
                                            Text("Large Hall").tag(4.0)
                                            Text("Plate").tag(5.0)
                                            Text("Cathedral").tag(6.0)
                                        }
                                        .pickerStyle(.menu)
                                        FlowRulerSlider(title: "Wet / Dry", value: parameterBinding(effect.id, key: "wetDryMix", fallback: 25), range: 0...100, step: 1, suffix: "%")
                                    case .delay:
                                        delayEffectControls(for: effect)
                                    }
                                }
                            }
                            .padding(12)
                            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 11))
                        }
                    }
                    .padding(14)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))

                    Toggle(isOn: $isMuted) {
                        Label("Mute Layer", systemImage: "speaker.slash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                    }
                    .tint(FlowTheme.accent)
                    .padding(14)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .onChange(of: isMuted) { _ in commit() }

                    EffectParameterControl(
                        parameter: EffectParameterDefinition(key: "fadeIn", title: "Fade In", range: 0...300, step: 1, suffix: " f"),
                        value: fadeInFrames
                    ) { value in
                        fadeInFrames = value
                        commit()
                    }
                    EffectParameterControl(
                        parameter: EffectParameterDefinition(key: "fadeOut", title: "Fade Out", range: 0...300, step: 1, suffix: " f"),
                        value: fadeOutFrames
                    ) { value in
                        fadeOutFrames = value
                        commit()
                    }
                    Text("Fade in: \(TimelineTimebase.seconds(for: Int(fadeInFrames), frameRate: frameRate), specifier: "%.2f") s  ·  Fade out: \(TimelineTimebase.seconds(for: Int(fadeOutFrames), frameRate: frameRate), specifier: "%.2f") s")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                .padding(16)
            }
            .background(FlowTheme.background)
            .navigationTitle("Audio Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(FlowTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingGainGraph) {
            TimelineGraphEditorPanel(
                keyframes: $volumeKeyframes,
                currentFrame: currentFrame,
                frameRate: frameRate,
                initialProperty: "audioVolume",
                layerStartFrame: layerStartFrame,
                viewport: $viewport,
                curveViewportState: $gainGraphViewportState,
                onSeekFrame: onSeekFrame,
                onPreviewChange: { updated in
                    volumeKeyframes = updated
                    commit()
                },
                onApply: { updated in
                    volumeKeyframes = updated
                    commit()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func delayFeedbackField(effectID: UUID) -> some View {
        let feedback = parameterBinding(effectID, key: "feedback", fallback: 20)
        return HStack {
            Text("Feedback")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FlowTheme.secondaryText)
            Spacer()
            TextField("Feedback", value: feedback, format: FloatingPointFormatStyle<Double>.number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 96)
        }
    }

    private func effectEnabledBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { effects.first(where: { $0.id == id })?.isEnabled ?? false },
            set: { value in
                guard let index = effects.firstIndex(where: { $0.id == id }) else { return }
                effects[index].isEnabled = value
                commit()
            }
        )
    }

    private func parameterBoolBinding(_ id: UUID, key: String) -> Binding<Bool> {
        Binding(
            get: { (effects.first(where: { $0.id == id })?.parameters[key] ?? 0) >= 0.5 },
            set: { value in setParameter(id, key: key, value: value ? 1 : 0) }
        )
    }

    private func parameterBinding(_ id: UUID, key: String, fallback: Double) -> Binding<Double> {
        Binding(
            get: { effects.first(where: { $0.id == id })?.parameters[key] ?? fallback },
            set: { value in setParameter(id, key: key, value: value) }
        )
    }

    private func presetBinding(_ id: UUID) -> Binding<Double> {
        parameterBinding(id, key: "preset", fallback: 1)
    }

    private func setParameter(_ id: UUID, key: String, value: Double) {
        guard let index = effects.firstIndex(where: { $0.id == id }), value.isFinite else { return }
        effects[index].parameters[key] = value
        commit()
    }

    private func commit() {
        onChange(TimelineAudioSettings(
            volume: volume,
            isMuted: isMuted,
            fadeInFrames: Int(fadeInFrames.rounded()),
            fadeOutFrames: Int(fadeOutFrames.rounded()),
            volumeKeyframes: volumeKeyframes,
            effects: effects
        ))
    }
}

@MainActor
struct CompositionExportPanel: View {
    private enum ExportOutputKind: Equatable {
        case video
        case projectFile
    }

    let project: EditorProject
    let composition: TimelineComposition
    let repository: ProjectRepository
    @ObservedObject var service: CompositionExportService
    @ObservedObject var queueService: RenderQueueService
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ProjectStore
    @State private var selectedResolution = "Original"
    @State private var selectedOutput: ExportOutputKind = .video
    @State private var showingVideoSettings = false
    @State private var showingProjectPackageExport = false
    @State private var showingProjectFileExporter = false
    @State private var exportDocument: FlowProjectDocument?
    @State private var isPreparingPackage = false
    @State private var selectedFrameRate: Int
    @State private var selectedQuality = "High"
    @State private var exportedURL: URL?
    @State private var errorMessage: String?
    @State private var saveMessage: String?
    @State private var isSaving = false
    @State private var renderStartedAt: Date?
    @State private var lastProgressAt: Date?
    @State private var lastProgress = 0.0
    @State private var smoothedSecondsPerProgress: Double?
    @State private var renderClock = Date()
    @State private var availableStorageBytes: Int64?
    @State private var isCheckingStorage = true
    @State private var estimatedOutputBytes: Int64 = 0
    @AppStorage("flow.export.autoSaveToPhotos") private var autoSaveRendersToPhotos = true
    @State private var savingQueueJobIDs: Set<UUID> = []
    @State private var queuePhotoSaveMessages: [UUID: String] = [:]

    private let resolutions = ["Original", "480p", "720p", "1080p", "1440p", "2160p"]
    private let qualities = ["Low", "Medium", "High", "Ultra"]

    init(
        project: EditorProject,
        composition: TimelineComposition,
        repository: ProjectRepository,
        service: CompositionExportService,
        queueService: RenderQueueService
    ) {
        self.project = project
        self.composition = composition
        self.repository = repository
        self.service = service
        _queueService = ObservedObject(wrappedValue: queueService)
        _selectedFrameRate = State(initialValue: composition.frameRate)
    }

    private var frameRateOptions: [Int] {
        Array(Set([24, 30, 60, 120, composition.frameRate])).sorted()
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        if service.isExporting {
                            exportingContent
                        } else if let exportedURL {
                            completedContent(url: exportedURL)
                        } else if showingVideoSettings {
                            settingsContent
                        } else {
                            outputSelectionContent
                        }
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Color.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .background(FlowTheme.background)

                if !service.isExporting && exportedURL == nil {
                    exportFooter
                }
            }
            .background(FlowTheme.background)
            .navigationTitle(showingVideoSettings ? "Video" : "Export & Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if showingVideoSettings {
                        Button {
                            showingVideoSettings = false
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .accessibilityLabel("Back to export formats")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(FlowTheme.accent)
                        .disabled(service.isExporting || isPreparingPackage)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(service.isExporting || isPreparingPackage)
        .onChange(of: service.progress, perform: updateRenderEstimate)
        .onChange(of: selectedResolution) { _ in updateEstimatedOutputSize() }
        .onChange(of: selectedQuality) { _ in updateEstimatedOutputSize() }
        .onChange(of: selectedFrameRate) { _ in updateEstimatedOutputSize() }
        .task {
            await refreshAvailableStorage()
            updateEstimatedOutputSize()
        }
        .task(id: service.isExporting || queueService.isWorking) {
            while service.isExporting || queueService.isWorking {
                renderClock = Date()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onDisappear { if service.isExporting { service.cancel() } }
        .sheet(isPresented: $showingProjectPackageExport) {
            ProjectPackageExportSheet(projectName: project.name) { includeMedia in
                isPreparingPackage = true
                Task { @MainActor in
                    let data = await store.exportProject(project, includeMedia: includeMedia)
                    isPreparingPackage = false
                    guard let data else {
                        errorMessage = store.lastError ?? "Project package export failed."
                        AppFeedbackCenter.shared.presentError("Project export failed", errorMessage ?? "Unknown error")
                        return
                    }
                    exportDocument = FlowProjectDocument(data: data)
                    showingProjectFileExporter = true
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .fileExporter(
            isPresented: $showingProjectFileExporter,
            document: exportDocument,
            contentType: .data,
            defaultFilename: project.name.replacingOccurrences(of: " ", with: "-") + ".flowproj"
        ) { result in
            switch result {
            case .success:
                AppFeedbackCenter.shared.presentSuccess("Project exported", "The Flow project package was saved successfully.")
            case .failure(let error):
                errorMessage = "Project export failed: \(error.localizedDescription)"
                AppFeedbackCenter.shared.presentError("Project export failed", error.localizedDescription)
            }
        }
    }

    private var outputSelectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Image(systemName: "film")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(FlowTheme.accent)
                        .frame(width: 36, height: 36)
                        .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("\(project.width) × \(project.height) · \(project.frameRate) FPS")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                }
                Rectangle().fill(FlowTheme.separator).frame(height: 0.8)
                metricRow("AVAILABLE SPACE", value: availableStorageLabel)
                metricRow("FILE SIZE (ESTIMATE)", value: estimatedOutputBytes > 0 ? ByteCountFormatter.string(fromByteCount: estimatedOutputBytes, countStyle: .file) : "Calculating…")
            }
            .padding(12)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(FlowTheme.separator, lineWidth: 0.8))

            Button { selectedOutput = .video } label: {
                outputOption(
                    title: "Video",
                    subtitle: "MP4 · H.264",
                    symbol: "film",
                    selected: selectedOutput == .video
                )
            }
            .buttonStyle(FlowEditorControlButtonStyle())

            Button { selectedOutput = .projectFile } label: {
                outputOption(
                    title: "Project File",
                    subtitle: ".flowproj · Editable project with optional media",
                    symbol: "doc.on.doc",
                    selected: selectedOutput == .projectFile
                )
            }
            .buttonStyle(FlowEditorControlButtonStyle())

            FlowUnavailableFeatureRow(
                title: "Current Frame as PNG",
                detail: "Still-image rendering and share/save integration are not implemented.",
                symbol: "photo",
                statusLabel: "NO ENCODER"
            )
            FlowUnavailableFeatureRow(
                title: "Image Sequence",
                detail: "Numbered PNG frame export and archive packaging are not implemented.",
                symbol: "square.stack.3d.up",
                statusLabel: "NO ENCODER"
            )
            FlowUnavailableFeatureRow(
                title: "GIF",
                detail: "Animated GIF encoding and frame quantization are not implemented.",
                symbol: "play.rectangle",
                statusLabel: "NO ENCODER"
            )
        }
    }

    private func outputOption(title: String, subtitle: String, symbol: String, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.secondaryText)
                .frame(width: 34, height: 34)
                .background(selected ? FlowTheme.accent.opacity(0.12) : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.subtleText)
        }
        .padding(10)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? FlowTheme.accent : FlowTheme.separator, lineWidth: selected ? 1.2 : 0.8))
    }

    private var exportFooter: some View {
        Button {
            if showingVideoSettings {
                startExport()
            } else if selectedOutput == .video {
                showingVideoSettings = true
            } else {
                showingProjectPackageExport = true
            }
        } label: {
            HStack(spacing: 8) {
                if isPreparingPackage { ProgressView().tint(.white) }
                else { Image(systemName: "square.and.arrow.up") }
                Text(isPreparingPackage ? "Preparing…" : "Export")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
        .disabled(isPreparingPackage || (showingVideoSettings && (queueService.isWorking || queueService.jobs.contains { $0.state == .queued || $0.state == .rendering })))
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .background(FlowTheme.surface)
        .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 0.8) }
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 8) {
                FlowSectionLabel(title: "Output Format", trailing: "Supported")
                HStack(spacing: 9) {
                    Image(systemName: "film")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(FlowTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Video · MP4")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("H.264 video with mixed timeline audio")
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(FlowTheme.accent)
                }
                .padding(9)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.accent.opacity(0.55), lineWidth: 0.8))
                FlowUnavailableFeatureRow(
                    title: "HEVC / H.265",
                    detail: "The current video writer exports H.264 only.",
                    symbol: "film",
                    statusLabel: "NO ENCODER"
                )
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("EXPORT RESOLUTION")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(resolutions, id: \.self) { resolution in
                        selectionButton(resolution, selected: selectedResolution == resolution) {
                            selectedResolution = resolution
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("CODEC")
                HStack(spacing: 8) {
                    Text("H.264 / AVC")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 7))
                    Text("H.265 / HEVC")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.subtleText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])))
                }
                Text("HEVC is unavailable because the current export writer only configures H.264.")
                    .font(.system(size: 8))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("FRAME RATE")
                HStack(spacing: 7) {
                    ForEach(frameRateOptions, id: \.self) { rate in
                        selectionButton("\(rate)", selected: selectedFrameRate == rate) {
                            selectedFrameRate = rate
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("ENCODING QUALITY")
                HStack(spacing: 7) {
                    ForEach(qualities, id: \.self) { quality in
                        selectionButton(quality, selected: selectedQuality == quality) {
                            selectedQuality = quality
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(FlowTheme.accent)
                Text("H.264 MP4 · Timeline audio is mixed and included when present.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
            }
            .padding(12)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            VStack(spacing: 8) {
                metricRow("AVAILABLE STORAGE", value: availableStorageLabel)
                metricRow("ESTIMATED OUTPUT", value: estimatedOutputBytes > 0 ? ByteCountFormatter.string(fromByteCount: estimatedOutputBytes, countStyle: .file) : "Calculating…")
                metricRow("RENDER TIME", value: "Live estimate during render")
            }
            .padding(12)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))

            Button(action: queueRender) {
                Label("Add to Render Queue", systemImage: "text.badge.plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(13)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(FlowTheme.primaryText)
            }
            .buttonStyle(FlowEditorControlButtonStyle())
            renderQueueContent
        }
    }

    private var renderQueueContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RENDER QUEUE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Button(queueService.isPaused ? "Resume" : "Pause after current") {
                    if queueService.isPaused { queueService.resume() }
                    else { queueService.pauseAfterCurrentRender() }
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(FlowTheme.accent)
                .disabled(queueService.jobs.allSatisfy { $0.state != .queued && $0.state != .rendering })
            }
            if queueService.jobs.isEmpty {
                Text("No renders queued yet.")
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.subtleText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(queueService.jobs) { job in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(job.name)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(job.state.title.uppercased())
                                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                                    .foregroundStyle(job.state == .failed ? Color.red : FlowTheme.secondaryText)
                                Text("\(job.settings.width) × \(job.settings.height) · \(job.settings.frameRate) FPS")
                                    .font(.system(size: 7, weight: .medium, design: .monospaced))
                                    .foregroundStyle(FlowTheme.subtleText)
                            }
                            if job.state == .rendering {
                                ProgressView(value: job.progress)
                                    .tint(FlowTheme.accent)
                                HStack(spacing: 8) {
                                    Text("ELAPSED \(formatDuration(job.startedAt.map { renderClock.timeIntervalSince($0) } ?? 0))")
                                    Spacer(minLength: 2)
                                    Text("LEFT \(job.remainingSeconds.map { formatDuration(max($0 - renderClock.timeIntervalSince(job.progressUpdatedAt ?? renderClock), 0)) } ?? "Calculating…")")
                                }
                                .font(.system(size: 7, weight: .medium, design: .monospaced))
                                .foregroundStyle(FlowTheme.secondaryText)
                            }
                            if let error = job.errorMessage {
                                Text(error)
                                    .font(.system(size: 8))
                                    .foregroundStyle(Color.red)
                                    .lineLimit(2)
                            }
                            if let photoError = job.photoSaveErrorMessage {
                                Text("Photos: \(photoError)")
                                    .font(.system(size: 8))
                                    .foregroundStyle(Color.orange)
                                    .lineLimit(2)
                            }
                            if let message = queuePhotoSaveMessages[job.id] {
                                Text(message)
                                    .font(.system(size: 8))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                    .lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        if job.state == .queued {
                            Button {
                                let index = queueService.jobs.firstIndex(where: { $0.id == job.id }) ?? 0
                                queueService.move(job.id, to: max(index - 1, 0))
                            } label: { Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold)) }
                                .accessibilityLabel("Move render up")
                            Button {
                                let index = queueService.jobs.firstIndex(where: { $0.id == job.id }) ?? 0
                                queueService.move(job.id, to: index + 1)
                            } label: { Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold)) }
                                .accessibilityLabel("Move render down")
                            Button { queueService.cancel(job.id) } label: {
                                Image(systemName: "xmark.circle").font(.system(size: 12))
                            }
                            .accessibilityLabel("Cancel queued render")
                        } else if job.state == .rendering {
                            Button { queueService.cancel(job.id) } label: {
                                Image(systemName: "stop.circle").font(.system(size: 13))
                            }
                            .accessibilityLabel("Cancel render")
                        } else if job.state == .done {
                            ShareLink(item: job.outputURL) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 12))
                            }
                            .accessibilityLabel("Share rendered video")
                            Button { saveQueueVideo(job) } label: {
                                Image(systemName: savingQueueJobIDs.contains(job.id)
                                      ? "hourglass"
                                      : (job.photoSavedAt == nil ? "photo.badge.plus" : "checkmark.circle.fill"))
                                    .font(.system(size: 12))
                            }
                            .disabled(savingQueueJobIDs.contains(job.id) || job.photoSavedAt != nil)
                            .accessibilityLabel(job.photoSavedAt == nil ? "Save queued render to Photos" : "Already saved to Photos")
                            Button { queueService.remove(job.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 9))
                            }
                            .accessibilityLabel("Remove render from history")
                        } else {
                            Button { queueService.retry(job.id) } label: {
                                Image(systemName: "arrow.clockwise").font(.system(size: 12))
                            }
                            .accessibilityLabel("Retry render")
                            Button { queueService.remove(job.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 9))
                            }
                            .accessibilityLabel("Remove render")
                        }
                    }
                    .foregroundStyle(FlowTheme.secondaryText)
                    .padding(10)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            if let error = queueService.persistenceError {
                Text("Queue persistence: \(error)")
                    .font(.system(size: 8))
                    .foregroundStyle(Color.red)
            }
        }
        .padding(12)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))
    }

    private var exportingContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("RENDERING VIDEO")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Text("\(Int(service.progress * 100))%")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.primaryText)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(FlowTheme.elevated)
                    Capsule().fill(FlowTheme.accent)
                        .frame(width: geometry.size.width * service.progress)
                }
            }
            .frame(height: 7)
            HStack {
                metricRow("ELAPSED", value: renderStartedAt.map { formatDuration(renderClock.timeIntervalSince($0)) } ?? "—")
                Spacer()
                metricRow("REMAINING", value: remainingRenderLabel)
            }
            Text("Rendering composition frames, encoding H.264 and muxing timeline audio when present.")
                .font(.system(size: 11))
                .foregroundStyle(FlowTheme.secondaryText)
            Button(role: .destructive) {
                service.cancel()
            } label: {
                Label("Cancel Render", systemImage: "xmark.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(13)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(14)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    private func completedContent(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(FlowTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Render complete")
                        .font(.system(size: 14, weight: .bold))
                    Text(url.lastPathComponent)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            ShareLink(item: url) {
                Label("Share MP4", systemImage: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(13)
                    .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(FlowTheme.background)
            }
            Button {
                saveToPhotos(url)
            } label: {
                Label(
                    isSaving ? "Saving…" : ((saveMessage == "Saved to Photos." || saveMessage == "Automatically saved to Photos.") ? "Saved to Photos" : "Save to Photos"),
                    systemImage: "photo.badge.plus"
                )
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(13)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(FlowTheme.primaryText)
            }
            .disabled(isSaving || saveMessage == "Saved to Photos." || saveMessage == "Automatically saved to Photos.")
            if let saveMessage {
                Text(saveMessage)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.secondaryText)
            }
            Button("Render Another") {
                exportedURL = nil
                errorMessage = nil
                saveMessage = nil
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(FlowTheme.accent)
        }
        .padding(14)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    private var availableStorageLabel: String {
        if isCheckingStorage { return "Checking…" }
        guard let availableStorageBytes else { return "Unavailable" }
        return ByteCountFormatter.string(fromByteCount: availableStorageBytes, countStyle: .file)
    }

    private func refreshAvailableStorage() async {
        let capacity = await Task.detached(priority: .utility) { () -> Int64? in
            do {
                return try URL(fileURLWithPath: NSHomeDirectory())
                    .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage
            } catch {
                return nil
            }
        }.value
        availableStorageBytes = capacity
        isCheckingStorage = false
    }

    private func calculateEstimatedOutputBytes() -> Int64 {
        let outputComposition = TimelineComposition(
            id: composition.id,
            name: composition.name,
            width: dimensions.width,
            height: dimensions.height,
            frameRate: composition.frameRate,
            durationFrames: composition.durationFrames,
            revision: composition.revision,
            layers: composition.layers
        )
        let baseBitrate = Double(CompositionExportSettings.recommended(for: outputComposition).averageBitRate)
        let multiplier: Double
        switch selectedQuality {
        case "Low": multiplier = 0.5
        case "Medium": multiplier = 0.75
        case "Ultra": multiplier = 1.5
        default: multiplier = 1
        }
        let audioBitrate = TimelineAudioScheduler.segments(in: composition, project: project).isEmpty ? 0.0 : 256_000.0
        let frames = TimelineEngine.timelineDurationFrames(for: composition)
        let seconds = Double(frames) / Double(max(composition.frameRate, 1))
        return Int64((((baseBitrate * multiplier + audioBitrate) * seconds / 8) * 1.08).rounded(.up))
    }

    private func updateEstimatedOutputSize() {
        estimatedOutputBytes = calculateEstimatedOutputBytes()
    }

    private var remainingRenderLabel: String {
        guard let secondsPerProgress = smoothedSecondsPerProgress,
              service.progress < 1 else { return service.progress >= 1 ? "00:00" : "Calculating…" }
        let estimatedRemaining = secondsPerProgress * (1 - service.progress)
        let elapsedSinceUpdate = lastProgressAt.map { max(renderClock.timeIntervalSince($0), 0) } ?? 0
        return formatDuration(max(estimatedRemaining - elapsedSinceUpdate, 0))
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let total = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    private func metricRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(FlowTheme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(FlowTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private func updateRenderEstimate(_ progress: Double) {
        let now = Date()
        guard let previousDate = lastProgressAt, progress > lastProgress, progress < 1 else {
            lastProgress = progress
            lastProgressAt = now
            renderClock = now
            return
        }
        let delta = progress - lastProgress
        let sample = now.timeIntervalSince(previousDate) / delta
        if sample.isFinite, sample > 0 {
            smoothedSecondsPerProgress = smoothedSecondsPerProgress.map { $0 * 0.75 + sample * 0.25 } ?? sample
        }
        lastProgress = progress
        lastProgressAt = now
        renderClock = now
    }

    private var dimensions: (width: Int, height: Int) {
        let targetLongEdge: CGFloat
        switch selectedResolution {
        case "480p": targetLongEdge = 854
        case "720p": targetLongEdge = 1280
        case "1080p": targetLongEdge = 1920
        case "1440p": targetLongEdge = 2560
        case "2160p": targetLongEdge = 3840
        default: targetLongEdge = CGFloat(max(composition.width, composition.height))
        }
        let scale = targetLongEdge / CGFloat(max(composition.width, composition.height))
        let width = max(Int((CGFloat(composition.width) * scale).rounded()) & ~1, 2)
        let height = max(Int((CGFloat(composition.height) * scale).rounded()) & ~1, 2)
        return (width, height)
    }

    private func makeSettings() -> CompositionExportSettings {
        let outputComposition = TimelineComposition(
            id: composition.id,
            name: composition.name,
            width: dimensions.width,
            height: dimensions.height,
            frameRate: composition.frameRate,
            durationFrames: composition.durationFrames,
            revision: composition.revision,
            layers: composition.layers
        )
        let recommended = CompositionExportSettings.recommended(for: outputComposition)
        let multiplier: Double
        switch selectedQuality {
        case "Low": multiplier = 0.5
        case "Medium": multiplier = 0.75
        case "Ultra": multiplier = 1.5
        default: multiplier = 1
        }
        return CompositionExportSettings(
            width: dimensions.width,
            height: dimensions.height,
            frameRate: selectedFrameRate,
            averageBitRate: Int(Double(recommended.averageBitRate) * multiplier)
        )
    }

    private func queueRender() {
        errorMessage = nil
        guard !isCheckingStorage else {
            errorMessage = "Checking available storage. Try again in a moment."
            return
        }
        let requiredStorage = calculateEstimatedOutputBytes() * 2
        if let availableStorageBytes, availableStorageBytes < requiredStorage {
            errorMessage = "Not enough free storage for the estimated render and temporary audio files."
            return
        }
        do {
            try queueService.enqueue(
                project: project,
                compositionID: composition.id,
                settings: makeSettings()
            )
        } catch {
            errorMessage = error.localizedDescription
            AppFeedbackCenter.shared.presentError("Could not queue render", error.localizedDescription)
        }
    }

    private func startExport() {
        errorMessage = nil
        guard !isCheckingStorage else {
            errorMessage = "Checking available storage. Try again in a moment."
            return
        }
        let requiredStorage = calculateEstimatedOutputBytes() * 2
        if let availableStorageBytes, availableStorageBytes < requiredStorage {
            errorMessage = "Not enough free storage for the estimated render and temporary audio files."
            return
        }
        renderStartedAt = Date()
        lastProgressAt = renderStartedAt
        lastProgress = 0
        smoothedSecondsPerProgress = nil
        let settings = makeSettings()
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let renderDirectory = documentsDirectory.appendingPathComponent("Flow Renders", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: renderDirectory, withIntermediateDirectories: true)
        } catch {
            errorMessage = "Could not prepare render storage: \(error.localizedDescription)"
            return
        }
        let url = renderDirectory.appendingPathComponent("Flow-\(UUID().uuidString).mp4")
        Task {
            do {
                let completedURL = try await service.export(
                    project: project,
                    compositionID: composition.id,
                    repository: repository,
                    outputURL: url,
                    settings: settings
                )
                exportedURL = completedURL
                if autoSaveRendersToPhotos {
                    isSaving = true
                    do {
                        try await VideoPhotoLibraryService.saveVideo(at: completedURL)
                        saveMessage = "Automatically saved to Photos."
                    } catch {
                        saveMessage = "Render completed, but automatic Photos save failed: \(error.localizedDescription)"
                    }
                    isSaving = false
                }
                AppFeedbackCenter.shared.presentSuccess("Render complete", "\(project.name) was rendered successfully.")
            } catch {
                errorMessage = error.localizedDescription
                AppFeedbackCenter.shared.presentError("Render failed", error.localizedDescription)
            }
        }
    }

    private func saveToPhotos(_ url: URL) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await VideoPhotoLibraryService.saveVideo(at: url)
                saveMessage = "Saved to Photos."
            } catch {
                saveMessage = error.localizedDescription
            }
        }
    }

    private func saveQueueVideo(_ job: RenderQueueJob) {
        guard !savingQueueJobIDs.contains(job.id) else { return }
        savingQueueJobIDs.insert(job.id)
        Task {
            defer { savingQueueJobIDs.remove(job.id) }
            do {
                try await VideoPhotoLibraryService.saveVideo(at: job.outputURL)
                queueService.markPhotoSaved(job.id)
                queuePhotoSaveMessages[job.id] = "Saved to Photos."
            } catch {
                queuePhotoSaveMessages[job.id] = error.localizedDescription
            }
        }
    }

    private func sectionLabel(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(FlowTheme.secondaryText)
    }

    private func selectionButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(selected ? FlowTheme.accent : FlowTheme.surface,
                            in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(selected ? FlowTheme.background : FlowTheme.primaryText)
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .stroke(selected ? FlowTheme.accent : FlowTheme.separator, lineWidth: 1))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }
}

struct LayerBlendSettingsPanel: View {
    let blendMode: TimelineBlendMode
    let opacity: Double
    let onChange: (TimelineBlendMode, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMode: TimelineBlendMode
    @State private var opacityValue: Double

    init(
        blendMode: TimelineBlendMode,
        opacity: Double,
        onChange: @escaping (TimelineBlendMode, Double) -> Void
    ) {
        self.blendMode = blendMode
        self.opacity = min(max(opacity.isFinite ? opacity : 100, 0), 100)
        self.onChange = onChange
        _selectedMode = State(initialValue: blendMode)
        _opacityValue = State(initialValue: min(max(opacity.isFinite ? opacity : 100, 0), 100))
    }

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("BLEND MODE")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(0.9)
                            .foregroundStyle(FlowTheme.secondaryText)
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(TimelineBlendMode.allCases) { mode in
                                Button {
                                    selectedMode = mode
                                    commit()
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(mode.title)
                                            .font(.system(size: 11, weight: .semibold))
                                        Spacer(minLength: 0)
                                        if selectedMode == mode {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 12, weight: .semibold))
                                        }
                                    }
                                    .foregroundStyle(selectedMode == mode ? FlowTheme.background : FlowTheme.primaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .background(selectedMode == mode ? FlowTheme.accent : FlowTheme.surface,
                                                in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10)
                                        .stroke(selectedMode == mode ? FlowTheme.accent : FlowTheme.separator, lineWidth: 1))
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                            }
                        }
                    }
                    EffectParameterControl(
                        parameter: EffectParameterDefinition(key: "opacity", title: "Opacity", range: 0...100, step: 1, suffix: "%"),
                        value: opacityValue
                    ) { value in
                        opacityValue = value
                        commit()
                    }
                }
                .padding(16)
            }
            .background(FlowTheme.background)
            .navigationTitle("Blending & Opacity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(FlowTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func commit() {
        onChange(selectedMode, opacityValue)
    }
}

struct ElementsPanel: View {
    let currentProjectID: UUID
    let onAdd: (TimelineLayerSource, String) -> Void
    let onImportProject: (EditorProject, Bool) -> Void
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingProjects = false
    @State private var includeMedia = true

    private struct Item: Identifiable {
        let title: String
        let symbol: String
        let source: TimelineLayerSource?
        let unavailableReason: String?
        var id: String { title }
    }

    private let items = [
        Item(title: "Camera", symbol: "camera", source: nil, unavailableReason: "Camera layers have no projection or rendering engine."),
        Item(title: "Null", symbol: "point.3.connected.trianglepath.dotted", source: .null, unavailableReason: nil),
        Item(title: "Empty Group", symbol: "folder.badge.plus", source: .group, unavailableReason: nil),
        Item(title: "Project", symbol: "square.stack.3d.up", source: nil, unavailableReason: nil),
        Item(title: "Transitions", symbol: "arrow.left.arrow.right", source: nil, unavailableReason: "Transition models and rendering are not implemented."),
        Item(title: "3D Particles", symbol: "sparkles", source: nil, unavailableReason: "No particle simulation or 3D renderer is available."),
        Item(title: "Aurora", symbol: "sun.horizon", source: nil, unavailableReason: "No Aurora effect engine is available."),
        Item(title: "Adjustment Layer", symbol: "slider.horizontal.3", source: nil, unavailableReason: "Adjustment compositing is not implemented.")
    ]

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FlowSectionLabel(title: "Elements")
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(items) { item in
                            if let reason = item.unavailableReason {
                                unavailableTile(item, reason: reason)
                            } else {
                                Button {
                                    if item.title == "Project" {
                                        showingProjects = true
                                    } else if let source = item.source {
                                        onAdd(source, item.title)
                                        dismiss()
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        Image(systemName: item.symbol)
                                            .font(.system(size: 20, weight: .medium))
                                            .foregroundStyle(FlowTheme.accent)
                                        Text(item.title)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(FlowTheme.primaryText)
                                        Text(item.title == "Null" ? "Control layer" : (item.title == "Project" ? "Import project" : "Organize layers"))
                                            .font(.system(size: 8))
                                            .foregroundStyle(FlowTheme.secondaryText)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 76)
                                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 0.8))
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                            }
                        }
                    }
                    Text("Nulls and groups do not render pixels. Project imports create editable nested composition layers.")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(FlowTheme.background)
            .navigationTitle("Elements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.accent)
                }
            }
            .sheet(isPresented: $showingProjects) {
                NavigationStack {
                    VStack(spacing: 0) {
                        Toggle("Include imported media", isOn: $includeMedia)
                            .font(.system(size: 11, weight: .medium))
                            .tint(FlowTheme.accent)
                            .padding(12)
                        Text(includeMedia ? "Media files are copied into this project." : "Only layers and nested compositions are imported.")
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                        List(store.projects.filter { $0.id != currentProjectID }) { project in
                            Button {
                                onImportProject(project, includeMedia)
                                showingProjects = false
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(project.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(FlowTheme.primaryText)
                                    Text("\(project.width) × \(project.height) · \(project.frameRate) FPS")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(FlowTheme.secondaryText)
                                }
                            }
                            .listRowBackground(FlowTheme.surface)
                        }
                        .scrollContentBackground(.hidden)
                    }
                    .background(FlowTheme.background)
                    .navigationTitle("Import Project")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") { showingProjects = false }
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func unavailableTile(_ item: Item, reason: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: item.symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(FlowTheme.subtleText)
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FlowTheme.secondaryText)
            Text("NO ENGINE")
                .font(.system(size: 7, weight: .bold, design: .monospaced))
                .foregroundStyle(FlowTheme.subtleText)
            Text(reason)
                .font(.system(size: 7))
                .foregroundStyle(FlowTheme.subtleText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .padding(.horizontal, 4)
        .background(FlowTheme.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), unavailable. \(reason)")
    }
}

struct EffectsPanel: View {
    let effects: [TimelineEffect]
    let packageEffects: [TimelinePackageEffect]
    let currentFrame: Int
    let frameRate: Int
    let layerStartFrame: Int
    @Binding var viewport: TimelineViewportModel
    let autoKeyframeEnabled: Bool
    let onSeekFrame: (Int) -> Void
    let availableLayers: [TimelineLayer]
    let project: EditorProject
    let onChange: ([TimelineEffect]) -> Void
    let onPackageChange: ([TimelinePackageEffect]) -> Void
    let onPackageLibraryChanged: () -> Void
    let onAnchorPointChange: (CGPoint?) -> Void
    let onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var stack: [TimelineEffect] = []
    @State private var packageStack: [TimelinePackageEffect] = []
    @State private var installedPackages: [CompiledEffectPackage] = []
    @State private var installedFlowPackages: [String: FlowCompiledEffectPackage] = [:]
    @State private var packageRevision = 0
    @State private var selectedPackageEffectID: UUID?
    @State private var collapsedTypedGroups: Set<String> = []
    @State private var showingFlowPackageManager = false
    @State private var hasLoadedPackages = false
    @State private var isLoadingPackages = false
    @State private var needsPackageReload = false
    @State private var needsRendererRefresh = false
    @State private var packageLoadError: String?
    @State private var packageLoadDiagnostics: [String] = []
    @State private var isReorderingEffects = false
    @State private var selectedEffectID: UUID?
    @State private var showingLibrary = false
    @State private var showingSavedEffects = false
    @State private var showingSavePrompt = false
    @State private var presetName = ""
    @State private var savedPresets: [SavedEffectStack] = []
    @State private var copiedEffects: [TimelineEffect]?
    @State private var copiedPackageEffects: [TimelinePackageEffect]?
    @State private var presetEffectsToSave: [TimelineEffect]?
    @State private var showingEffectDetails = false
    @State private var showingBuiltInGraphEditor = false
    @State private var graphBuiltInEffectID: UUID?
    @State private var graphBuiltInProperty: String?
    @State private var graphBuiltInKeyframes: [TimelineKeyframe] = []
    @State private var builtInGraphViewportState = TimelineGraphViewportState()
    @State private var showingPackageGraphEditor = false
    @State private var graphPackageEffectID: UUID?
    @State private var graphPackageProperty: String?
    @State private var graphPackageKeyframes: [TimelineKeyframe] = []
    @State private var packageGraphViewportState = TimelineGraphViewportState()

    private var localFrame: Int { max(currentFrame - layerStartFrame, 0) }

    @ViewBuilder
    private var packageDiagnosticsBanner: some View {
            if !packageLoadDiagnostics.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Some effect packages were skipped")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Spacer()
                        Text("\(packageLoadDiagnostics.count)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                    Text("Other effects remain available. These packages failed validation or compilation:")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                    ForEach(0..<min(packageLoadDiagnostics.count, 3), id: \.self) { index in
                        Text(packageLoadDiagnostics[index])
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(FlowTheme.subtleText)
                            .lineLimit(2)
                    }
                    if packageLoadDiagnostics.count > 3 {
                        Text("+\(packageLoadDiagnostics.count - 3) more diagnostics")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(11)
                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(FlowTheme.separator, lineWidth: 0.7))
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
    }

    private var selectedEffect: TimelineEffect? {
        stack.first { $0.id == selectedEffectID }
    }

    private var selectedPackageEffect: TimelinePackageEffect? {
        packageStack.first { $0.id == selectedPackageEffectID }
    }

    var body: some View {
        VStack(spacing: 0) {
            packageDiagnosticsBanner
            if let effect = selectedEffect {
                effectDetails(effect)
            } else if let packageEffect = selectedPackageEffect {
                packageEffectDetails(packageEffect)
            } else {
                effectStack
            }
        }
        .background(FlowTheme.background)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onEnded { value in
                    guard value.startLocation.x < 28, value.translation.width > 72 else { return }
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                        selectedEffectID = nil
                        selectedPackageEffectID = nil
                        onAnchorPointChange(nil)
                    }
                }
        )
        .animation(.easeOut(duration: 0.16), value: selectedEffectID)
        .animation(.easeOut(duration: 0.16), value: selectedPackageEffectID)
        .onAppear {
            stack = effects
            packageStack = packageEffects
            savedPresets = loadPresets()
            loadInstalledPackages()
        }
        .onReceive(NotificationCenter.default.publisher(for: .flowEffectPackagesDidChange)) { notification in
            guard notification.userInfo?["source"] as? String != "bundled" else { return }
            needsRendererRefresh = true
            loadInstalledPackages()
        }
        .sheet(isPresented: $showingLibrary) {
            EffectLibraryPanel(
                packages: Array(installedFlowPackages.values),
                isLoading: !hasLoadedPackages
            ) { package in
                let reference = TimelinePackageEffect(
                    packageID: package.manifest.id,
                    packageVersion: package.manifest.version
                )
                packageStack.append(reference)
                selectedEffectID = nil
                selectedPackageEffectID = reference.id
                commitPackages()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingFlowPackageManager) {
            FlowEffectPackageManagerView(
                onPackagesChanged: {
                    FlowEffectPackageCatalogCache.shared.invalidate()
                    needsRendererRefresh = true
                    loadInstalledPackages()
                },
                onAddPackage: { package in
                    let reference = TimelinePackageEffect(
                        packageID: package.manifest.id,
                        packageVersion: package.manifest.version
                    )
                    packageStack.append(reference)
                    selectedEffectID = nil
                    selectedPackageEffectID = reference.id
                    commitPackages()
                    showingFlowPackageManager = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSavedEffects) {
            SavedEffectStacksPanel(presets: savedPresets) { preset in
                stack = preset.effects.map { var effect = $0; effect.id = UUID(); return effect }
                selectedEffectID = nil
                commit()
                showingSavedEffects = false
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .alert("Save Effect Stack", isPresented: $showingSavePrompt) {
            TextField("Preset name", text: $presetName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { savePreset() }
        } message: {
            Text("Save the current effects and their parameter values to My Effects.")
        }
        .sheet(isPresented: $showingBuiltInGraphEditor) {
            if let effectID = graphBuiltInEffectID,
               let property = graphBuiltInProperty {
                TimelineGraphEditorPanel(
                    keyframes: $graphBuiltInKeyframes,
                    currentFrame: localFrame,
                    frameRate: frameRate,
                    initialProperty: property,
                    layerStartFrame: layerStartFrame,
                    viewport: $viewport,
                    curveViewportState: $builtInGraphViewportState,
                    onSeekFrame: onSeekFrame,
                    onPreviewChange: { updated in
                        update(effectID) { effect in
                            effect.keyframes = updated.isEmpty ? nil : updated
                        }
                    },
                    onApply: { updated in
                        update(effectID) { effect in
                            effect.keyframes = updated.isEmpty ? nil : updated
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingPackageGraphEditor) {
            if let effectID = graphPackageEffectID,
               let property = graphPackageProperty {
                TimelineGraphEditorPanel(
                    keyframes: $graphPackageKeyframes,
                    currentFrame: localFrame,
                    frameRate: frameRate,
                    initialProperty: property,
                    layerStartFrame: layerStartFrame,
                    viewport: $viewport,
                    curveViewportState: $packageGraphViewportState,
                    onSeekFrame: onSeekFrame,
                    onPreviewChange: { updated in
                        updatePackage(effectID) { effect in
                            effect.keyframes = updated.isEmpty ? nil : updated
                        }
                    },
                    onApply: { updated in
                        updatePackage(effectID) { effect in
                            effect.keyframes = updated.isEmpty ? nil : updated
                        }
                    }
                )
            }
        }
        .alert("Effect Details", isPresented: $showingEffectDetails) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(selectedEffect?.kind.category ?? "Effect")
        }
    }

    @ViewBuilder
    private func delayEffectControls(for effect: TimelineEffect) -> some View {
        let delayTime = parameterBinding(effect.id, key: "delayTime", fallback: 0.35)
        let feedback = parameterBinding(effect.id, key: "feedback", fallback: 20)
        let lowPassCutoff = parameterBinding(effect.id, key: "lowPassCutoff", fallback: 15_000)
        let wetDryMix = parameterBinding(effect.id, key: "wetDryMix", fallback: 25)
        VStack(alignment: .leading, spacing: 10) {
            FlowRulerSlider(title: "Delay Time", value: delayTime, range: 0...2, step: 0.01, suffix: " s")
            HStack {
                Text("Feedback")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                TextField("Feedback", value: feedback, format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
            }
            FlowRulerSlider(title: "Low-pass Cutoff", value: lowPassCutoff, range: 10...24_000, step: 10, suffix: " Hz")
            FlowRulerSlider(title: "Wet / Dry", value: wetDryMix, range: 0...100, step: 1, suffix: "%")
        }
    }

    private var effectStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    if selectedEffectID != nil || selectedPackageEffectID != nil {
                        selectedEffectID = nil
                        selectedPackageEffectID = nil
                        onAnchorPointChange(nil)
                    } else {
                        if let onClose { onClose() } else { dismiss() }
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: 26, height: 28)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Back")
                Text("EFFECTS")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(FlowTheme.accent)
                Spacer(minLength: 2)
                if !stack.isEmpty || !packageStack.isEmpty {
                    Button {
                        isReorderingEffects.toggle()
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: isReorderingEffects ? "checkmark" : "arrow.up.arrow.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isReorderingEffects ? FlowTheme.background : FlowTheme.primaryText)
                            .frame(width: 26, height: 28)
                            .background(isReorderingEffects ? FlowTheme.accent : FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel(isReorderingEffects ? "Finish reordering effects" : "Reorder effects")
                }
                Button { showingFlowPackageManager = true } label: {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: 26, height: 28)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Flow Packages")
                Button { showingLibrary = true } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlowTheme.background)
                        .frame(width: 26, height: 28)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Open Effect Library")
                Menu {
                    Button { copiedEffects = stack } label: { Label("Copy Effects", systemImage: "doc.on.doc") }
                    Button { copiedPackageEffects = packageStack } label: { Label("Copy Flow Effect Stack", systemImage: "square.on.square") }
                    Button {
                        guard let copiedEffects else { return }
                        stack = copiedEffects.map { var item = $0; item.id = UUID(); return item }
                        commit()
                    } label: { Label("Paste Effects", systemImage: "doc.on.clipboard") }
                    .disabled(copiedEffects == nil)
                    Button {
                        guard let copiedPackageEffects else { return }
                        packageStack = copiedPackageEffects.map { var item = $0; item.id = UUID(); return item }
                        commitPackages()
                    } label: { Label("Paste Flow Effect Stack", systemImage: "doc.on.clipboard") }
                    .disabled(copiedPackageEffects == nil)
                    Button {
                        presetName = "My Effect Stack"
                        presetEffectsToSave = stack
                        showingSavePrompt = true
                    } label: { Label("Save Effects", systemImage: "square.and.arrow.down") }
                    Button { showingSavedEffects = true } label: { Label("My Effects", systemImage: "square.grid.2x2") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: 26, height: 28)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("More effect actions")
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) {
                Rectangle().fill(FlowTheme.separator).frame(height: 0.7)
            }
            .padding(.bottom, 12)

            HStack {
                Text("APPLIED EFFECTS").font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Text("\(stack.filter(\.isEnabled).count + packageStack.filter(\.isEnabled).count) ACTIVE · \(stack.count + packageStack.count) TOTAL")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if stack.isEmpty && packageStack.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.filters").font(.system(size: 25, weight: .light)).foregroundStyle(FlowTheme.secondaryText)
                    Text("No effects applied").font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                    Text("Add an effect to build this layer's processing stack.")
                        .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(stack) { effect in
                        HStack(spacing: 10) {
                            Button {
                                update(effect.id) { $0.isEnabled.toggle() }
                            } label: {
                                Image(systemName: effect.isEnabled ? "eye" : "eye.slash")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(effect.isEnabled ? FlowTheme.accent : FlowTheme.subtleText)
                                    .frame(width: 28, height: 34)
                            }
                            .buttonStyle(FlowEditorControlButtonStyle())
                            Button {
                                selectedEffectID = effect.id
                                onAnchorPointChange(nil)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: effect.kind.symbol).font(.system(size: 14)).foregroundStyle(FlowTheme.accent)
                                        .frame(width: 30, height: 30).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(effect.kind.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                                        Text(effect.kind.category.uppercased()).font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
                                    }
                                    Spacer()
                                    Text(effect.isEnabled ? "ON" : "OFF")
                                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                                        .foregroundStyle(effect.isEnabled ? FlowTheme.accent : FlowTheme.subtleText)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(effect.isEnabled ? FlowTheme.accent.opacity(0.10) : FlowTheme.elevated, in: Capsule())
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.subtleText)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(FlowEditorControlButtonStyle())
                        }
                        .listRowBackground(FlowTheme.surface)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(FlowTheme.separator).frame(height: 0.5).padding(.leading, 48)
                        }
                    }
                    .onMove { source, destination in stack.move(fromOffsets: source, toOffset: destination); commit() }
                    .onDelete { offsets in
                        let removed = offsets.map { stack[$0].id }
                        stack.remove(atOffsets: offsets)
                        if let selectedEffectID, removed.contains(selectedEffectID) { self.selectedEffectID = nil }
                        commit()
                    }
                    Section {
                        ForEach(packageStack) { effect in
                            HStack(spacing: 10) {
                                Button { updatePackage(effect.id) { $0.isEnabled.toggle() } } label: {
                                    Image(systemName: effect.isEnabled ? "eye" : "eye.slash")
                                        .foregroundStyle(effect.isEnabled ? FlowTheme.accent : FlowTheme.subtleText)
                                        .frame(width: 28, height: 34)
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                                Button {
                                    selectedEffectID = nil
                                    selectedPackageEffectID = effect.id
                                    onAnchorPointChange(nil)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "shippingbox.fill").font(.system(size: 14)).foregroundStyle(FlowTheme.accent)
                                            .frame(width: 30, height: 30).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(installedFlowPackages[FlowEffectParameterValueBridge.normalizedPackageID(effect.packageID)]?.manifest.name ?? installedPackages.first(where: { $0.manifest.id == effect.packageID })?.manifest.name ?? effect.packageID)
                                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                                            Text("PACKAGE · \(effect.packageVersion)").font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
                                        }
                                        Spacer()
                                        Text(effect.isEnabled ? "ON" : "OFF")
                                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                                            .foregroundStyle(effect.isEnabled ? FlowTheme.accent : FlowTheme.subtleText)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 4)
                                            .background(effect.isEnabled ? FlowTheme.accent.opacity(0.10) : FlowTheme.elevated, in: Capsule())
                                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.subtleText)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                            }
                            .listRowBackground(FlowTheme.surface)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(FlowTheme.separator).frame(height: 0.5).padding(.leading, 48)
                            }
                        }
                        .onMove { source, destination in packageStack.move(fromOffsets: source, toOffset: destination); commitPackages() }
                        .onDelete { offsets in
                            let removed = offsets.map { packageStack[$0].id }
                            packageStack.remove(atOffsets: offsets)
                            if let selectedPackageEffectID, removed.contains(selectedPackageEffectID) { self.selectedPackageEffectID = nil }
                            commitPackages()
                        }
                    } header: {
                        Text("INSTALLED PACKAGES").font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(FlowTheme.secondaryText)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(isReorderingEffects ? .active : .inactive))
            }
        }
    }

    private func effectDetails(_ effect: TimelineEffect) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) { selectedEffectID = nil }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: 36, height: 36)
                        .background(FlowTheme.elevated, in: Circle())
                }
                .accessibilityLabel("Back to effect stack")
                Image(systemName: effect.kind.symbol).font(.system(size: 15)).foregroundStyle(FlowTheme.accent)
                Text(effect.kind.title).font(.system(size: 15, weight: .bold)).foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                Spacer()
                Menu {
                    Button { showingEffectDetails = true } label: { Label("Effect Details", systemImage: "info.circle") }
                    Button {
                        update(effect.id) {
                            $0.parameters = $0.kind.defaultParameters
                            $0.keyframes = nil
                        }
                    } label: { Label("Reset to Defaults", systemImage: "arrow.counterclockwise") }
                    Button {
                        var duplicate = effect
                        duplicate.id = UUID()
                        stack.append(duplicate)
                        selectedEffectID = duplicate.id
                        commit()
                    } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button { copiedEffects = [effect] } label: { Label("Copy Effect", systemImage: "doc.on.doc") }
                    Button {
                        presetName = effect.kind.title
                        presetEffectsToSave = [effect]
                        showingSavePrompt = true
                    } label: { Label("Save as Effect Preset", systemImage: "square.and.arrow.down") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(FlowTheme.secondaryText).frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 15).padding(.vertical, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }

            ScrollView {
                VStack(spacing: 16) {
                    ForEach(effect.kind.parameterDefinitions) { parameter in
                        let value = effect.evaluatedParameters(atFrame: localFrame)[parameter.key]
                            ?? effect.parameters[parameter.key]
                            ?? effect.kind.defaultParameters[parameter.key]
                            ?? 0
                        HStack(spacing: 8) {
                            EffectParameterControl(parameter: parameter, value: value) { newValue in
                                setEffectParameter(effect.id, parameter: parameter, value: newValue)
                            }
                            if parameter.supportsAnimation {
                                let isKeyframed = effect.keyframes?.contains {
                                    $0.property == parameter.key && $0.frame == localFrame
                                } ?? false
                                Button {
                                    toggleEffectKeyframe(effect.id, parameter: parameter)
                                } label: {
                                    Image(systemName: isKeyframed ? "diamond.fill" : "diamond")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(isKeyframed ? FlowTheme.accent : FlowTheme.secondaryText)
                                        .frame(width: 30, height: 34)
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                                .accessibilityLabel(isKeyframed ? "Remove parameter keyframe" : "Add parameter keyframe")
                                Button {
                                    openBuiltInEffectGraph(effect, parameter: parameter)
                                } label: {
                                    Image(systemName: "chart.xyaxis.line")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(FlowTheme.secondaryText)
                                        .frame(width: 30, height: 34)
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                                .accessibilityLabel("Open (parameter.title) graph editor")
                            }
                        }
                    }
                    if effect.kind.parameterDefinitions.isEmpty {
                        Text("This effect has no adjustable parameters.")
                            .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
        }
    }

    private func packageEffectDetails(_ effect: TimelinePackageEffect) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) { selectedPackageEffectID = nil }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(width: 36, height: 36)
                        .background(FlowTheme.elevated, in: Circle())
                }
                .accessibilityLabel("Back to effect stack")
                Image(systemName: "shippingbox.fill").font(.system(size: 15)).foregroundStyle(FlowTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(installedPackages.first(where: { $0.manifest.id == effect.packageID })?.manifest.name ?? effect.packageID)
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                    Text("PACKAGE · \(effect.packageVersion)").font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer()
                Toggle("Enable Effect", isOn: Binding(
                    get: { effect.isEnabled },
                    set: { enabled in updatePackage(effect.id) { $0.isEnabled = enabled } }
                ))
                .labelsHidden()
                .toggleStyle(FlowEffectToggleStyle())
                .accessibilityLabel("Enable effect")
                Menu {
                    Button {
                        updatePackage(effect.id) {
                            $0.parameters = [:]
                            $0.typedParameters = nil
                            $0.keyframes = nil
                        }
                    } label: { Label("Reset Parameters", systemImage: "arrow.counterclockwise") }
                    Button {
                        var duplicate = effect
                        duplicate.id = UUID()
                        packageStack.append(duplicate)
                        selectedPackageEffectID = duplicate.id
                        commitPackages()
                    } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button(role: .destructive) {
                        packageStack.removeAll { $0.id == effect.id }
                        selectedPackageEffectID = nil
                        commitPackages()
                    } label: { Label("Remove Package Effect", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(FlowTheme.secondaryText).frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 15).padding(.vertical, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }

            ScrollView {
                VStack(spacing: 16) {
                    let nativePackageID = FlowEffectParameterValueBridge.normalizedPackageID(effect.packageID)
                    if let package = installedFlowPackages[nativePackageID],
                       package.manifest.version == effect.packageVersion {
                        flowTypedPackageParameterSections(
                            package.manifest.parameters,
                            effect: effect,
                            package: package
                        )
                        if package.manifest.parameters.isEmpty {
                            Text(package.manifest.packageKind == .look
                                 ? "This Look executes its declared effect chain in order."
                                 : "This package has no adjustable parameters.")
                                .font(.system(size: 11))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if let package = installedPackages.first(where: {
                        $0.manifest.id == effect.packageID && $0.manifest.supportsVersion(effect.packageVersion)
                    }) {
                        if package.manifest.shaderContractVersion == 2 {
                            typedPackageParameterSections(package.manifest.typedParameters ?? [], effect: effect, package: package)
                            if package.manifest.id == "com.flow.builtin.tint" {
                                Button {
                                    swapTintColors(effect.id)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.up.arrow.down")
                                        Text("Swap Colors")
                                        Spacer()
                                        Text("BLACK ↔ WHITE")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(FlowTheme.secondaryText)
                                    }
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                    .padding(12)
                                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                                .accessibilityLabel("Swap Tint black and white colors")
                            }
                            if (package.manifest.typedParameters ?? []).isEmpty {
                                Text("This package has no adjustable parameters.")
                                    .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            ForEach(package.manifest.parameters, id: \.key) { parameter in
                                let definition = EffectParameterDefinition(
                                    key: parameter.key,
                                    title: parameter.title,
                                    range: parameter.minimum...parameter.maximum,
                                    step: parameter.step,
                                    suffix: parameter.unit ?? ""
                                )
                                let evaluated = EffectParameterEvaluator.evaluate(
                                    definitions: package.manifest.parameters,
                                    baseValues: effect.parameters,
                                    keyframes: effect.keyframes ?? [],
                                    atFrame: localFrame
                                )
                                HStack(alignment: .center, spacing: 8) {
                                    EffectParameterControl(parameter: definition, value: evaluated[parameter.key] ?? parameter.defaultValue) { value in
                                        setPackageParameter(effect.id, parameter: parameter, value: value, atFrame: localFrame)
                                    }
                                    if parameter.supportsAnimation {
                                        let isKeyframed = effect.keyframes?.contains {
                                            $0.property == parameter.key && $0.frame == localFrame
                                        } ?? false
                                        Button {
                                            togglePackageKeyframe(effect.id, parameter: parameter, package: package, atFrame: localFrame)
                                        } label: {
                                            Image(systemName: isKeyframed ? "diamond.fill" : "diamond")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(isKeyframed ? FlowTheme.accent : FlowTheme.secondaryText)
                                                .frame(width: 30, height: 34)
                                        }
                                        .buttonStyle(FlowEditorControlButtonStyle())
                                        .accessibilityLabel(isKeyframed ? "Remove parameter keyframe" : "Add parameter keyframe")
                                        Button {
                                            openPackageGraphEditor(effect: effect, parameter: parameter, package: package)
                                        } label: {
                                            Image(systemName: "chart.xyaxis.line")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(FlowTheme.secondaryText)
                                                .frame(width: 30, height: 34)
                                        }
                                        .buttonStyle(FlowEditorControlButtonStyle())
                                        .accessibilityLabel("Open (parameter.title) graph editor")
                                    }
                                }
                            }
                            if package.manifest.parameters.isEmpty {
                                Text("This package has no adjustable parameters.")
                                    .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else {
                        Text("This package version is not installed. Reinstall the required package to render this effect.")
                            .font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
        }
    }

    @ViewBuilder
    private func flowTypedPackageParameterSections(
        _ parameters: [FlowEffectParameterDefinition],
        effect: TimelinePackageEffect,
        package: FlowCompiledEffectPackage
    ) -> some View {
        let evaluated = FlowEffectParameterValueBridge.evaluatedValues(
            for: effect,
            manifest: package.manifest,
            atFrame: localFrame
        )
        let visible = parameters.filter { parameter in
            guard let condition = parameter.visibleWhen,
                  let value = evaluated[condition.parameter] else {
                return parameter.visibleWhen == nil
            }
            if let equals = condition.equals { return value.string == equals }
            if let isEnabled = condition.isEnabled { return value.boolean == isEnabled }
            return false
        }
        let groups = visible.reduce(into: [String]()) { result, parameter in
            let group = parameter.group?.isEmpty == false ? parameter.group! : "General"
            if !result.contains(group) { result.append(group) }
        }

        VStack(alignment: .leading, spacing: 14) {
            ForEach(groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        if collapsedTypedGroups.contains(group) {
                            collapsedTypedGroups.remove(group)
                        } else {
                            collapsedTypedGroups.insert(group)
                        }
                    } label: {
                        HStack {
                            Text(group.uppercased())
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(FlowTheme.accent)
                            Spacer()
                            Image(systemName: collapsedTypedGroups.contains(group) ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    if !collapsedTypedGroups.contains(group) {
                        ForEach(visible.filter { ($0.group?.isEmpty == false ? $0.group! : "General") == group }) { parameter in
                            if let value = evaluated[parameter.key] ?? parameter.defaultValue {
                                flowTypedPackageParameterControl(parameter, value: value, effect: effect, package: package)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func flowTypedPackageParameterControl(
        _ parameter: FlowEffectParameterDefinition,
        value: FlowEffectParameterValue,
        effect: TimelinePackageEffect,
        package: FlowCompiledEffectPackage
    ) -> some View {
        let legacyDefinition = legacyDefinition(for: parameter)
        VStack(alignment: .leading, spacing: 6) {
            switch parameter.type {
            case .float, .angle, .integer:
                let scalar = value.components?.first ?? Double(value.integer ?? 0)
                let lower = parameter.minimum ?? (scalar - 100)
                let upper = parameter.maximum ?? (scalar + 100)
                let range = lower < upper ? lower...upper : (scalar - 1)...(scalar + 1)
                if let legacyDefinition {
                    EffectParameterControl(
                        parameter: EffectParameterDefinition(
                            key: parameter.key,
                            title: parameter.title,
                            range: range,
                            step: parameter.step ?? 0.01,
                            suffix: parameter.unit ?? ""
                        ),
                        value: scalar
                    ) { newValue in
                        let flowValue: FlowEffectParameterValue
                        switch parameter.type {
                        case .integer: flowValue = .integer(Int(newValue.rounded()))
                        case .angle: flowValue = .angle(newValue)
                        default: flowValue = .float(newValue)
                        }
                        setFlowPackageParameter(effect.id, definition: parameter, legacyDefinition: legacyDefinition, value: flowValue)
                    }
                }
            case .boolean:
                Toggle(parameter.title, isOn: Binding(
                    get: { value.boolean == true },
                    set: { newValue in
                        setFlowPackageParameter(effect.id, definition: parameter, legacyDefinition: legacyDefinition, value: .boolean(newValue))
                    }
                ))
                .font(.system(size: 10, weight: .medium))
                .tint(FlowTheme.accent)
            case .enumeration, .channelSelector:
                if let legacyDefinition {
                    let options = legacyDefinition.options ?? []
                    Picker(parameter.title, selection: Binding(
                        get: { value.string ?? options.first?.id ?? "" },
                        set: { selection in
                            let selected = parameter.type == .channelSelector
                                ? FlowEffectParameterValue.channelSelector(selection)
                                : FlowEffectParameterValue.enumeration(selection)
                            setFlowPackageParameter(effect.id, definition: parameter, legacyDefinition: legacyDefinition, value: selected)
                        }
                    )) {
                        ForEach(options, id: \.id) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    .font(.system(size: 10))
                    .tint(FlowTheme.accent)
                }
            case .color:
                let components = value.components ?? [1, 1, 1, 1]
                ColorPicker(parameter.title, selection: Binding(
                    get: {
                        Color(
                            red: components.indices.contains(0) ? components[0] : 1,
                            green: components.indices.contains(1) ? components[1] : 1,
                            blue: components.indices.contains(2) ? components[2] : 1,
                            opacity: components.indices.contains(3) ? components[3] : 1
                        )
                    },
                    set: { color in
                        let uiColor = UIColor(color)
                        var red: CGFloat = 1
                        var green: CGFloat = 1
                        var blue: CGFloat = 1
                        var alpha: CGFloat = 1
                        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                        setFlowPackageParameter(
                            effect.id,
                            definition: parameter,
                            legacyDefinition: legacyDefinition,
                            value: .color(Double(red), Double(green), Double(blue), Double(alpha))
                        )
                    }
                ))
                .font(.system(size: 10, weight: .medium))
                .tint(FlowTheme.accent)
            case .point, .point3D:
                let count = parameter.type == .point ? 2 : 3
                let components = value.components ?? Array(repeating: 0, count: count)
                ForEach(0..<count, id: \.self) { index in
                    let component = components.indices.contains(index) ? components[index] : 0
                    let axis = ["X", "Y", "Z"][index]
                    EffectParameterControl(
                        parameter: EffectParameterDefinition(
                            key: "\(parameter.key)_\(axis.lowercased())",
                            title: "\(parameter.title) · \(axis)",
                            range: -1...1,
                            step: parameter.step ?? 0.01,
                            suffix: parameter.unit ?? ""
                        ),
                        value: component
                    ) { newValue in
                        var updated = components
                        if updated.count < count { updated = Array(repeating: 0, count: count) }
                        updated[index] = newValue
                        let next: FlowEffectParameterValue = count == 2
                            ? .point(updated[0], updated[1])
                            : .point3D(updated[0], updated[1], updated[2])
                        setFlowPackageParameter(effect.id, definition: parameter, legacyDefinition: legacyDefinition, value: next)
                        onAnchorPointChange(normalizedEffectControlPoint(updated[0], updated[1]))
                    }
                }
            case .lut:
                Text("LUT resource: \(parameter.lutFile ?? value.string ?? "Unavailable")")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(FlowTheme.secondaryText)
            case .path, .gradientCurve:
                Text("Curve data: \(value.points?.count ?? 0) control points")
                    .font(.system(size: 9))
                    .foregroundStyle(FlowTheme.secondaryText)
            case .layer:
                Text("Layer reference: \(value.string ?? "Not assigned")")
                    .font(.system(size: 9))
                    .foregroundStyle(FlowTheme.secondaryText)
            case .qualifier:
                Text("Qualifier parameters: \(value.components?.count ?? 0) values")
                    .font(.system(size: 9))
                    .foregroundStyle(FlowTheme.secondaryText)
            case .group, .button:
                EmptyView()
            }
            if parameter.animatable != false,
               parameter.type != .layer,
               let legacyDefinition {
                let isKeyframed = effect.keyframes?.contains {
                    $0.property == parameter.key && $0.frame == localFrame
                } ?? false
                HStack(spacing: 12) {
                    Spacer()
                    Button {
                        toggleFlowPackageKeyframe(effect, parameter: legacyDefinition, package: package, atFrame: localFrame)
                    } label: {
                        Image(systemName: isKeyframed ? "diamond.fill" : "diamond")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isKeyframed ? FlowTheme.accent : FlowTheme.secondaryText)
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .accessibilityLabel(isKeyframed ? "Remove parameter keyframe" : "Add parameter keyframe")
                    if [.float, .angle, .integer, .point, .point3D, .color].contains(parameter.type) {
                        Button {
                            openFlowPackageGraphEditor(effect, parameter: parameter, package: package)
                        } label: {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .accessibilityLabel("Open parameter graph editor")
                    }
                }
            }
        }
        .onAppear {
            if (parameter.type == .point || parameter.type == .point3D),
               let components = value.components,
               components.count >= 2 {
                onAnchorPointChange(normalizedEffectControlPoint(components[0], components[1]))
            }
        }
    }

    private func normalizedEffectControlPoint(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(
            x: min(max((x + 1) * 0.5, 0), 1),
            y: 1 - min(max((y + 1) * 0.5, 0), 1)
        )
    }

    private func openFlowPackageGraphEditor(
        _ effect: TimelinePackageEffect,
        parameter: FlowEffectParameterDefinition,
        package: FlowCompiledEffectPackage
    ) {
        guard let legacy = legacyDefinition(for: parameter),
              let current = FlowEffectParameterValueBridge.evaluatedValues(
                for: effect,
                manifest: package.manifest,
                atFrame: localFrame
              )[parameter.key],
              let legacyValue = FlowEffectParameterPacker.legacyValue(current, as: legacy.type) else {
            return
        }
        var keyframes = effect.keyframes ?? []
        if !keyframes.contains(where: { $0.property == parameter.key }) {
            let components = typedKeyframeComponents(legacyValue, parameter: legacy)
            guard !components.isEmpty else { return }
            if localFrame > 0 {
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: 0,
                    values: components,
                    interpolation: parameter.interpolation ?? .linear
                )
            }
            keyframes = TimelineGraphEngine.addKeyframe(
                keyframes,
                property: parameter.key,
                frame: localFrame,
                values: components,
                interpolation: parameter.interpolation ?? .linear
            )
        }
        graphPackageEffectID = effect.id
        graphPackageProperty = parameter.key
        graphPackageKeyframes = keyframes
        showingPackageGraphEditor = true
    }

    private func legacyDefinition(for definition: FlowEffectParameterDefinition) -> EffectPackageTypedParameter? {
        guard let type = FlowEffectParameterPacker.legacyType(definition.type),
              let defaultValue = definition.defaultValue,
              let legacyDefault = FlowEffectParameterPacker.legacyValue(defaultValue, as: type) else {
            return nil
        }
        let options: [EffectPackageOption]
        if let declared = definition.options, !declared.isEmpty {
            options = declared
        } else if definition.type == .channelSelector {
            options = ["rgba", "luminance", "red", "green", "blue", "alpha"].map {
                EffectPackageOption(id: $0, title: $0.capitalized)
            }
        } else if definition.type == .lut, let path = definition.lutFile {
            options = [EffectPackageOption(id: path, title: "LUT")]
        } else {
            options = []
        }
        return EffectPackageTypedParameter(
            key: definition.key,
            title: definition.title,
            type: type,
            defaultValue: legacyDefault,
            minimum: definition.minimum,
            maximum: definition.maximum,
            step: definition.step,
            unit: definition.unit,
            animatable: definition.animatable,
            interpolation: definition.interpolation,
            group: definition.group,
            options: options.isEmpty ? nil : options
        )
    }

    private func setFlowPackageParameter(
        _ id: UUID,
        definition: FlowEffectParameterDefinition,
        legacyDefinition: EffectPackageTypedParameter?,
        value: FlowEffectParameterValue
    ) {
        guard let legacyDefinition,
              let legacyValue = FlowEffectParameterPacker.legacyValue(value, as: legacyDefinition.type) else {
            return
        }
        setTypedPackageParameter(id, parameter: legacyDefinition, value: legacyValue, atFrame: localFrame)
    }

    private func toggleFlowPackageKeyframe(
        _ effect: TimelinePackageEffect,
        parameter: EffectPackageTypedParameter,
        package: FlowCompiledEffectPackage,
        atFrame frame: Int
    ) {
        updatePackage(effect.id) { instance in
            var keyframes = instance.keyframes ?? []
            if let index = keyframes.firstIndex(where: { $0.property == parameter.key && $0.frame == frame }) {
                keyframes.remove(at: index)
            } else {
                let evaluated = FlowEffectParameterValueBridge.evaluatedValues(
                    for: instance,
                    manifest: package.manifest,
                    atFrame: frame
                )
                guard let value = evaluated[parameter.key],
                      let legacyValue = FlowEffectParameterPacker.legacyValue(value, as: parameter.type) else {
                    return
                }
                let components = typedKeyframeComponents(legacyValue, parameter: parameter)
                guard !components.isEmpty else { return }
                let discrete = parameter.type == .boolean || parameter.type == .enumeration
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: frame,
                    values: components,
                    interpolation: parameter.interpolation ?? (discrete ? .hold : .linear)
                )
            }
            instance.keyframes = keyframes.isEmpty ? nil : keyframes
        }
    }

    @ViewBuilder
    private func typedPackageParameterSections(
        _ parameters: [EffectPackageTypedParameter],
        effect: TimelinePackageEffect,
        package: CompiledEffectPackage
    ) -> some View {
        let evaluated = EffectShaderABIV2.evaluatedValues(
            definitions: parameters,
            baseValues: effect.typedParameters ?? [:],
            keyframes: effect.keyframes ?? [],
            atFrame: localFrame
        )
        let currentValues: [String: EffectParameterValue] = Dictionary(
            uniqueKeysWithValues: parameters.compactMap { parameter -> (String, EffectParameterValue)? in
                guard let value = evaluated[parameter.key] ?? parameter.defaultValue else { return nil }
                return (parameter.key, value)
            }
        )
        let visibleParameters = parameters.filter { parameter in
            guard let condition = parameter.visibleWhen,
                  let value = currentValues[condition.parameter] else { return parameter.visibleWhen == nil }
            if let equals = condition.equals { return value.string == equals }
            if let isEnabled = condition.isEnabled { return value.boolean == isEnabled }
            return false
        }
        let groups = Dictionary(grouping: visibleParameters, by: { ($0.group?.isEmpty == false ? $0.group! : "General") })
        let groupOrder = visibleParameters.reduce(into: [String]()) { order, parameter in
            let group = parameter.group?.isEmpty == false ? parameter.group! : "General"
            if !order.contains(group) { order.append(group) }
        }
        VStack(alignment: .leading, spacing: 14) {
            ForEach(groupOrder, id: \.self) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        if collapsedTypedGroups.contains(group) {
                            collapsedTypedGroups.remove(group)
                        } else {
                            collapsedTypedGroups.insert(group)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(group.uppercased())
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(FlowTheme.accent)
                            Spacer()
                            Image(systemName: collapsedTypedGroups.contains(group) ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    if !collapsedTypedGroups.contains(group) {
                        let groupParameters = groups[group] ?? []
                        if groupParameters.count == 3,
                           groupParameters.allSatisfy({ $0.type == .float }),
                           ["Shadows", "Midtones", "Highlights"].contains(group) {
                            let red = currentValues[groupParameters[0].key]?.components?.first ?? 0
                            let green = currentValues[groupParameters[1].key]?.components?.first ?? 0
                            let blue = currentValues[groupParameters[2].key]?.components?.first ?? 0
                            FlowColorBalanceWheel(title: group, red: red, green: green, blue: blue) { nextRed, nextGreen, nextBlue in
                                setTypedPackageParameters(
                                    effect.id,
                                    parameters: groupParameters,
                                    values: [
                                        groupParameters[0].key: .float(nextRed),
                                        groupParameters[1].key: .float(nextGreen),
                                        groupParameters[2].key: .float(nextBlue)
                                    ],
                                    atFrame: localFrame
                                )
                            }
                        } else {
                            ForEach(groupParameters) { parameter in
                                typedPackageParameterControl(parameter, effect: effect, package: package)
                            }
                        }
                    }
                }
            }
        }
    }

    private func openPackageGraphEditor(
        effect: TimelinePackageEffect,
        parameter: EffectPackageTypedParameter,
        package: CompiledEffectPackage
    ) {
        var keyframes = effect.keyframes ?? []
        if !keyframes.contains(where: { $0.property == parameter.key }) {
            let evaluated = EffectShaderABIV2.evaluatedValues(
                definitions: package.manifest.typedParameters ?? [],
                baseValues: effect.typedParameters ?? [:],
                keyframes: keyframes,
                atFrame: localFrame
            )
            let value = evaluated[parameter.key] ?? parameter.defaultValue
            let components = value.map { typedKeyframeComponents($0, parameter: parameter) } ?? []
            if !components.isEmpty {
                if localFrame > 0 {
                    keyframes = TimelineGraphEngine.addKeyframe(
                        keyframes,
                        property: parameter.key,
                        frame: 0,
                        values: components,
                        interpolation: parameter.interpolation ?? .linear
                    )
                }
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: localFrame,
                    values: components,
                    interpolation: parameter.interpolation ?? .linear
                )
            }
        }
        graphPackageEffectID = effect.id
        graphPackageProperty = parameter.key
        graphPackageKeyframes = keyframes
        showingPackageGraphEditor = true
    }

    private func openPackageGraphEditor(
        effect: TimelinePackageEffect,
        parameter: EffectPackageParameter,
        package: CompiledEffectPackage
    ) {
        var keyframes = effect.keyframes ?? []
        if !keyframes.contains(where: { $0.property == parameter.key }) {
            let evaluated = EffectParameterEvaluator.evaluate(
                definitions: package.manifest.parameters,
                baseValues: effect.parameters,
                keyframes: keyframes,
                atFrame: localFrame
            )
            let value = evaluated[parameter.key] ?? parameter.defaultValue
            if localFrame > 0 {
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: 0,
                    values: [value],
                    interpolation: .linear
                )
            }
            keyframes = TimelineGraphEngine.addKeyframe(
                keyframes,
                property: parameter.key,
                frame: localFrame,
                values: [value],
                interpolation: .linear
            )
        }
        graphPackageEffectID = effect.id
        graphPackageProperty = parameter.key
        graphPackageKeyframes = keyframes
        showingPackageGraphEditor = true
    }

    private func typedPackageParameterControl(
        _ parameter: EffectPackageTypedParameter,
        effect: TimelinePackageEffect,
        package: CompiledEffectPackage
    ) -> some View {
        let evaluated = EffectShaderABIV2.evaluatedValues(
            definitions: package.manifest.typedParameters ?? [],
            baseValues: effect.typedParameters ?? [:],
            keyframes: effect.keyframes ?? [],
            atFrame: localFrame
        )
        let current = evaluated[parameter.key] ?? parameter.defaultValue
        return VStack(alignment: .leading, spacing: 8) {
            Group {
                switch parameter.type {
                case .group:
                    Text(parameter.title.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(FlowTheme.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 5)
                case .button:
                    Button {
                        updatePackage(effect.id) { instance in
                            var values = instance.typedParameters ?? [:]
                            let groupKeys = Set((package.manifest.typedParameters ?? [])
                                .filter { $0.group == parameter.group }
                                .map(\.key))
                            for item in package.manifest.typedParameters ?? [] where groupKeys.contains(item.key) {
                                if let value = item.defaultValue { values[item.key] = value }
                            }
                            instance.typedParameters = values
                            instance.keyframes = instance.keyframes?.filter { !groupKeys.contains($0.property) }
                        }
                    } label: {
                        Label(parameter.title, systemImage: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(11)
                            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                case .float, .angle, .integer:
                    let fallback = current?.components?.first ?? Double(current?.integer ?? 0)
                    let lower = parameter.minimum ?? (fallback - 100)
                    let upper = parameter.maximum ?? (fallback + 100)
                    let definition = EffectParameterDefinition(
                        key: parameter.key,
                        title: parameter.title,
                        range: min(lower, upper - 0.0001)...max(upper, lower + 0.0001),
                        step: parameter.step ?? (parameter.type == .integer ? 1 : 0.01),
                        suffix: parameter.unit ?? (parameter.type == .angle ? "°" : "")
                    )
                    EffectParameterControl(parameter: definition, value: fallback) { value in
                        let typed: EffectParameterValue = parameter.type == .integer
                            ? .integer(Int(value.rounded()))
                            : parameter.type == .angle ? .angle(value) : .float(value)
                        setTypedPackageParameter(effect.id, parameter: parameter, value: typed, atFrame: localFrame)
                    }
                case .boolean:
                    Toggle(parameter.title, isOn: Binding(
                        get: { current?.boolean ?? false },
                        set: { setTypedPackageParameter(effect.id, parameter: parameter, value: .boolean($0), atFrame: localFrame) }
                    ))
                    .font(.system(size: 11, weight: .semibold))
                    .toggleStyle(FlowEffectToggleStyle())
                    .padding(12)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                case .enumeration:
                    let options = parameter.options ?? []
                    if options.count == 2 {
                        Picker(parameter.title, selection: Binding(
                            get: { current?.string ?? options.first?.id ?? "" },
                            set: { setTypedPackageParameter(effect.id, parameter: parameter, value: .enumeration($0), atFrame: localFrame) }
                        )) {
                            ForEach(options) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .tint(FlowTheme.accent)
                    } else {
                        Picker(parameter.title, selection: Binding(
                            get: { current?.string ?? options.first?.id ?? "" },
                            set: { setTypedPackageParameter(effect.id, parameter: parameter, value: .enumeration($0), atFrame: localFrame) }
                        )) {
                            ForEach(options) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(FlowTheme.accent)
                        .padding(10)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                    }
                case .color:
                    let components = current?.components ?? [1, 1, 1, 1]
                    let selectedColor = Color(
                        .sRGB,
                        red: components[0],
                        green: components[1],
                        blue: components[2],
                        opacity: components[3]
                    )
                    FlowEffectColorWheel(title: parameter.title, color: selectedColor) { color in
                        let uiColor = UIColor(color)
                        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
                        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                        setTypedPackageParameter(
                            effect.id,
                            parameter: parameter,
                            value: .color(Double(red), Double(green), Double(blue), Double(alpha)),
                            atFrame: localFrame
                        )
                    }
                    .padding(12)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                case .point, .point3D:
                    let components = current?.components ?? (parameter.type == .point ? [0, 0] : [0, 0, 0])
                    HStack(spacing: 8) {
                        Text(parameter.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                        ForEach(components.indices, id: \.self) { index in
                            TextField(["X", "Y", "Z"][index], value: Binding(
                                get: { (current?.components ?? components)[index] },
                                set: { value in
                                    var next = current?.components ?? components
                                    next[index] = value
                                    let typed = parameter.type == .point ? EffectParameterValue.point(next[0], next[1]) : EffectParameterValue.point3D(next[0], next[1], next[2])
                                    setTypedPackageParameter(effect.id, parameter: parameter, value: typed, atFrame: localFrame)
                                    onAnchorPointChange(normalizedEffectControlPoint(next[0], next[1]))
                                }
                            ), format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(10)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                case .path:
                    FlowCurveEditor(title: parameter.title, points: current?.points ?? []) { next in
                        setTypedPackageParameter(
                            effect.id,
                            parameter: parameter,
                            value: .path(next),
                            atFrame: localFrame
                        )
                    }
                    .padding(12)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                case .layer:
                    Picker(parameter.title, selection: Binding(
                        get: { current?.string ?? "" },
                        set: { setTypedPackageParameter(effect.id, parameter: parameter, value: .layer($0.isEmpty ? nil : $0), atFrame: localFrame) }
                    )) {
                        Text("None").tag("")
                        ForEach(availableLayers) { layer in
                            Text(layer.name).tag(layer.id.uuidString)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(FlowTheme.accent)
                    .padding(10)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            if parameter.supportsAnimation && parameter.type != .layer && parameter.type != .group && parameter.type != .button {
                HStack {
                    Spacer()
                    Button {
                        toggleTypedPackageKeyframe(effect, parameter: parameter, package: package, atFrame: localFrame)
                    } label: {
                        Label(
                            effect.keyframes?.contains(where: { $0.property == parameter.key && $0.frame == localFrame }) == true ? "Keyframed" : "Add Keyframe",
                            systemImage: effect.keyframes?.contains(where: { $0.property == parameter.key && $0.frame == localFrame }) == true ? "diamond.fill" : "diamond"
                        )
                        .font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(FlowEditorControlButtonStyle())
                    .tint(FlowTheme.accent)
                    if [.float, .angle, .integer, .color, .point, .point3D].contains(parameter.type) {
                        Button {
                            openPackageGraphEditor(effect: effect, parameter: parameter, package: package)
                        } label: {
                            Label("Graph", systemImage: "chart.xyaxis.line")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .foregroundStyle(FlowTheme.secondaryText)
                    }
                }
            }
        }
        .onAppear {
            if (parameter.type == .point || parameter.type == .point3D),
               let components = current?.components,
               components.count >= 2 {
                onAnchorPointChange(normalizedEffectControlPoint(components[0], components[1]))
            }
        }
    }

    private func typedKeyframeComponents(_ value: EffectParameterValue, parameter: EffectPackageTypedParameter) -> [Double] {
        switch parameter.type {
        case .float, .angle, .color, .point, .point3D:
            return value.components ?? []
        case .integer:
            return [Double(value.integer ?? 0)]
        case .boolean:
            return [value.boolean == true ? 1 : 0]
        case .enumeration:
            guard let index = parameter.options?.firstIndex(where: { $0.id == value.string }) else { return [] }
            return [Double(index)]
        case .path:
            return (value.points ?? []).flatMap { $0 }
        case .layer, .group, .button:
            return []
        }
    }

    private func setTypedPackageParameter(
        _ id: UUID,
        parameter: EffectPackageTypedParameter,
        value: EffectParameterValue,
        atFrame frame: Int
    ) {
        updatePackage(id) { effect in
            let hasAnimation = effect.keyframes?.contains { $0.property == parameter.key } ?? false
            if parameter.supportsAnimation && (hasAnimation || autoKeyframeEnabled) {
                var keyframes = effect.keyframes ?? []
                if frame > 0,
                   !keyframes.contains(where: { $0.property == parameter.key && $0.frame == 0 }),
                   let baseValue = effect.typedParameters?[parameter.key] ?? parameter.defaultValue {
                    let baseComponents = typedKeyframeComponents(baseValue, parameter: parameter)
                    if !baseComponents.isEmpty {
                        keyframes = TimelineGraphEngine.addKeyframe(
                            keyframes,
                            property: parameter.key,
                            frame: 0,
                            values: baseComponents,
                            interpolation: parameter.interpolation ?? .linear
                        )
                    }
                }
                let components = typedKeyframeComponents(value, parameter: parameter)
                guard !components.isEmpty else { return }
                let discrete = parameter.type == .boolean || parameter.type == .enumeration
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: frame,
                    values: components,
                    interpolation: parameter.interpolation ?? (discrete ? .hold : .linear)
                )
                effect.keyframes = keyframes.isEmpty ? nil : keyframes
            } else {
                var values = effect.typedParameters ?? [:]
                values[parameter.key] = value
                effect.typedParameters = values
            }
        }
    }

    private func swapTintColors(_ id: UUID) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        updatePackage(id) { effect in
            var values = effect.typedParameters ?? [:]
            let black = values["mapBlackTo"] ?? .color(0, 0, 0, 1)
            let white = values["mapWhiteTo"] ?? .color(1, 1, 1, 1)
            values["mapBlackTo"] = white
            values["mapWhiteTo"] = black
            effect.typedParameters = values

            if var keyframes = effect.keyframes {
                for index in keyframes.indices {
                    if keyframes[index].property == "mapBlackTo" {
                        keyframes[index].property = "mapWhiteTo"
                    } else if keyframes[index].property == "mapWhiteTo" {
                        keyframes[index].property = "mapBlackTo"
                    }
                }
                effect.keyframes = keyframes
            }
        }
    }

    private func setTypedPackageParameters(
        _ id: UUID,
        parameters: [EffectPackageTypedParameter],
        values: [String: EffectParameterValue],
        atFrame frame: Int
    ) {
        let definitions = Dictionary(uniqueKeysWithValues: parameters.map { ($0.key, $0) })
        updatePackage(id) { effect in
            var baseValues = effect.typedParameters ?? [:]
            var keyframes = effect.keyframes ?? []
            for (key, value) in values {
                guard let definition = definitions[key] else { continue }
                if definition.supportsAnimation,
                   keyframes.contains(where: { $0.property == key }) {
                    let components = typedKeyframeComponents(value, parameter: definition)
                    guard !components.isEmpty else { continue }
                    let discrete = definition.type == .boolean || definition.type == .enumeration
                    keyframes = TimelineGraphEngine.addKeyframe(
                        keyframes,
                        property: key,
                        frame: frame,
                        values: components,
                        interpolation: definition.interpolation ?? (discrete ? .hold : .linear)
                    )
                } else {
                    baseValues[key] = value
                }
            }
            effect.typedParameters = baseValues
            effect.keyframes = keyframes
        }
    }

    private func toggleTypedPackageKeyframe(
        _ effect: TimelinePackageEffect,
        parameter: EffectPackageTypedParameter,
        package: CompiledEffectPackage,
        atFrame frame: Int
    ) {
        updatePackage(effect.id) { instance in
            var keyframes = instance.keyframes ?? []
            if let index = keyframes.firstIndex(where: { $0.property == parameter.key && $0.frame == frame }) {
                keyframes.remove(at: index)
            } else {
                let evaluated = EffectShaderABIV2.evaluatedValues(
                    definitions: package.manifest.typedParameters ?? [],
                    baseValues: instance.typedParameters ?? [:],
                    keyframes: keyframes,
                    atFrame: frame
                )
                let value = evaluated[parameter.key] ?? parameter.defaultValue
                guard let value else { return }
                let components = typedKeyframeComponents(value, parameter: parameter)
                guard !components.isEmpty else { return }
                let discrete = parameter.type == .boolean || parameter.type == .enumeration
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: frame,
                    values: components,
                    interpolation: parameter.interpolation ?? (discrete ? .hold : .linear)
                )
            }
            instance.keyframes = keyframes.isEmpty ? nil : keyframes
        }
    }

    private func setPackageParameter(
        _ id: UUID,
        parameter: EffectPackageParameter,
        value: Double,
        atFrame frame: Int
    ) {
        updatePackage(id) { effect in
            let hasAnimation = effect.keyframes?.contains { $0.property == parameter.key } ?? false
            if parameter.supportsAnimation && hasAnimation {
                effect.keyframes = TimelineGraphEngine.addKeyframe(
                    effect.keyframes ?? [],
                    property: parameter.key,
                    frame: frame,
                    values: [value]
                )
            } else {
                effect.parameters[parameter.key] = value
            }
        }
    }

    private func togglePackageKeyframe(
        _ id: UUID,
        parameter: EffectPackageParameter,
        package: CompiledEffectPackage,
        atFrame frame: Int
    ) {
        updatePackage(id) { effect in
            var keyframes = effect.keyframes ?? []
            if let index = keyframes.firstIndex(where: { $0.property == parameter.key && $0.frame == frame }) {
                keyframes.remove(at: index)
            } else {
                let current = EffectParameterEvaluator.evaluate(
                    definitions: package.manifest.parameters,
                    baseValues: effect.parameters,
                    keyframes: keyframes,
                    atFrame: frame
                )[parameter.key] ?? parameter.defaultValue
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: frame,
                    values: [current]
                )
            }
            effect.keyframes = keyframes.isEmpty ? nil : keyframes
        }
    }

    private func updatePackage(_ id: UUID, _ mutation: (inout TimelinePackageEffect) -> Void) {
        guard let index = packageStack.firstIndex(where: { $0.id == id }) else { return }
        mutation(&packageStack[index])
        commitPackages()
    }

    private func commitPackages() {
        onPackageChange(packageStack)
    }

    private func loadInstalledPackages() {
        if let cached = FlowEffectPackageCatalogCache.shared.snapshotIfLoaded() {
            installedPackages = cached.legacyPackages
            installedFlowPackages = Dictionary(uniqueKeysWithValues: cached.flowPackages.map { ($0.manifest.id, $0) })
            packageLoadDiagnostics = cached.legacyDiagnostics
            packageLoadError = nil
            hasLoadedPackages = true
            if needsRendererRefresh {
                needsRendererRefresh = false
                onPackageLibraryChanged()
            }
            migrateLegacyEffectsToPackages()
            return
        }

        guard !isLoadingPackages else {
            needsPackageReload = true
            return
        }
        isLoadingPackages = true
        let hadLoadedPackages = hasLoadedPackages
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try FlowEffectPackageCatalogCache.shared.load() }
            DispatchQueue.main.async {
                isLoadingPackages = false
                let shouldReloadAgain = needsPackageReload
                needsPackageReload = false
                switch result {
                case .success(let loaded):
                    let encoder = JSONEncoder()
                    let previousLibrary = Set(installedPackages.map { package in
                        let manifest = (try? encoder.encode(package.manifest)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        return "\(manifest)#\(package.shaderDigest)"
                    })
                    let nextLibrary = Set(loaded.legacyPackages.map { package in
                        let manifest = (try? encoder.encode(package.manifest)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        return "\(manifest)#\(package.shaderDigest)"
                    })
                    let previousFlow = Set(installedFlowPackages.values.map {
                        "\($0.manifest.id)#\($0.manifest.version)#\($0.shaderSHA256 ?? "")"
                    })
                    let nextFlow = Set(loaded.flowPackages.map {
                        "\($0.manifest.id)#\($0.manifest.version)#\($0.shaderSHA256 ?? "")"
                    })
                    installedPackages = loaded.legacyPackages
                    installedFlowPackages = Dictionary(uniqueKeysWithValues: loaded.flowPackages.map { ($0.manifest.id, $0) })
                    let libraryChanged = previousLibrary != nextLibrary || previousFlow != nextFlow
                    if needsRendererRefresh || (hadLoadedPackages && libraryChanged) {
                        onPackageLibraryChanged()
                    }
                    needsRendererRefresh = false
                    packageLoadDiagnostics = loaded.legacyDiagnostics
                    packageLoadError = nil
                    hasLoadedPackages = true
                    migrateLegacyEffectsToPackages()
                case .failure(let error):
                    installedPackages = []
                    installedFlowPackages = [:]
                    packageLoadDiagnostics = []
                    packageLoadError = error.localizedDescription
                    hasLoadedPackages = true
                }
                if shouldReloadAgain { loadInstalledPackages() }
            }
        }
    }

    private func migrateLegacyEffectsToPackages() {
        guard !stack.isEmpty, !installedPackages.isEmpty else { return }
        let migrated = stack.compactMap { effect -> TimelinePackageEffect? in
            guard let package = installedPackages.first(where: { $0.manifest.id == effect.kind.builtInPackageID }) else {
                return nil
            }
            let typedParameters: [String: EffectParameterValue]?
            if effect.kind == .radialBlur {
                // The legacy Core Image implementation used Zoom Blur.
                typedParameters = ["type": .enumeration("zoom")]
            } else {
                typedParameters = nil
            }
            return TimelinePackageEffect(
                id: effect.id,
                packageID: package.manifest.id,
                packageVersion: package.manifest.version,
                isEnabled: effect.isEnabled,
                parameters: effect.parameters,
                typedParameters: typedParameters
            )
        }
        guard migrated.count == stack.count else { return }
        packageStack = migrated + packageStack
        stack = []
        commit()
        commitPackages()
    }

    private func setEffectParameter(_ id: UUID, parameter: EffectParameterDefinition, value: Double) {
        update(id) { effect in
            let hasAnimation = effect.keyframes?.contains { $0.property == parameter.key } ?? false
            if parameter.supportsAnimation && (hasAnimation || autoKeyframeEnabled) {
                var keyframes = effect.keyframes ?? []
                if localFrame > 0 && !keyframes.contains(where: { $0.property == parameter.key && $0.frame == 0 }) {
                    let base = effect.parameters[parameter.key] ?? parameter.range.lowerBound
                    keyframes = TimelineGraphEngine.addKeyframe(
                        keyframes,
                        property: parameter.key,
                        frame: 0,
                        values: [base],
                        interpolation: .linear
                    )
                }
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: localFrame,
                    values: [value],
                    interpolation: .linear
                )
                effect.keyframes = keyframes
            } else {
                effect.parameters[parameter.key] = value
            }
        }
    }

    private func toggleEffectKeyframe(_ id: UUID, parameter: EffectParameterDefinition) {
        update(id) { effect in
            var keyframes = effect.keyframes ?? []
            if let index = keyframes.firstIndex(where: { $0.property == parameter.key && $0.frame == localFrame }) {
                keyframes.remove(at: index)
            } else {
                let evaluated = effect.evaluatedParameters(atFrame: localFrame)
                let current = evaluated[parameter.key] ?? effect.parameters[parameter.key] ?? 0
                if localFrame > 0 && !keyframes.contains(where: { $0.property == parameter.key && $0.frame == 0 }) {
                    let base = effect.parameters[parameter.key] ?? parameter.range.lowerBound
                    keyframes = TimelineGraphEngine.addKeyframe(
                        keyframes,
                        property: parameter.key,
                        frame: 0,
                        values: [base],
                        interpolation: .linear
                    )
                }
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: localFrame,
                    values: [current],
                    interpolation: .linear
                )
            }
            effect.keyframes = keyframes.isEmpty ? nil : keyframes
        }
    }

    private func openBuiltInEffectGraph(_ effect: TimelineEffect, parameter: EffectParameterDefinition) {
        var keyframes = effect.keyframes ?? []
        if !keyframes.contains(where: { $0.property == parameter.key }) {
            let value = effect.evaluatedParameters(atFrame: localFrame)[parameter.key]
                ?? effect.parameters[parameter.key]
                ?? parameter.range.lowerBound
            if localFrame > 0 {
                let base = effect.parameters[parameter.key] ?? value
                keyframes = TimelineGraphEngine.addKeyframe(
                    keyframes,
                    property: parameter.key,
                    frame: 0,
                    values: [base],
                    interpolation: .linear
                )
            }
            keyframes = TimelineGraphEngine.addKeyframe(
                keyframes,
                property: parameter.key,
                frame: localFrame,
                values: [value],
                interpolation: .linear
            )
        }
        graphBuiltInEffectID = effect.id
        graphBuiltInProperty = parameter.key
        graphBuiltInKeyframes = keyframes
        showingBuiltInGraphEditor = true
    }

    private func update(_ id: UUID, _ mutation: (inout TimelineEffect) -> Void) {
        guard let index = stack.firstIndex(where: { $0.id == id }) else { return }
        mutation(&stack[index])
        commit()
    }

    private func commit() {
        onChange(stack)
    }

    private func loadPresets() -> [SavedEffectStack] {
        guard let data = UserDefaults.standard.data(forKey: "flow.effects.savedStacks"),
              let values = try? JSONDecoder().decode([SavedEffectStack].self, from: data) else { return [] }
        return values
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !stack.isEmpty else { return }
        let effectsToSave = presetEffectsToSave ?? stack
        guard !effectsToSave.isEmpty else { return }
        savedPresets.append(SavedEffectStack(id: UUID(), name: name, effects: effectsToSave))
        presetEffectsToSave = nil
        if let data = try? JSONEncoder().encode(savedPresets) {
            UserDefaults.standard.set(data, forKey: "flow.effects.savedStacks")
        }
    }
}

private struct SavedEffectStack: Codable, Identifiable {
    var id: UUID
    var name: String
    var effects: [TimelineEffect]
}

private struct EffectLibraryPanel: View {
    let packages: [FlowCompiledEffectPackage]
    let isLoading: Bool
    let onAdd: (FlowCompiledEffectPackage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selectedCategory: String?

    private var categories: [String] {
        Array(Set(packages.map { $0.manifest.category })).sorted()
    }

    private var filtered: [FlowCompiledEffectPackage] {
        packages.filter { package in
            let manifest = package.manifest
            let matchesCategory = selectedCategory == nil || manifest.category == selectedCategory
            let matchesSearch = search.isEmpty
                || manifest.name.localizedCaseInsensitiveContains(search)
                || manifest.category.localizedCaseInsensitiveContains(search)
                || manifest.description.localizedCaseInsensitiveContains(search)
            return matchesCategory && matchesSearch
        }
        .sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        categoryChip(title: "All", selected: selectedCategory == nil) { selectedCategory = nil }
                        ForEach(categories, id: \.self) { category in
                            categoryChip(title: category, selected: selectedCategory == category) {
                                selectedCategory = category
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView().tint(FlowTheme.accent)
                        Text("Loading bundled Flow effects…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 24))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text(packages.isEmpty ? "No effects available" : "No matching effects")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text(packages.isEmpty
                             ? "Bundled Flow effects could not be loaded. Open Flow Packages to inspect installed packages."
                             : "Try another category or search term.")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(20)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(filtered, id: \.manifest.id) { package in
                                Button {
                                    onAdd(package)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: package.manifest.packageKind == .look ? "camera.filters" : categorySymbol(package.manifest.category))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(FlowTheme.accent)
                                            .frame(width: 32, height: 32)
                                            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(package.manifest.name)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(FlowTheme.primaryText)
                                                .lineLimit(1)
                                            Text("\(package.manifest.packageKind == .look ? "LOOK" : package.manifest.category.uppercased()) · v\(package.manifest.version)")
                                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                                .foregroundStyle(FlowTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 2)
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 17))
                                            .foregroundStyle(FlowTheme.accent)
                                    }
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
                                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.7))
                                }
                                .buttonStyle(FlowEditorControlButtonStyle())
                                .accessibilityLabel("Add \(package.manifest.name)")
                            }
                        }
                        .padding(10)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .background(FlowTheme.background)
            .searchable(text: $search, prompt: "Search effects")
            .navigationTitle("Effect Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func categorySymbol(_ category: String) -> String {
        switch category {
        case "Blur & Sharpen": return "drop.halffull"
        case "Channel": return "circle.lefthalf.filled"
        case "Color Correction": return "slider.horizontal.3"
        case "Distort": return "waveform.path"
        case "Generate": return "sparkles.rectangle.stack"
        case "Keying": return "person.crop.rectangle"
        case "Matte": return "square.dashed"
        case "Noise & Grain": return "circle.dotted"
        case "Perspective": return "camera.aperture"
        case "Simulation": return "water.waves"
        case "Stylize": return "sparkles"
        case "Time": return "clock"
        case "Transition": return "arrow.left.arrow.right"
        default: return "square.stack.3d.up"
        }
    }

    private func categoryChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(selected ? FlowTheme.background : FlowTheme.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(selected ? FlowTheme.accent : FlowTheme.surface, in: Capsule())
                .overlay(Capsule().stroke(selected ? FlowTheme.accent : FlowTheme.separator, lineWidth: 1))
        }
        .buttonStyle(FlowEditorControlButtonStyle())
    }
}

private struct SavedEffectStacksPanel: View {
    let presets: [SavedEffectStack]
    let onSelect: (SavedEffectStack) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(presets) { preset in
                    Button { onSelect(preset) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                            Text(preset.effects.map { $0.kind.title }.joined(separator: "  ·  "))
                                .font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText).lineLimit(2)
                        }
                    }
                    .listRowBackground(FlowTheme.surface)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(FlowTheme.background)
            .navigationTitle("My Effects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

private struct EffectParameterControl: View {
    let parameter: EffectParameterDefinition
    let value: Double
    let onChange: (Double) -> Void
    @State private var editingValue: Double = 0
    @State private var dragStartValue: Double = 0
    @State private var isDragging = false
    @State private var lastHapticStep: Int?

    private var rangeSpan: Double { max(parameter.range.upperBound - parameter.range.lowerBound, 0.0001) }
    private var valuePrecision: Int {
        if parameter.step >= 1 { return 0 }
        if parameter.step >= 0.1 { return 1 }
        if parameter.step >= 0.01 { return 2 }
        if parameter.step >= 0.001 { return 3 }
        return 4
    }
    private var displayedValue: Double { isDragging ? editingValue : value }
    private var progress: CGFloat {
        CGFloat(min(max((displayedValue - parameter.range.lowerBound) / rangeSpan, 0), 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(parameter.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 6)
                TextField("0", value: $editingValue, format: .number.precision(.fractionLength(0...valuePrecision)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
                    .frame(width: 70)
                    .onSubmit { commitValue() }
            }

            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(FlowTheme.elevated)
                        .frame(height: 6)
                    Capsule()
                        .fill(FlowTheme.accent.opacity(0.85))
                        .frame(width: max(5, width * progress), height: 6)
                    Circle()
                        .fill(FlowTheme.primaryText)
                        .frame(width: isDragging ? 19 : 16, height: isDragging ? 19 : 16)
                        .overlay(Circle().stroke(FlowTheme.accent, lineWidth: 2))
                        .shadow(color: FlowTheme.accent.opacity(0.3), radius: 4)
                        .offset(x: min(max(width * progress - 8, 0), width - 16))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle().inset(by: -8))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                dragStartValue = value
                                editingValue = value
                                lastHapticStep = nil
                                isDragging = true
                            }
                            let sensitivity = rangeSpan * 0.42 / width
                            let raw = dragStartValue + Double(gesture.translation.width) * sensitivity
                            let step = max(parameter.step, 0.000001)
                            let lowerBound = parameter.range.lowerBound
                            let snapped = lowerBound + ((raw - lowerBound) / step).rounded() * step
                            let bounded = min(max(snapped, lowerBound), parameter.range.upperBound)
                            let stepIndex = Int(((bounded - lowerBound) / step).rounded())
                            if lastHapticStep != stepIndex {
                                UISelectionFeedbackGenerator().selectionChanged()
                                lastHapticStep = stepIndex
                            }
                            editingValue = bounded
                            onChange(bounded)
                        }
                        .onEnded { _ in
                            isDragging = false
                            commitValue()
                        }
                )
            }
            .frame(height: 25)

            HStack {
                Text("\(String(format: "%.\(valuePrecision)f", parameter.range.lowerBound))\(parameter.suffix)")
                Spacer()
                Text("\(String(format: "%.\(valuePrecision)f", parameter.range.upperBound))\(parameter.suffix)")
            }
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(FlowTheme.subtleText)
        }
        .onAppear { editingValue = value }
        .onChange(of: value) { editingValue = $0 }
        .padding(10)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }

    private func commitValue() {
        let step = max(parameter.step, 0.000001)
        let lowerBound = parameter.range.lowerBound
        let snapped = lowerBound + ((editingValue - lowerBound) / step).rounded() * step
        editingValue = min(max(snapped, lowerBound), parameter.range.upperBound)
        onChange(editingValue)
    }
}
