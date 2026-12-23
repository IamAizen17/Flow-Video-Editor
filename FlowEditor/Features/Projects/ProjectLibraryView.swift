import SwiftUI
import UIKit

struct ProjectLibraryView: View {
    @EnvironmentObject private var store: ProjectStore
    @State private var showingNewProject = false
    @State private var projectName = ""
    @State private var searchText = ""

    private var filteredProjects: [EditorProject] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.projects }
        return store.projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private let columns = [GridItem(.adaptive(minimum: 270), spacing: 14)]

    var body: some View {
        NavigationStack {
            ZStack {
                FlowTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        createProjectCard
                        if !store.projects.isEmpty {
                            projectSearch
                            HStack(alignment: .firstTextBaseline) {
                                Text("RECENT PROJECTS")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .tracking(1.8)
                                    .foregroundStyle(FlowTheme.secondaryText)
                                Spacer()
                                Text("\(store.projects.count) PROJECT\(store.projects.count == 1 ? "" : "S")")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(FlowTheme.subtleText)
                            }
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(filteredProjects) { project in
                                    NavigationLink {
                                        EditorWorkspaceView(project: project)
                                    } label: {
                                        ProjectCard(project: project)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if filteredProjects.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(FlowTheme.secondaryText)
                                    Text("No matching projects").font(.headline)
                                    Text("Try another project name.").font(.caption).foregroundStyle(FlowTheme.secondaryText)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                            }
                        } else {
                            emptyState
                        }
                        if let error = store.lastError {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    .frame(maxWidth: 920)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNewProject) {
                NewProjectSheet(projectName: $projectName) { name in
                    guard store.createProject(name: name) != nil else { return false }
                    projectName = ""
                    return true
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var projectSearch: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(FlowTheme.secondaryText)
            TextField("Search projects", text: $searchText)
                .font(.system(size: 14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(FlowTheme.primaryText)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                .accessibilityLabel("Clear project search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 1))
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: "circle.grid.3x3.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(FlowTheme.accent)
                    Text("FLOW EDITOR")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(2.5)
                        .foregroundStyle(FlowTheme.accent)
                }
                Text("Your creative space.")
                    .font(.system(size: 29, weight: .bold, design: .rounded))
                    .foregroundStyle(FlowTheme.primaryText)
                Text("Projects, compositions and ideas in one place.")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer(minLength: 8)
            Button { showingNewProject = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(FlowTheme.background)
                    .frame(width: 46, height: 46)
                    .background(FlowTheme.accent, in: Circle())
            }
            .accessibilityLabel("Create project")
        }
    }

    private var createProjectCard: some View {
        Button { showingNewProject = true } label: {
            HStack(spacing: 15) {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(FlowTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start a new project").font(.system(size: 15, weight: .semibold))
                    Text("Create a composition and start editing").font(.system(size: 12)).foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(FlowTheme.accent)
            }
            .padding(16)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(FlowTheme.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(FlowTheme.accent.opacity(0.8))
            Text("Nothing here yet")
                .font(.system(size: 17, weight: .semibold))
            Text("Your projects will appear here. Create one to open the editor.")
                .font(.system(size: 13))
                .foregroundStyle(FlowTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 38)
        .background(FlowTheme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct ProjectCard: View {
    let project: EditorProject
    @State private var thumbnailData: Data?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                LinearGradient(colors: [FlowTheme.elevated, FlowTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let thumbnailData, let thumbnail = UIImage(data: thumbnailData) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: 35, weight: .ultraLight))
                        .foregroundStyle(FlowTheme.accent.opacity(0.75))
                }
                VStack {
                    HStack {
                        Text("\(project.width) × \(project.height)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.black.opacity(0.35), in: Capsule())
                        Spacer()
                        Text("\(project.frameRate) FPS")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.black.opacity(0.35), in: Capsule())
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(height: 112)
            VStack(alignment: .leading, spacing: 6) {
                Text(project.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                    .lineLimit(1)
                HStack {
                    Label("\(project.media.count) assets", systemImage: "square.stack.3d.up")
                    Spacer()
                    Text(project.modifiedAt, style: .relative).textCase(.lowercase)
                }
                .font(.system(size: 10))
                .foregroundStyle(FlowTheme.secondaryText)
            }
            .padding(13)
        }
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(FlowTheme.separator, lineWidth: 1))
        .task(id: project.modifiedAt) {
            thumbnailData = await ProjectThumbnailService().thumbnailData(for: project)
        }
    }
}

private struct NewProjectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var projectName: String
    let onCreate: (String) -> Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Give your next idea a name.")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                TextField("Untitled Project", text: $projectName)
                    .textInputAutocapitalization(.words)
                    .padding(14)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                Text("You can configure the composition after creating it.")
                    .font(.caption)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Button {
                    if onCreate(projectName) {
                        dismiss()
                    }
                } label: {
                    Text("Create project")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(FlowTheme.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(22)
            .background(FlowTheme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") { dismiss() }.foregroundStyle(FlowTheme.secondaryText)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
