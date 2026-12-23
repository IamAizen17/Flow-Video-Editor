import SwiftUI

struct ProjectPackageExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let projectName: String
    let onExport: (Bool) -> Void
    @State private var includeMedia = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PROJECT PACKAGE")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(FlowTheme.accent)
                        Text(projectName)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("Choose what to include in the editable Flow project file.")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        FlowSectionLabel(title: "Package Contents")
                        Toggle(isOn: $includeMedia) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Include imported media")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text(includeMedia
                                     ? "Project, compositions and imported source files are packaged together."
                                     : "Only the project structure and editable layers are included. Media layers will be omitted.")
                                    .font(.system(size: 9))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(FlowTheme.accent)
                    }
                    .padding(12)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(FlowTheme.separator, lineWidth: 0.8))

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(FlowTheme.accent)
                            Text("Flow Project Format")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                        }
                        Text("The .flowproj file uses a compact, reversible encoded format. It is not encrypted and does not prevent someone from reverse engineering or extracting its contents.")
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(FlowTheme.separator, lineWidth: 0.8))
                }
                .padding(14)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(FlowTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    onExport(includeMedia)
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Export Project File")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 45)
                    .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 7)
                .background(FlowTheme.surface)
                .overlay(alignment: .top) { Rectangle().fill(FlowTheme.separator).frame(height: 0.8) }
            }
            .navigationTitle("Project File")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    .accessibilityLabel("Close project export")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct ProjectPackageImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let project: EditorProject
    let packagedMediaCount: Int
    let onImport: () -> Void

    private var allLayers: [TimelineLayer] {
        project.compositions.flatMap(\.layers)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    overviewCard
                    detailsSection("PROJECT INFORMATION") {
                        detailRow("Project name", project.name)
                        detailRow("Resolution", "\(project.width) × \(project.height)")
                        detailRow("Frame rate", "\(project.frameRate) FPS")
                        detailRow("Duration", TimelineTimebase.timecode(for: TimelineTimebase.frame(for: project.duration, frameRate: project.frameRate), frameRate: project.frameRate))
                        detailRow("Media files", "\(packagedMediaCount) included")
                    }
                    if project.media.isEmpty || packagedMediaCount == 0 {
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(FlowTheme.accent)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("No media included")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text("You can add media after importing. Select the missing media layer and choose Replace to attach a source file.")
                                    .font(.system(size: 10))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 1))
                    }
                    Text("Only the project structure and included media will be imported.")
                        .font(.system(size: 10))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
            }
            .background(FlowTheme.background)
            .navigationTitle("Inspect Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        onImport()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(FlowTheme.accent)
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(project.name)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(FlowTheme.primaryText)
            Text("Project import summary")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(FlowTheme.separator, lineWidth: 1))
    }

    private func layerCard(_ layer: TimelineLayer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(layer.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Text(layer.source.rawValue.uppercased())
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(FlowTheme.accent)
            }
            ForEach(Array(layerProperties(layer).enumerated()), id: \.offset) { item in
                detailRow(item.element.0, item.element.1)
            }
        }
        .padding(9)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    private func layerProperties(_ layer: TimelineLayer) -> [(String, String)] {
        let t = layer.transform
        var rows: [(String, String)] = [
            ("Layer ID", layer.id.uuidString),
            ("Track index", "\(layer.trackIndex)"),
            ("Start / duration / end", "\(layer.startFrame) / \(layer.durationFrames) / \(layer.endFrame) frames"),
            ("Visibility / locked / solo / shy", "\(layer.isVisible) / \(layer.isLocked) / \(layer.isSolo ?? false) / \(layer.isShy ?? false)"),
            ("Transform anchor", "\(t.anchorX), \(t.anchorY)"),
            ("Transform position", "\(t.positionX), \(t.positionY)"),
            ("Transform scale", "\(t.scaleX)%, \(t.scaleY)%"),
            ("Rotation / opacity", "\(t.rotation)° / \(t.opacity)%"),
            ("Skew", "\(t.skewX)°, \(t.skewY)°"),
            ("Blend mode", layer.blendMode?.title ?? "Normal"),
            ("Keyframes", "\(layer.keyframes.count)"),
            ("Keyframe records", String(describing: layer.keyframes)),
            ("Time-remap keyframes", "\(layer.timeRemapKeyframes?.count ?? 0)"),
            ("Time-remap records", String(describing: layer.timeRemapKeyframes ?? [])),
            ("Time-remap interpolation", layer.timeRemapInterpolation?.rawValue ?? "None"),
            ("Clips", "\(layer.clips.count)"),
            ("Clip records", String(describing: layer.clips)),
            ("Text animators", "\(layer.textAnimators?.count ?? 0)"),
            ("Text animator records", String(describing: layer.textAnimators ?? [])),
            ("Built-in effects", String(describing: layer.effects ?? [])),
            ("Package effects", String(describing: layer.packageEffects ?? [])),
            ("Audio settings", layer.audioSettings.map { String(describing: $0) } ?? "None"),
            ("Shape properties", layer.shape.map { String(describing: $0) } ?? "None"),
            ("Text content", layer.text ?? "None"),
            ("Text style", layer.textStyle.map { String(describing: $0) } ?? "None"),
            ("Parent layer", layer.parentLayerID?.uuidString ?? "None"),
            ("Matte source / mode", "\(layer.matteSourceLayerID?.uuidString ?? "None") / \(layer.matteMode.map { String(describing: $0) } ?? "None")"),
            ("Precomposition", layer.precompositionID?.uuidString ?? "None"),
            ("Source media", layer.sourceMediaID?.uuidString ?? "None"),
            ("Border", layer.border.map { String(describing: $0) } ?? "None"),
            ("Shadow", layer.shadow.map { String(describing: $0) } ?? "None")
        ]
        rows.append(("Keyframe data", layer.keyframes.map { "frame \($0.frame): \($0.property)=\($0.values)" }.joined(separator: "; ").ifEmpty("None")))
        return rows
    }

    private func detailsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 9, weight: .bold)).tracking(1.1).foregroundStyle(FlowTheme.accent)
            VStack(alignment: .leading, spacing: 7, content: content)
        }
        .padding(12)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 1))
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(FlowTheme.secondaryText)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(FlowTheme.primaryText).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func countPill(_ value: String) -> some View {
        Text(value).font(.system(size: 8, weight: .semibold)).foregroundStyle(FlowTheme.accent)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(FlowTheme.accent.opacity(0.1), in: Capsule())
    }

    private func durationLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "Unknown" }
        return String(format: "%.2f s", seconds)
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
