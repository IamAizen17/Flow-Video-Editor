import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: ProjectStore
    let onCreate: () -> Void
    let onOpen: (EditorProject) -> Void
    var onOpenAI: () -> Void = {}
    var onOpenProjects: () -> Void = {}
    @State private var welcomeEmphasis = false
    @AppStorage("flow.customization.reduceMotion") private var reduceMotion = false

    private var recentProjects: [EditorProject] {
        Array(store.projects.sorted { $0.modifiedAt > $1.modifiedAt }.prefix(3))
    }

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FlowSpacing.medium) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("WELCOME TO FLOW EDITOR")
                            .font(FlowTheme.interfaceFont(size: 11, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(welcomeEmphasis ? FlowTheme.primaryText : FlowTheme.accent)
                        Text("Your next composition starts here.")
                            .font(FlowTheme.interfaceFont(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text("CREATE · EDIT · MAKE IT MOVE")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .tracking(0.9)
                            .foregroundStyle(FlowTheme.accent)
                    }
                    Spacer(minLength: 0)
                    WelcomeBannerView()
                }
                .padding(.horizontal, 13)
                .frame(height: 82)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(FlowTheme.accent).frame(width: 3).padding(.vertical, 10) }
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.8))
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { welcomeEmphasis = true }
                }

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("YOUR WORKSPACE")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .tracking(1.8)
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("\(store.projects.count) project\(store.projects.count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                    Button(action: onCreate) {
                        HStack(spacing: 7) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                            Text("New Project").font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Create new project")
                }

                HStack(alignment: .center) {
                    FlowSectionLabel(title: "Recent Projects", trailing: "LATEST 3")
                    Button(action: onOpenProjects) {
                        HStack(spacing: 4) {
                            Text("ALL PROJECTS")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(FlowTheme.accent)
                        .padding(.leading, 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View all projects")
                }

                if recentProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 9) {
                            Image(systemName: "rectangle.stack.badge.plus")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(FlowTheme.accent)
                            Text("No projects yet")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                        }
                        Text("Create a project to start editing.")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Button(action: onCreate) {
                            Text("Create project")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FlowTheme.accent)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(FlowTheme.separator, lineWidth: 0.8))
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(recentProjects) { project in
                            HomeProjectRow(project: project) { onOpen(project) }
                        }
                    }
                }

                if let error = store.lastError {
                    Text(error)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 20)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
    }
}

private struct HomeProjectRow: View {
    let project: EditorProject
    let onOpen: () -> Void

    private func relativeLabel() -> String {
        let seconds = max(0, Int(Date.now.timeIntervalSince(project.modifiedAt)))
        if seconds < 60 { return "Just now" }
        if seconds < 3_600 {
            let minutes = max(1, seconds / 60)
            return "\(minutes) \(minutes == 1 ? "min" : "mins") ago"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: project.modifiedAt)
    }

    var body: some View {
        let compact = UserDefaults.standard.string(forKey: "flow.customization.density") == "Compact"
        HStack(spacing: compact ? 7 : 10) {
            ProjectThumbnail(project: project, height: compact ? 64 : 76)
                .frame(width: compact ? 92 : 104, height: compact ? 64 : 76)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Text(project.aspectRatioLabel)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(.black.opacity(0.62), in: Capsule()).padding(5)
                }
            VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                Text(project.name).font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                Text("\(project.width) × \(project.height)")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(FlowTheme.secondaryText)
                Text(relativeLabel()).font(.system(size: 9, weight: .medium))
                    .foregroundStyle(FlowTheme.subtleText)
                Button(action: onOpen) {
                    HStack(spacing: 5) {
                        Text("Open Project")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(FlowTheme.accent)
                    .padding(.top, 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(project.name)")
            }
            Spacer(minLength: 0)
        }
        .padding(compact ? 7 : 9)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(FlowTheme.separator, lineWidth: 0.8))
        .contentShape(Rectangle())
    }
}

struct ProjectThumbnail: View {
    let project: EditorProject
    var height: CGFloat = 104
    @State private var thumbnail: UIImage?

    private var thumbnailAssetID: UUID? {
        project.media.first(where: { $0.kind == .image || $0.kind == .video })?.id
    }

    var body: some View {
        ZStack {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
            } else {
                Color(hex: project.backgroundHex)
                Image(systemName: "play.rectangle")
                    .font(.system(size: 18, weight: .ultraLight))
                    .foregroundStyle(FlowTheme.accent.opacity(0.75))
            }
            RoundedRectangle(cornerRadius: 4)
                .stroke(FlowTheme.accent.opacity(0.55), lineWidth: 1)
                .padding(8)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(CGFloat(project.width) / CGFloat(max(project.height, 1)), contentMode: .fit)
        .frame(maxHeight: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
        .task(id: thumbnailAssetID) {
            thumbnail = nil
            guard thumbnailAssetID != nil,
                  let data = await ProjectThumbnailService().thumbnailData(for: project),
                  !Task.isCancelled else { return }
            thumbnail = UIImage(data: data)
        }
    }
}
