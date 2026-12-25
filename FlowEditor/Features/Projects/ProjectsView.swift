import SwiftUI
import UniformTypeIdentifiers

private enum ProjectSort: String, CaseIterable {
    case recent = "Recently Modified"
    case oldest = "Date Created"
    case alphabetical = "Name"
    case pinned = "Pinned First"
    case favorites = "Favorites First"
    case tags = "Tags"
}

struct ProjectsView: View {
    @EnvironmentObject private var store: ProjectStore
    let onOpen: (EditorProject) -> Void
    @Binding var selectedProjectIDs: Set<UUID>
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var sort: ProjectSort = .recent
    @State private var showingFlowImporter = false
    @State private var showingMediaRelinker = false
    @State private var mediaRelinkProject: EditorProject?
    @State private var selectedProject: EditorProject?
    @State private var renameText = ""
    @State private var showingRename = false
    @State private var showingDelete = false
    @State private var exportDocument: FlowProjectDocument?
    @State private var showingExporter = false
    @State private var showingPackageExport = false
    @State private var showingPackageImport = false
    @State private var pendingImportData: Data?
    @State private var pendingImportFileName = ""
    @State private var pendingImportProject: EditorProject?
    @State private var pendingImportMediaCount = 0
    @State private var packageActivity: String?
    @State private var tagInput = ""
    @State private var showingTagEditor = false

