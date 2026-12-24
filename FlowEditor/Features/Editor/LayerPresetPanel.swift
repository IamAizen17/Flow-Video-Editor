import SwiftUI

struct LayerPresetPanel: View {
    let layer: TimelineLayer
    let onApply: (TimelineLayerPreset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var presets: [TimelineLayerPreset] = []
    @State private var presetName = ""
    @State private var errorMessage: String?
    private let store = LayerPresetStore()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("SAVE CURRENT LAYER")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(FlowTheme.secondaryText)
                        HStack(spacing: 8) {
                            TextField("Preset name", text: $presetName)
                                .font(.system(size: 12, weight: .medium))
                                .padding(11)
                                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                            Button(action: saveCurrent) {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(FlowTheme.background)
                                    .frame(width: 40, height: 40)
                                    .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(FlowEditorControlButtonStyle())
                            .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(13)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("SAVED PRESETS")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(FlowTheme.secondaryText)
                        if presets.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "square.stack.3d.up")
                                    .font(.system(size: 23))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                Text("No Presets Yet")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text("Save a layer's transform, appearance and effect settings to reuse them later.")
                                    .font(.system(size: 10))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                        } else {
                            ForEach(presets) { preset in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(preset.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(FlowTheme.primaryText)
                                        Text(preset.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 9))
                                            .foregroundStyle(FlowTheme.secondaryText)
                                    }
                                    Spacer(minLength: 4)
                                    Button {
                                        onApply(preset)
                                        dismiss()
                                    } label: {
                                        Text("Apply")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(FlowTheme.background)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(FlowTheme.accent, in: Capsule())
                                    }
                                    .buttonStyle(FlowEditorControlButtonStyle())
                                    Button {
                                        delete(preset)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(FlowTheme.secondaryText)
                                            .frame(width: 30, height: 30)
                                            .background(FlowTheme.elevated, in: Circle())
                                    }
                                    .buttonStyle(FlowEditorControlButtonStyle())
                                }
                                .padding(12)
                                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
                            }
                        }
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
            }
            .background(FlowTheme.background)
            .navigationTitle("Layer Presets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { loadPresets() }
        .preferredColorScheme(.dark)
    }

    private func loadPresets() {
        do {
            presets = try store.load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveCurrent() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            try store.save(TimelineLayerPreset(name: name, from: layer))
            presetName = ""
            loadPresets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ preset: TimelineLayerPreset) {
        do {
            try store.delete(preset.id)
            loadPresets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
