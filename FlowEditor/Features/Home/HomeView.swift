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
            VStack(alignment: .leading, spacing: 14) {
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
                    Image("WelcomeBanner")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 112, height: 56)
                        .background(LinearGradient(colors: [FlowTheme.accent.opacity(0.32), FlowTheme.elevated], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(FlowTheme.separator, lineWidth: 0.8))
                        .accessibilityLabel("Flow Editor welcome artwork")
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
                            Button { onOpen(project) } label: {
                                HomeProjectRow(project: project)
                            }
                            .buttonStyle(.plain)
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

    private func relativeLabel(referenceDate: Date) -> String {
        let seconds = max(0, Int(referenceDate.timeIntervalSince(project.modifiedAt)))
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
        VStack(alignment: .leading, spacing: 10) {
            ProjectThumbnail(project: project, height: 108)
                .frame(maxWidth: .infinity)
                .frame(height: 108)
                .overlay(alignment: .topTrailing) {
                    Text(project.aspectRatioLabel)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.black.opacity(0.58), in: Capsule()).padding(8)
                }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name).font(.system(size: 13, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                    Text("\(project.width) × \(project.height)")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(relativeLabel(referenceDate: .now))
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(FlowTheme.accent)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.subtleText)
                }
            }
        }
        .padding(10)
        .background(LinearGradient(colors: [FlowTheme.surface, FlowTheme.elevated.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(FlowTheme.separator, lineWidth: 0.9))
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
