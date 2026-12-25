import SwiftUI

struct TimelineTimeRemapPanel: View {
    @Environment(\.dismiss) private var dismiss
    private let durationFrames: Int
    private let frameRate: Int
    private let layerStartFrame: Int
    @Binding private var viewport: TimelineViewportModel
    private let onSeekFrame: (Int) -> Void
    private let currentOutputFrame: Int
    private let currentSourceFrame: Int
    private let sourceDurationFrames: Int
    private let defaultStartSourceFrame: Int
    private let defaultEndSourceFrame: Int
    private let onApply: ([TimelineKeyframe]?, TimelineTimeRemapInterpolation) -> Void

    @State private var isEnabled: Bool
    @State private var keyframes: [TimelineKeyframe]
    @State private var interpolation: TimelineTimeRemapInterpolation
    @State private var curveViewportState = TimelineGraphViewportState()
    @State private var showingGraphEditor = false

    init(
        durationFrames: Int,
        frameRate: Int = 30,
        layerStartFrame: Int = 0,
        viewport: Binding<TimelineViewportModel>,
        onSeekFrame: @escaping (Int) -> Void = { _ in },
        currentOutputFrame: Int,
        currentSourceFrame: Int,
        sourceDurationFrames: Int,
        defaultStartSourceFrame: Int? = nil,
        defaultEndSourceFrame: Int? = nil,
        keyframes: [TimelineKeyframe]?,
        interpolation: TimelineTimeRemapInterpolation?,
        onApply: @escaping ([TimelineKeyframe]?, TimelineTimeRemapInterpolation) -> Void
    ) {
        self.durationFrames = max(durationFrames, 1)
        self.frameRate = min(max(frameRate, 1), 240)
        self.layerStartFrame = max(layerStartFrame, 0)
        self._viewport = viewport
        self.onSeekFrame = onSeekFrame
        self.currentOutputFrame = max(currentOutputFrame, 0)
        self.currentSourceFrame = max(currentSourceFrame, 0)
        self.sourceDurationFrames = max(sourceDurationFrames, 1)
        self.defaultStartSourceFrame = min(max(defaultStartSourceFrame ?? currentSourceFrame, 0), max(sourceDurationFrames - 1, 0))
        self.defaultEndSourceFrame = min(max(defaultEndSourceFrame ?? (sourceDurationFrames - 1), 0), max(sourceDurationFrames - 1, 0))
        self.onApply = onApply
        _isEnabled = State(initialValue: keyframes?.isEmpty == false)
        _keyframes = State(initialValue: keyframes ?? [])
        _interpolation = State(initialValue: interpolation ?? .nearest)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Enable Time Remapping", isOn: $isEnabled)
                        .tint(FlowTheme.accent)
                    if isEnabled {
                        Picker("Frame Interpolation", selection: $interpolation) {
                            Text("Nearest Frame").tag(TimelineTimeRemapInterpolation.nearest)
                            Text("Frame Blend").tag(TimelineTimeRemapInterpolation.frameBlend)
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    Text("Time remapping maps each output frame to a source-media frame. Frame Blend mixes adjacent decoded frames; optical-flow interpolation is not included.")
                }

                if isEnabled {
                    Section("Animation Curve") {
                        HStack {
                            Label("\(keyframes.count) keyframes", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                            Spacer()
                            Button("Edit Graph") { showingGraphEditor = true }
                                .fontWeight(.semibold)
                                .disabled(keyframes.isEmpty)
                        }
                        Button {
                            addKeyframeAtPlayhead()
                        } label: {
                            Label("Add Keyframe at Playhead", systemImage: "plus.diamond")
                        }
                    }

                    Section("Mapping") {
                        LabeledContent("Output frame", value: String(currentOutputFrame))
                        LabeledContent("Source frame", value: String(currentSourceFrame))
                        LabeledContent("Source duration", value: "\(sourceDurationFrames) frames")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FlowTheme.background)
            .navigationTitle("Time Remapping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply(isEnabled ? keyframes : nil, interpolation)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showingGraphEditor) {
                TimelineGraphEditorPanel(
                    keyframes: $keyframes,
                    currentFrame: currentOutputFrame,
                    frameRate: frameRate,
                    initialProperty: "timeRemap",
                    layerStartFrame: layerStartFrame,
                    viewport: $viewport,
                    curveViewportState: $curveViewportState,
                    onSeekFrame: onSeekFrame
                ) { updated in
                    keyframes = updated
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: isEnabled) { enabled in
            guard enabled, keyframes.isEmpty else { return }
            let lastOutput = max(durationFrames - 1, 1)
            keyframes = [
                TimelineKeyframe(frame: 0, property: "timeRemap", values: [Double(defaultStartSourceFrame)]),
                TimelineKeyframe(frame: lastOutput, property: "timeRemap", values: [Double(defaultEndSourceFrame)])
            ]
        }
    }

    private func addKeyframeAtPlayhead() {
        keyframes = TimelineGraphEngine.addKeyframe(
            keyframes,
            property: "timeRemap",
            frame: currentOutputFrame,
            values: [Double(currentSourceFrame)]
        )
    }
}