    private var visibleProjects: [EditorProject] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = store.projects.filter { project in
            query.isEmpty || project.name.localizedCaseInsensitiveContains(query) || project.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
        switch sort {
        case .recent: return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
        case .oldest: return filtered.sorted { $0.createdAt < $1.createdAt }
        case .alphabetical: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .pinned: return filtered.sorted { $0.isPinned == $1.isPinned ? $0.modifiedAt > $1.modifiedAt : $0.isPinned }
        case .favorites: return filtered.sorted { $0.isFavorite == $1.isFavorite ? $0.modifiedAt > $1.modifiedAt : $0.isFavorite }
        case .tags:
            return filtered.sorted {
                let left = $0.tags.first ?? String(UnicodeScalar(0x10FFFF)!)
                let right = $1.tags.first ?? String(UnicodeScalar(0x10FFFF)!)
                let order = left.localizedCaseInsensitiveCompare(right)
                return order == .orderedSame
                    ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    : order == .orderedAscending
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FlowSpacing.medium) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(selectedProjectIDs.isEmpty ? "Projects" : "Select Projects")
                            .font(.system(size: 19, weight: .semibold))
                        Text(selectedProjectIDs.isEmpty ? "\(store.projects.count) projects · Sorted by \(sort.rawValue)" : "\(selectedProjectIDs.count) selected")
                            .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                    Menu {
                        ForEach(ProjectSort.allCases, id: \.self) { option in
                            Button { sort = option } label: {
                                if sort == option { Label(option.rawValue, systemImage: "checkmark") }
                                else { Text(option.rawValue) }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .frame(width: 36, height: 36)
                            .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 1))
                    }
                    .accessibilityLabel("Sort projects: \(sort.rawValue)")
                    Menu {
                        Button { showingFlowImporter = true } label: { Label("Import Flow / Alight Motion XML", systemImage: "square.stack.3d.up") }
                        Button {} label: { Label("Import After Effects Project (.aep) · Coming Soon", systemImage: "film") }
                            .disabled(true)
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel("Import project")
                }

                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(FlowTheme.secondaryText)
                    TextField("Search projects", text: $searchText)
                        .font(.system(size: 13)).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($isSearchFocused)
                        .submitLabel(.done)
                        .onSubmit { isSearchFocused = false }
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(FlowTheme.secondaryText)
                        }
                        .accessibilityLabel("Clear search")
                    }
                    if isSearchFocused {
                        Button("Done") { isSearchFocused = false }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FlowTheme.accent)
                            .accessibilityLabel("Dismiss keyboard")
                    }
                }
                .padding(.horizontal, 10).frame(height: 38).background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 1))

                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FlowTheme.subtleText)
                    Text("Flow projects and Alight Motion XML supported · AEP conversion unavailable")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(FlowTheme.secondaryText)
                    Spacer(minLength: 0)
                }

                if visibleProjects.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.stack").font(.system(size: 30, weight: .ultraLight)).foregroundStyle(FlowTheme.accent)
                        Text(searchText.isEmpty ? "No projects yet" : "No matching projects").font(.system(size: 16, weight: .semibold))
                        Text(searchText.isEmpty ? "Create a composition from the + button." : "Try a different search.")
                            .font(.system(size: 12)).foregroundStyle(FlowTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 38)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                        ForEach(visibleProjects) { project in projectRow(project) }
                    }
                }
                if let error = store.lastError { Text(error).font(.footnote).foregroundStyle(.orange) }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 18)
            .frame(maxWidth: 850).frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
        .scrollDismissesKeyboard(.interactively)
        .alert("Edit Project Tags", isPresented: $showingTagEditor) {
            TextField("Tags separated by commas", text: $tagInput)
            Button("Save", action: saveProjectTags)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add searchable tags such as client, social, draft or campaign.")
        }
        .overlay {
            if let packageActivity {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(packageActivity)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FlowTheme.primaryText)
                }
                .padding(18)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(FlowTheme.separator, lineWidth: 1))
            }
        }
        .fileImporter(isPresented: $showingFlowImporter, allowedContentTypes: [
            UTType(filenameExtension: "flowproj", conformingTo: .data) ?? .data,
            UTType(filenameExtension: "xml", conformingTo: .xml) ?? .xml
        ], allowsMultipleSelection: false) { result in
            handleProjectImport(result)
        }
        .fileImporter(isPresented: $showingMediaRelinker, allowedContentTypes: [.movie, .audio, .image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, let project = mediaRelinkProject else {
                if case .failure(let error) = result { AppFeedbackCenter.shared.presentError("Media relink failed", error.localizedDescription) }
                mediaRelinkProject = nil
                return
            }
            packageActivity = "Relinking missing media…"
            Task { @MainActor in
                let message = await store.relinkMissingMedia(from: urls, in: project)
                packageActivity = nil
                mediaRelinkProject = nil
                if let message {
                    AppFeedbackCenter.shared.presentSuccess("Media relinked", message)
                } else if let error = store.lastError {
                    AppFeedbackCenter.shared.presentError("Media relink failed", error)
                }
            }
        }
        .alert("Rename Project", isPresented: $showingRename) {
            TextField("Project name", text: $renameText)
            Button("Cancel", role: .cancel) { selectedProject = nil }
            Button("Save") {
                if let selectedProject { store.rename(selectedProject, to: renameText) }
                selectedProject = nil
            }
        }
        .confirmationDialog("Delete this project?", isPresented: $showingDelete, titleVisibility: .visible) {
            Button("Delete Project", role: .destructive) {
                if let selectedProject {
                    let deletedName = selectedProject.name
                    store.delete(selectedProject)
                    if let error = store.lastError {
                        AppFeedbackCenter.shared.presentError("Project deletion failed", error)
                    } else {
                        AppFeedbackCenter.shared.presentSuccess("Project deleted", "\(deletedName) was deleted.")
                    }
                }
                selectedProject = nil
            }
            Button("Cancel", role: .cancel) { selectedProject = nil }
        } message: {
            Text("The project manifest and its imported media will be deleted.")
        }
        .fileExporter(isPresented: $showingExporter, document: exportDocument, contentType: .data,
                      defaultFilename: (selectedProject?.name.replacingOccurrences(of: " ", with: "-") ?? "Flow-Project") + ".flowproj") { result in
            switch result {
            case .success:
                AppFeedbackCenter.shared.presentSuccess("Project exported", "The Flow project package was saved successfully.")
            case .failure(let error):
                store.lastError = "Project export failed: \(error.localizedDescription)"
                AppFeedbackCenter.shared.presentError("Project export failed", error.localizedDescription)
            }
        }
        .sheet(isPresented: $showingPackageExport) {
            if let project = selectedProject {
                ProjectPackageExportSheet(projectName: project.name) { includeMedia in
                    packageActivity = includeMedia ? "Preparing project and media…" : "Preparing project…"
                    Task { @MainActor in
                        let data = await store.exportProject(project, includeMedia: includeMedia)
                        packageActivity = nil
                        guard let data else {
                            if let error = store.lastError {
                                AppFeedbackCenter.shared.presentError("Project export failed", error)
                            }
                            return
                        }
                        exportDocument = FlowProjectDocument(data: data)
                        showingExporter = true
                    }
                }
            }
        }
        .sheet(isPresented: $showingPackageImport) {
            if let project = pendingImportProject {
                ProjectPackageImportSheet(project: project, packagedMediaCount: pendingImportMediaCount) {
                    guard let data = pendingImportData else { return }
                    let fileName = pendingImportFileName
                    packageActivity = "Importing project…"
                    Task { @MainActor in
                        let message = await store.importProject(data: data, fileName: fileName)
                        if let message {
                            AppFeedbackCenter.shared.presentSuccess("Project imported", message)
                        } else if let error = store.lastError {
                            AppFeedbackCenter.shared.presentError("Project import failed", error)
                        }
                        pendingImportData = nil
                        pendingImportFileName = ""
                        pendingImportProject = nil
                        pendingImportMediaCount = 0
                        packageActivity = nil
                    }
                }
            }
        }
    }

    private func handleProjectImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let fileName = url.lastPathComponent
            packageActivity = "Reading project file…"
            Task { @MainActor in
                do {
                    let data = try await Task.detached(priority: .userInitiated) {
                        try MediaImporter.readCoordinatedData(from: url)
                    }.value
                    if fileName.lowercased().hasSuffix(".xml") {
                        let message = await store.importAlightMotionXML(data: data, fileName: fileName)
                        if let message {
                            AppFeedbackCenter.shared.presentSuccess("Alight Motion project imported", message)
                        } else if let error = store.lastError {
                            AppFeedbackCenter.shared.presentError("Alight Motion XML import failed", error)
                        }
                    } else if fileName.lowercased().hasSuffix(".aep") {
                        _ = await store.importProject(data: data, fileName: fileName)
                        if let error = store.lastError {
                            AppFeedbackCenter.shared.presentError("Project import unavailable", error)
                        }
                    } else {
                        let package = try await Task.detached(priority: .userInitiated) {
                            try ProjectPackageService.decode(data)
                        }.value
                        pendingImportData = data
                        pendingImportFileName = fileName
                        pendingImportProject = package.project
                        pendingImportMediaCount = package.mediaFiles.count
                        showingPackageImport = true
                    }
                } catch {
                    store.lastError = "Project import failed: \\(error.localizedDescription)"
                    AppFeedbackCenter.shared.presentError("Project import failed", error.localizedDescription)
                }
                packageActivity = nil
            }
        case .failure(let error):
            store.lastError = "Project import failed: \\(error.localizedDescription)"
            AppFeedbackCenter.shared.presentError("Project import failed", error.localizedDescription)
        }
    }
    private func relativeDateLabel(_ date: Date, now: Date = .now) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 60 { return "Just now" }
        if elapsed < 3_600 {
            let minutes = max(1, elapsed / 60)
            return "\(minutes) \(minutes == 1 ? "min" : "mins") ago"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private func duplicateProject(_ project: EditorProject) {
        store.duplicate(project)
        if let error = store.lastError {
            AppFeedbackCenter.shared.presentError("Project duplication failed", error)
        } else {
            AppFeedbackCenter.shared.presentSuccess("Project duplicated", "\(project.name) was duplicated.")
        }
    }

    private func projectRow(_ project: EditorProject) -> some View {
        let isSelected = selectedProjectIDs.contains(project.id)
        return HStack(spacing: 12) {
            Button {
                if selectedProjectIDs.isEmpty { onOpen(project) }
                else { toggleSelection(project) }
            } label: {
                HStack(spacing: 12) {
                    ProjectThumbnail(project: project, height: 52)
                        .frame(width: 78, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .lineLimit(1)
                        Text("\(project.width) × \(project.height) · \(project.frameRate) FPS")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Label("\(project.media.count) assets", systemImage: "square.stack.3d.up")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text(relativeDateLabel(project.modifiedAt))
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.subtleText)
                        if !project.tags.isEmpty {
                            Text(project.tags.prefix(3).joined(separator: " · ")).font(.system(size: 8, weight: .medium)).foregroundStyle(FlowTheme.accent).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if project.isPinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(FlowTheme.accent) }
                    if project.isFavorite { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(FlowTheme.accent) }
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(FlowTheme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { projectActionMenu(project) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Project actions for \(project.name)")
        }
        .padding(8)
        .background(isSelected ? FlowTheme.accent.opacity(0.09) : FlowTheme.surface,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(isSelected ? FlowTheme.accent.opacity(0.65) : FlowTheme.separator, lineWidth: 0.8))
        .contextMenu { projectContextMenu(project, isSelected: isSelected) }
    }
    
    @ViewBuilder
    private func projectActionMenu(_ project: EditorProject) -> some View {
        Button { updateProjectMetadata(project) { $0.isFavorite.toggle() } } label: { Label(project.isFavorite ? "Remove Favorite" : "Add to Favorites", systemImage: project.isFavorite ? "star.slash" : "star") }
        Button { updateProjectMetadata(project) { $0.isPinned.toggle() } } label: { Label(project.isPinned ? "Unpin Project" : "Pin Project", systemImage: project.isPinned ? "pin.slash" : "pin") }
        Button { selectedProject = project; tagInput = project.tags.joined(separator: ", "); showingTagEditor = true } label: { Label("Edit Tags…", systemImage: "tag") }
        Button { toggleSelection(project) } label: { Label("Select", systemImage: "checkmark.circle") }
        Button {
            mediaRelinkProject = project
            showingMediaRelinker = true
        } label: { Label("Relink Missing Media…", systemImage: "arrow.triangle.2.circlepath") }
        Button {
            selectedProject = project
            showingPackageExport = true
        } label: { Label("Export as Project File", systemImage: "square.and.arrow.up") }
        Button {
            selectedProject = project
            renameText = project.name
            showingRename = true
        } label: { Label("Rename Project", systemImage: "pencil") }
        Button { duplicateProject(project) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button(role: .destructive) {
            selectedProject = project
            showingDelete = true
        } label: { Label("Delete", systemImage: "trash") }
    }

    @ViewBuilder
    private func projectContextMenu(_ project: EditorProject, isSelected: Bool) -> some View {
        Button { updateProjectMetadata(project) { $0.isFavorite.toggle() } } label: { Label(project.isFavorite ? "Remove Favorite" : "Add to Favorites", systemImage: project.isFavorite ? "star.slash" : "star") }
        Button { updateProjectMetadata(project) { $0.isPinned.toggle() } } label: { Label(project.isPinned ? "Unpin Project" : "Pin Project", systemImage: project.isPinned ? "pin.slash" : "pin") }
        Button { selectedProject = project; tagInput = project.tags.joined(separator: ", "); showingTagEditor = true } label: { Label("Edit Tags…", systemImage: "tag") }
        Button { toggleSelection(project) } label: {
            Label(isSelected ? "Deselect" : "Select", systemImage: isSelected ? "checkmark.circle.fill" : "checkmark.circle")
        }
        Button { onOpen(project) } label: { Label("Open Project", systemImage: "arrow.up.right.square") }
        Button {
            mediaRelinkProject = project
            showingMediaRelinker = true
        } label: { Label("Relink Missing Media…", systemImage: "arrow.triangle.2.circlepath") }
        Button {
            selectedProject = project
            showingPackageExport = true
        } label: { Label("Export as Project File", systemImage: "square.and.arrow.up") }
        Button {
            selectedProject = project
            renameText = project.name
            showingRename = true
        } label: { Label("Rename Project", systemImage: "pencil") }
        Button { duplicateProject(project) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button(role: .destructive) {
            selectedProject = project
            showingDelete = true
        } label: { Label("Delete", systemImage: "trash") }
    }

    private func updateProjectMetadata(_ project: EditorProject, _ update: (inout EditorProject) -> Void) {
        var updated = project
        update(&updated)
        store.save(updated)
    }

    private func saveProjectTags() {
        guard let selectedProject else { return }
        var updated = selectedProject
        updated.tags = Array(Set(tagInput.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        store.save(updated)
    }

    private func toggleSelection(_ project: EditorProject) {
        if selectedProjectIDs.contains(project.id) { selectedProjectIDs.remove(project.id) }
        else { selectedProjectIDs.insert(project.id) }
    }

    private func projectSize(_ project: EditorProject) -> String {
        let bytes = project.media.reduce(Int64(0)) { partial, asset in
            let url = (try? ProjectRepository().mediaURL(for: asset, projectID: project.id))
            let size = (try? url?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? nil
            return partial + Int64(size ?? 0)
        }
        if bytes < 1_048_576 { return "\(bytes / 1_024) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}

struct FlowProjectDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
