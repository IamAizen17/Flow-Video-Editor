import SwiftUI

struct MediaInformationPanel: View {
    let asset: MediaAsset
    let url: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var information: MediaInformation?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: symbol)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(FlowTheme.accent)
                            .frame(width: 48, height: 48)
                            .background(FlowTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(asset.originalName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                                .lineLimit(2)
                            Text(asset.kind.rawValue.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 15))

                    if isLoading {
                        ProgressView("Reading media metadata…")
                            .tint(FlowTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(24)
                    } else if let information {
                        VStack(spacing: 0) {
                            row("File Name", information.fileName)
                            row("Size", information.fileSizeDescription)
                            row("Resolution", resolution(information))
                            row("Aspect Ratio", information.aspectRatio ?? "Not available")
                            row("Frame Rate", information.frameRate.map { String(format: "%.3g fps", $0) } ?? "Not applicable")
                            row("Codec", information.codec ?? "Not available")
                            row("Bitrate", information.bitrate.map { String(format: "%.2f Mbps", Double($0) / 1_000_000) } ?? "Not available")
                            row("Type", information.mediaType, last: true)
                        }
                        .padding(.horizontal, 14)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 15))
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                            .padding(14)
                    }
                }
                .padding(16)
            }
            .background(FlowTheme.background)
            .navigationTitle("Media Information")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task(id: url) {
            guard let url else {
                errorMessage = "The source media file is missing."
                isLoading = false
                return
            }
            isLoading = true
            do {
                information = try await MediaInformation.inspect(url: url, kind: asset.kind, displayName: asset.originalName)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
        .preferredColorScheme(.dark)
    }

    private var symbol: String {
        switch asset.kind {
        case .video: return "video.fill"
        case .image: return "photo.fill"
        case .audio: return "waveform"
        default: return "doc.fill"
        }
    }

    private func resolution(_ information: MediaInformation) -> String {
        guard let width = information.width, let height = information.height else { return "Not available" }
        return "\(width) × \(height)"
    }

    private func row(_ title: String, _ value: String, last: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FlowTheme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(FlowTheme.primaryText)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
        }
    }
}
