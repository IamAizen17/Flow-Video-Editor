import SwiftUI

private enum AppSection { case home, projects, ai, settings }

struct AppRootView: View {
    @EnvironmentObject private var projectStore: ProjectStore
    @AppStorage("flow.app.language") private var appLanguage = "system"
    @AppStorage("flow.theme") private var activeTheme = "Flow Default"
    @AppStorage("flow.onboarding.completed") private var hasCompletedOnboarding = false
    @AppStorage("flow.theme.background") private var customThemeBackground = "#0B0716"
    @AppStorage("flow.theme.surface") private var customThemeSurface = "#151021"
    @AppStorage("flow.theme.elevated") private var customThemeElevated = "#211A30"
    @AppStorage("flow.theme.accent") private var customThemeAccent = "#FF5A79"
    @AppStorage("flow.customization.fontFamily") private var interfaceFontFamily = "System"
    @AppStorage("flow.customization.fontScale") private var interfaceFontScale = 1.0
    @AppStorage("flow.customization.density") private var interfaceDensity = "Comfortable"
    @AppStorage("flow.customization.accent") private var customizationAccent = "#FF5A79"
    @AppStorage("flow.customization.reduceMotion") private var reduceInterfaceMotion = false
    @State private var selectedSection: AppSection = .home
    @State private var showingNewProject = false
    @State private var showingDeveloperMenu = false
    @State private var activeProject: EditorProject?
    @State private var selectedProjectIDs: Set<UUID> = []
    @State private var showingBulkDeleteConfirmation = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let _ = interfaceDensity
        let _ = customizationAccent
        NavigationStack {
            AnyView(
            ZStack {
                FlowTheme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    FlowBrandHeader(onDeveloperMenuRequested: { showingDeveloperMenu = true }).id(activeTheme)
                    Group {
                    switch selectedSection {
                    case .home: HomeView(onCreate: presentNewProject, onOpen: openProject, onOpenAI: { selectedSection = .ai }, onOpenProjects: { selectedSection = .projects })
                    case .projects: ProjectsView(onOpen: openProject, selectedProjectIDs: $selectedProjectIDs)
                    case .ai: AIFeaturesView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(activeTheme)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { navigationDock }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: Binding(
                get: { activeProject != nil },
                set: { if !$0 { activeProject = nil } }
            )) {
                AnyView(activeProject.map { AnyView(EditorWorkspaceView(project: $0)) } ?? AnyView(EmptyView()))
            }
            .sheet(isPresented: $showingNewProject) {
                NewProjectPanel { project in
                    showingNewProject = false
                    selectedSection = .home
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { activeProject = project }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Delete \(selectedProjectIDs.count) selected projects?", isPresented: $showingBulkDeleteConfirmation, titleVisibility: .visible) {
                Button("Delete \(selectedProjectIDs.count) Projects", role: .destructive) {
                    let deletedCount = selectedProjectIDs.count
                    projectStore.deleteProjects(withIDs: selectedProjectIDs)
                    if let error = projectStore.lastError {
                        AppFeedbackCenter.shared.presentError("Project deletion failed", error)
                    } else {
                        AppFeedbackCenter.shared.presentSuccess("Projects deleted", "\(deletedCount) projects were deleted.")
                    }
                    selectedProjectIDs.removeAll()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the selected project files and imported media. This action cannot be undone.")
            }
            )
        }
        .sheet(isPresented: $showingDeveloperMenu) {
            DeveloperMenuView()
        }
        .fullScreenCover(isPresented: Binding(get: { !hasCompletedOnboarding }, set: { if !$0 { hasCompletedOnboarding = true } })) {
            FlowOnboardingView { selectedTheme in
                activeTheme = selectedTheme
                hasCompletedOnboarding = true
                if selectedTheme == "White Theme" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                        AppFeedbackCenter.shared.presentAchievement(
                            "Achievement unlocked: Daylight Menace",
                            "Ouu shi who tf edits using light theme cuh😭✌🏻"
                        )
                    }
                }
            }
            .interactiveDismissDisabled()
        }
        .tint(FlowTheme.accent)
        .transaction { transaction in
            if reduceInterfaceMotion { transaction.animation = nil }
        }
        .preferredColorScheme(activeTheme == "White Theme" || activeTheme == "Eye Protection" ? .light : .dark)
        .environment(\.locale, Locale(identifier: appLanguage == "system" ? Locale.current.identifier : appLanguage))
         .environment(\.font, interfaceFontFamily == "System" ? .system(size: CGFloat(14 * interfaceFontScale)) : .custom(interfaceFontFamily, size: CGFloat(14 * interfaceFontScale)))
        .onChange(of: selectedSection) { section in
            if section != .projects { selectedProjectIDs.removeAll() }
        }
        .onChange(of: projectStore.projects.map(\.id)) { ids in
            selectedProjectIDs.formIntersection(Set(ids))
        }
        .onChange(of: activeProject?.id) { projectID in
            if projectID != nil { AppFeedbackCenter.shared.dismiss() }
        }
        .onAppear { migratePreviewPreferences() }
        .overlay(alignment: .topLeading) {
            AppToastOverlay()
                .padding(.top, 8)
                .padding(.leading, 12)
                .zIndex(100)
        }
    }

    private var navigationDock: some View {
        Group {
            if selectedProjectIDs.isEmpty {
                HStack(spacing: 5) {
                    dockButton("Home", symbol: "house.fill", section: .home)
                    dockButton("Projects", symbol: "square.stack.3d.up.fill", section: .projects)
                    Button(action: presentNewProject) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New project")
                    dockButton("AI", symbol: "sparkles", section: .ai)
                    dockButton("Settings", symbol: "gearshape.fill", section: .settings)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
            } else {
                HStack(spacing: 10) {
                    Button { selectedProjectIDs.removeAll() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .frame(width: 38, height: 38)
                            .background(FlowTheme.elevated, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close project selection")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(selectedProjectIDs.count) selected")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("Project selection")
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer(minLength: 8)
                    Button { showingBulkDeleteConfirmation = true } label: {
                        Label("Delete", systemImage: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedProjectIDs.isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: verticalSizeClass == .compact ? 760 : 520)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(FlowTheme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .stroke(FlowTheme.separator.opacity(0.9), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.22), radius: 18, y: 7)
        }
        .padding(.horizontal, 12)
        .padding(.top, 5)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity)
        .background(Color.clear)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func dockButton(_ title: String, symbol: String, section: AppSection) -> some View {
        let selected = selectedSection == section
        return Button { selectedSection = section } label: {
            Group {
                if verticalSizeClass == .compact {
                    HStack(spacing: 7) {
                        Image(systemName: symbol).font(.system(size: 14, weight: selected ? .semibold : .medium))
                        Text(title).font(.system(size: 10, weight: selected ? .bold : .medium)).lineLimit(1)
                    }
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 16, weight: selected ? .semibold : .medium)).frame(height: 19)
                        Text(title).font(.system(size: 8, weight: selected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.78)
                        Capsule().fill(selected ? FlowTheme.accent : Color.clear).frame(width: selected ? 12 : 4, height: 3)
                    }
                }
            }
            .foregroundStyle(selected ? FlowTheme.accent : FlowTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: verticalSizeClass == .compact ? 38 : 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func migratePreviewPreferences() {
        let defaults = UserDefaults.standard
        for suffix in ["preview.cacheWhenIdle", "preview.diskCacheEnabled", "defaults.aspect", "defaults.resolution", "defaults.fps", "defaults.background", "editing.showAllLayersWhenSelected"] {
            let sourceKey = "flow.\(suffix)"
            let destinationKey = "flow.\(suffix)"
            if defaults.object(forKey: destinationKey) == nil,
               let value = defaults.object(forKey: sourceKey) {
                defaults.set(value, forKey: destinationKey)
            }
        }
    }

    private func presentNewProject() { showingNewProject = true }
    private func openProject(_ project: EditorProject) {
        AppFeedbackCenter.shared.dismiss()
        activeProject = project
    }
}

private struct AIFeaturesView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(FlowTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI Features")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                    Text("CREATIVE ASSISTANCE")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(FlowTheme.secondaryText)
                }
            }
            Text("Intelligent editing tools are being developed for Flow Editor.")
                .font(.system(size: 11))
                .foregroundStyle(FlowTheme.secondaryText)
            Text("COMING SOON")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(FlowTheme.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(FlowTheme.accent.opacity(0.10), in: Capsule())
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FlowTheme.background)
    }
}


private struct FlowBrandHeader: View {
    let onDeveloperMenuRequested: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image("FlowIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("FLOW").font(.custom("AvenirNext-DemiBold", size: 15)).tracking(2.1).foregroundStyle(FlowTheme.primaryText)
                Text("VIDEO EDITOR").font(.system(size: 8, weight: .semibold, design: .monospaced)).tracking(1.2).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .frame(maxWidth: 920).frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowTheme.background)
        .contentShape(Rectangle())
        .onTapGesture(count: 10, perform: onDeveloperMenuRequested)
        .accessibilityLabel("FLOW Video Editor. Tap ten times for developer options.")
    }
}
