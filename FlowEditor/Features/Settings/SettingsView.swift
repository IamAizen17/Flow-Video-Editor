import SwiftUI
import UIKit
import Metal
import Darwin
import UniformTypeIdentifiers

private enum SupportTab: String, CaseIterable {
    case help = "Guides"
    case bug = "Report a Bug"
    case donate = "Donate"
}

struct SettingsView: View {
    @EnvironmentObject private var store: ProjectStore
    @ObservedObject private var memoryMonitor = MemoryPressureMonitor.shared
    @StateObject private var fontLibrary = FontLibraryService()
    @AppStorage("flow.defaults.aspect") private var aspect = "1:1"
    @AppStorage("flow.defaults.resolution") private var resolution = "1080p"
    @AppStorage("flow.defaults.fps") private var frameRate = 30
    @AppStorage("flow.defaults.background") private var background = "#080D16"
    @AppStorage("flow.export.autoSaveToPhotos") private var autoSaveRendersToPhotos = true
    @AppStorage("flow.preview.cacheWhenIdle") private var cacheFramesWhenIdle = true
    @AppStorage("flow.preview.diskCacheEnabled") private var diskCacheEnabled = true
    @AppStorage("flow.debug.previewHUD") private var previewDebugHUDEnabled = false
    @AppStorage("flow.editing.showAllLayersWhenSelected") private var showAllLayersWhenSelected = true
    @AppStorage("flow.editing.trackpadSnapping") private var trackpadSnappingEnabled = true
    @AppStorage("flow.feedback.enabled") private var taskFeedbackEnabled = true
    @AppStorage("flow.theme") private var theme = "Flow Default"
    @AppStorage("flow.theme.background") private var customThemeBackground = "#080D16"
    @AppStorage("flow.theme.surface") private var customThemeSurface = "#111A27"
    @AppStorage("flow.theme.elevated") private var customThemeElevated = "#1A2738"
    @AppStorage("flow.theme.accent") private var customThemeAccent = "#3185FF"
    @AppStorage("flow.customization.fontFamily") private var interfaceFontFamily = "System"
    @AppStorage("flow.customization.pendingFontFamily") private var pendingFontFamily = ""
    @AppStorage("flow.customization.fontScale") private var interfaceFontScale = 1.0
    @AppStorage("flow.customization.density") private var interfaceDensity = "Default"
    @AppStorage("flow.customization.accent") private var customizationAccent = "#3185FF"
    @AppStorage("flow.customization.reduceMotion") private var reduceMotion = false
    @AppStorage("flow.customization.haptics") private var interfaceHaptics = true
    @State private var expandedSettingsSections: Set<String> = []
    @State private var showingPurgePreviewCache = false
    @State private var showingPurgeAllCaches = false
    @State private var showingSupport = false
    @State private var showingFontImporter = false
    @State private var showingFontRestartNotice = false
    @State private var isRunningCPU = false
    @State private var isRunningGPU = false
    @State private var isRunningMemory = false
    @State private var memoryResult: String?
    @State private var previewRecommendation: String?
    @State private var cpuResult: String?
    @State private var gpuResult: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FlowSpacing.medium) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Settings").font(.system(size: 22, weight: .bold)).foregroundStyle(FlowTheme.primaryText)
                    Text("Make FLOW work the way you do. Configure your workspace, editor and app.")
                        .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                }

                section("PROJECT DEFAULTS", "Default format, resolution, frame rate and canvas background.") {
                    settingRow("Aspect Ratio", detail: "Default composition shape") {
                        Picker("Aspect Ratio", selection: $aspect) {
                            ForEach(["16:9", "9:16", "4:5", "1:1", "4:3", "Custom"], id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().tint(FlowTheme.accent)
                    }
                    divider
                    settingRow("Resolution", detail: "Maximum default output size") {
                        Picker("Resolution", selection: $resolution) {
                            ForEach(["480p", "720p", "1080p", "1440p", "4K"], id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().tint(FlowTheme.accent)
                    }
                    divider
                    settingRow("Frame Rate", detail: "Default composition frame rate") {
                        Picker("Frame Rate", selection: $frameRate) {
                            ForEach([24, 25, 30, 48, 50, 60, 90, 120], id: \.self) { Text("\($0) FPS").tag($0) }
                        }.labelsHidden().tint(FlowTheme.accent)
                    }
                    divider
                    VStack(alignment: .leading, spacing: 12) {
                        settingRow("Background", detail: "Default composition background") {
                            Menu {
                                ForEach(FlowColorPreset.all) { preset in
                                    Button { background = preset.hex } label: {
                                        Label(preset.name, systemImage: background.uppercased() == preset.hex ? "checkmark.circle.fill" : "circle.fill")
                                    }
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Circle().fill(Color(hex: background)).frame(width: 23, height: 23)
                                        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                                    Text(FlowColorPreset.name(for: background))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(FlowTheme.primaryText)
                                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(FlowTheme.secondaryText)
                                }
                            }
                        }
                        FlowColorPicker(title: "Custom background", hex: $background)
                    }
                }

                section("EXPORT", "Choose where completed renders are saved.") {
                    Toggle(isOn: $autoSaveRendersToPhotos) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Automatically save renders to Photos")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Save each successful render to your Photos library. You can still save manually from the render or queue panel.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
                    .tint(FlowTheme.accent)
                }

                section("APPEARANCE", "Choose a preset theme or define your own interface palette.") {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(["Flow Default", "White Theme", "Dark Theme (OLED)", "Eye Protection", "Custom"], id: \.self) { option in
                            Button { theme = option } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(themeSwatch(option))
                                        .frame(width: 42, height: 32)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FlowTheme.separator, lineWidth: 1))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option).font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                                        Text(themeDescription(option)).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                                    }
                                    Spacer()
                                    if theme == option { Image(systemName: "checkmark.circle.fill").foregroundStyle(FlowTheme.accent) }
                                }
                                .padding(9)
                                .background(theme == option ? FlowTheme.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 11))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if theme == "Custom" {
                            FlowColorPicker(title: "Background", hex: $customThemeBackground)
                            FlowColorPicker(title: "Panel", hex: $customThemeSurface)
                            FlowColorPicker(title: "Raised controls", hex: $customThemeElevated)
                            FlowColorPicker(title: "Accent", hex: $customThemeAccent)
                        }
                    }
                }

                section("APP CUSTOMIZATION", "Typography, accent colours, density, motion and interaction preferences.") {
                    settingRow("Interface Font", detail: "Choose an installed iOS font family") {
                        Picker("Interface Font", selection: $pendingFontFamily) {
                            Text("System").tag("System")
                            ForEach(UIFont.familyNames.sorted(), id: \.self) { family in
                                Text(family).tag(UIFont.fontNames(forFamilyName: family).first ?? family)
                            }
                            ForEach(fontLibrary.fonts) { font in
                                Text(font.familyName).tag(font.postScriptName)
                            }
                        }
                        .labelsHidden()
                        .tint(FlowTheme.accent)
                        .frame(maxWidth: 170)
                    }
                    Text("Font changes are applied the next time Flow starts. Technical labels retain their monospaced typeface.")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                    Button { showingFontImporter = true } label: {
                        actionRow("Import Font", detail: "Install a .ttf, .otf or .ttc font from Files", symbol: "textformat")
                    }
                    .buttonStyle(.plain)
                    divider
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Text Size").font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                            Spacer()
                            Text("\(Int(interfaceFontScale * 100))%")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(FlowTheme.accent)
                        }
                        Slider(value: $interfaceFontScale, in: 0.85...1.25, step: 0.05)
                            .tint(FlowTheme.accent)
                        HStack {
                            Text("Smaller").font(.system(size: 9)).foregroundStyle(FlowTheme.subtleText)
                            Spacer()
                            Text("Larger").font(.system(size: 9)).foregroundStyle(FlowTheme.subtleText)
                        }
                        Text("Aa  Flow Editor").font(FlowTheme.interfaceFont(size: 18, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                            .padding(.vertical, 5)
                    }
                    divider
                    settingRow("Interface Density", detail: "Adjust spacing in shared interface components") {
                        Picker("Interface Density", selection: $interfaceDensity) {
                            Text("Default").tag("Default")
                            Text("Compact").tag("Compact")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }
                    divider
                    settingRow("Accent Preset", detail: "Change the app-wide highlight colour") {
                        Picker("Accent Preset", selection: $customizationAccent) {
                            Text("Flow Pink").tag("#FF5A79")
                            Text("Violet").tag("#A78BFA")
                            Text("Blue").tag("#5B9CFF")
                            Text("Orange").tag("#FF9B54")
                            Text("Mint").tag("#56D6B0")
                        }
                        .labelsHidden()
                        .tint(FlowTheme.accent)
                        .frame(maxWidth: 135)
                    }
                    FlowColorPicker(title: "Custom accent colour", hex: $customizationAccent)
                    divider
                    Toggle(isOn: $reduceMotion) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Reduce Interface Motion").font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                            Text("Reduce decorative transitions and continuous interface animations.")
                                .font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
                    .tint(FlowTheme.accent)
                    divider
                    Toggle(isOn: $interfaceHaptics) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Interface Haptics").font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                            Text("Allow supported controls to provide tactile feedback.")
                                .font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
                    .tint(FlowTheme.accent)
                    divider
                    Button(role: .destructive) {
                        interfaceFontFamily = "System"
                        interfaceFontScale = 1.0
                        interfaceDensity = "Comfortable"
                        customizationAccent = "#3185FF"
                        reduceMotion = false
                        interfaceHaptics = true
                    } label: {
                        actionRow("Reset App Customization", detail: "Restore default font, size, spacing and accent", symbol: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                }

                section("EDITOR", "Timeline behavior, language and editing feedback.") {
                    Toggle(isOn: $showAllLayersWhenSelected) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Show All Layers")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Keep every layer visible and highlight the active layer. Turn this off to focus the timeline on the active layer only.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Show all timeline layers when a layer is selected")
                    divider
                    Toggle(isOn: $trackpadSnappingEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Trackpad Snapping")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Snap Move trackpad values to five-pixel increments. Anchor editing always remains free of snapping.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Trackpad snapping")
                    divider
                    settingRow("Interface Language", detail: "English is the currently supported interface language.") {
                        Text("English")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    divider
                    Toggle(isOn: $taskFeedbackEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Task Sounds & Haptics")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Play a short confirmation or error tone and haptic when important tasks finish.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Task sounds and haptics")
                }


                section("PLAYBACK & PERFORMANCE", "Preview caching, memory usage and device performance.") {
                    Toggle(isOn: $cacheFramesWhenIdle) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cache Frames When Idle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Build a bounded sequential look-ahead while playing, fill the timeline while idle, and retain reusable frames until budget pressure or an explicit edit invalidation.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Cache frames when idle")
                    divider
                    Toggle(isOn: $diskCacheEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Persistent Disk Cache")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Keep rendered composition frames on device storage so they can be restored after closing and reopening a project. Live playback still prioritizes RAM frames.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Persistent disk cache")
                    divider
                    Toggle(isOn: $previewDebugHUDEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Preview Diagnostics HUD")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Show cache hits, memory occupancy, decoder sessions, producer lead and GPU wait timings over the editor preview.")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(FlowTheme.accent)
                    .accessibilityLabel("Preview diagnostics HUD")
                    divider
                    settingRow("Memory Pressure", detail: "Proactive iOS memory-pressure monitoring") {
                        Text(memoryMonitor.pressureLevel.rawValue.capitalized)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(memoryMonitor.pressureLevel == .normal ? FlowTheme.accent : FlowTheme.primaryText)
                    }
                    divider
                    settingRow("OS-Reported Available Memory", detail: "Live headroom reported by the operating system") {
                        Text(memoryMonitor.availableMemoryBytes.map { formattedSize(Int64($0)) } ?? "Unavailable")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(FlowTheme.primaryText)
                    }
                    divider
                    settingRow("Preview Frame Cache", detail: "In-memory composition frames") {
                        Text(formattedSize(Int64(memoryMonitor.cacheUsage.previewFrameBytes)))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(FlowTheme.primaryText)
                    }
                    divider
                    settingRow("Decoded Frame Cache", detail: "Decoded source and preview pixel buffers, including the sequential decoder ring") {
                        Text(formattedSize(Int64(memoryMonitor.cacheUsage.decodedFrameBytes)))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(FlowTheme.primaryText)
                    }
                    divider
                    settingRow("Tracked Metal Texture Pool", detail: "Engine-reported reusable GPU texture allocations") {
                        Text(formattedSize(Int64(memoryMonitor.cacheUsage.metalTextureBytes)))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(FlowTheme.primaryText)
                    }
                    divider
                    settingRow("Tracked Engine Cache", detail: "Sum of registered preview, decoded source, decoded-frame and Metal cache usage") {
                        Text(formattedSize(Int64(memoryMonitor.cacheUsage.totalBytes)))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(FlowTheme.accent)
                    }
                }

                section("STORAGE & CACHE", "Manage project storage and disposable preview resources.") {
                    settingRow("Project Storage", detail: "Manifests and imported media") {
                        Text(formattedSize(store.storageSize()))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.accent)
                    }
                    divider
                    Button { showingPurgePreviewCache = true } label: {
                        actionRow("Purge Preview Cache", detail: "Release editor RAM and GPU preview resources", symbol: "memorychip")
                    }
                    .confirmationDialog("Purge preview cache?", isPresented: $showingPurgePreviewCache, titleVisibility: .visible) {
                        Button("Purge Preview Cache", role: .destructive) {
                            memoryMonitor.purgePreviewCaches()
                            memoryMonitor.refreshMetrics()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Active preview, decoded-frame and pooled Metal resources are released. Projects and imported media are preserved.")
                    }
                    divider
                    Button { showingPurgeAllCaches = true } label: {
                        actionRow("Purge All Caches", detail: "Release RAM and remove disposable disk caches", symbol: "trash")
                    }
                    .confirmationDialog("Purge all caches?", isPresented: $showingPurgeAllCaches, titleVisibility: .visible) {
                        Button("Purge All Caches", role: .destructive) {
                            Task {
                                await memoryMonitor.purgeAllCaches()
                                store.clearCache()
                                memoryMonitor.refreshMetrics()
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("All registered preview caches and disposable disk caches are removed. Projects and imported media are preserved.")
                    }
                }

                section("DIAGNOSTICS", "Run local CPU, GPU and memory checks.") {
                    diagnosticRow("Run CPU Test", detail: "Measure a local processor workload", symbol: "cpu",
                                  running: isRunningCPU, result: cpuResult) { runCPUTest() }
                    divider
                    diagnosticRow("Run GPU Test", detail: "Render the radial-blur workload through Metal", symbol: "square.3.layers.3d",
                                  running: isRunningGPU, result: gpuResult) { runGPUTest() }
                    divider
                    diagnosticRow("Run Memory Pressure Test", detail: "Check bounded allocation and memory headroom", symbol: "memorychip",
                                  running: isRunningMemory, result: memoryResult) { runMemoryTest() }
                    if let previewRecommendation {
                        HStack(spacing: 9) {
                            Image(systemName: "sparkles").foregroundStyle(FlowTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Recommended Preview Quality").font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                                Text(previewRecommendation).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                            }
                        }
                        .padding(11).background(FlowTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                    }
                    Text("Benchmarks execute local editor CPU and Metal render workloads. Memory testing is opt-in and bounded; results are device measurements, not certified hardware scores.")
                        .font(.system(size: 10)).foregroundStyle(FlowTheme.subtleText)
                }

                section("ABOUT & SUPPORT", "Version information, release notes and assistance.") {
                    settingRow("Version", detail: "Flow Editor") {
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.accent)
                    }
                    divider
                    NavigationLink { PatchNotesView() } label: {
                        actionRow("Patch Notes", detail: "Recent changes and release notes", symbol: "doc.text")
                    }
                    divider
                    NavigationLink { DeviceInformationView() } label: {
                        actionRow("Device Information", detail: "Hardware, operating system and runtime details", symbol: "iphone")
                    }
                    divider
                    settingRow("License", detail: "Proprietary software · All rights reserved") {
                        Text("CLOSED SOURCE").font(.system(size: 9, weight: .bold)).tracking(0.7).foregroundStyle(FlowTheme.accent)
                    }
                    divider
                    Button { showingSupport = true } label: {
                        actionRow("Help & Support", detail: "Guides, troubleshooting and ways to support development", symbol: "questionmark.circle")
                    }
                }

                Text("FLOW EDITOR  ·  BUILT FOR CREATORS")
                    .font(.system(size: 9, weight: .semibold)).tracking(1.3)
                    .foregroundStyle(FlowTheme.subtleText).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 18).padding(.top, 25).padding(.bottom, 30)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
        .task {
            fontLibrary.reload()
            if pendingFontFamily.isEmpty { pendingFontFamily = interfaceFontFamily }
            if interfaceDensity == "Comfortable" { interfaceDensity = "Default" }
            memoryMonitor.refreshMemoryAvailability()
            while !Task.isCancelled {
                memoryMonitor.refreshMemoryAvailability()
                memoryMonitor.refreshMetrics()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .sheet(isPresented: $showingSupport) {
            NavigationStack {
                HelpSupportView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { showingSupport = false }.foregroundStyle(FlowTheme.accent)
                        }
                    }
            }
        }
        .fileImporter(isPresented: $showingFontImporter, allowedContentTypes: [.font], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let installed = try fontLibrary.install(from: url)
                    pendingFontFamily = installed.postScriptName
                    showingFontRestartNotice = true
                    AppFeedbackCenter.shared.presentSuccess("Font imported", "\(installed.familyName) is ready to apply after restarting Flow.")
                } catch {
                    AppFeedbackCenter.shared.presentError("Font import failed", error.localizedDescription)
                }
            case .failure(let error):
                AppFeedbackCenter.shared.presentError("Font import failed", error.localizedDescription)
            }
        }
        .onChange(of: pendingFontFamily) { selectedFont in
            if !selectedFont.isEmpty && selectedFont != interfaceFontFamily {
                showingFontRestartNotice = true
            }
        }
        .alert("Restart Flow to apply font", isPresented: $showingFontRestartNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your font selection is saved. Close and reopen Flow to apply it throughout the interface.")
        }
    }

    private func themeSwatch(_ option: String) -> Color {
        switch option {
        case "White Theme": return Color(hex: "#F3F5F4")
        case "Dark Theme (OLED)": return .black
        case "Eye Protection": return Color(hex: "#DCE6D2")
        case "Custom": return Color(hex: customThemeBackground)
        default: return Color(hex: "#080D16")
        }
    }

    private func themeDescription(_ option: String) -> String {
        switch option {
        case "White Theme": return "Bright surfaces with dark interface text"
        case "Dark Theme (OLED)": return "True black surfaces for OLED displays"
        case "Eye Protection": return "Soft green-tinted low-glare surfaces"
        case "Custom": return "Choose your own interface colours"
        default: return "Flow's dark interface with accents drawn from the Flow icon"
        }
    }

    private var divider: some View { Rectangle().fill(FlowTheme.separator).frame(height: 1) }

    private func section<Content: View>(_ title: String, _ subtitle: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { expandedSettingsSections.contains(title) },
                set: { isExpanded in
                    if isExpanded { expandedSettingsSections.insert(title) }
                    else { expandedSettingsSections.remove(title) }
                }
            )
        ) {
            VStack(alignment: .leading, spacing: FlowSpacing.small, content: content)
                .padding(.top, 10)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 10, weight: .bold)).tracking(1.25).foregroundStyle(FlowTheme.accent)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .tint(FlowTheme.accent)
        .padding(FlowSpacing.medium)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func settingRow<Trailing: View>(_ title: String, detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: FlowSpacing.small) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                Text(detail).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer(minLength: 8)
            trailing()
        }
    }

    private func actionRow(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(FlowTheme.accent)
                .frame(width: 28, height: 28).background(FlowTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                Text(detail).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(FlowTheme.subtleText)
        }
        .contentShape(Rectangle()).padding(.vertical, 2)
    }

    private func diagnosticRow(_ title: String, detail: String, symbol: String, running: Bool, result: String?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                HStack(spacing: 11) {
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(FlowTheme.accent)
                        .frame(width: 32, height: 32).background(FlowTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(running ? "Testing…" : title).font(.system(size: 13, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                        Text(detail).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                    if running { ProgressView().tint(FlowTheme.accent) }
                    else { Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(FlowTheme.accent) }
                }
            }
            .buttonStyle(.plain).disabled(running || isRunningCPU || isRunningGPU || isRunningMemory)
            if let result { Text(result).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText) }
        }
    }

    private func formattedSize(_ bytes: Int64) -> String {
        if bytes < 1_048_576 { return "\(bytes / 1_024) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }

    private func runCPUTest() {
        isRunningCPU = true
        cpuResult = nil
        Task.detached(priority: .userInitiated) {
            let result = RenderingDiagnostics.measure(backend: .cpu)
            await MainActor.run {
                cpuResult = result
                isRunningCPU = false
            }
        }
    }

    private func runGPUTest() {
        isRunningGPU = true
        gpuResult = nil
        Task.detached(priority: .userInitiated) {
            let result = RenderingDiagnostics.measure(backend: .gpu)
            await MainActor.run {
                gpuResult = result
                isRunningGPU = false
            }
        }
    }

    private func runMemoryTest() {
        isRunningMemory = true
        memoryResult = nil
        Task.detached(priority: .userInitiated) {
            let report = RenderingDiagnostics.memoryPressureTest()
            await MainActor.run {
                memoryResult = report.summary
                previewRecommendation = report.recommendation
                isRunningMemory = false
            }
        }
    }

}

private struct DeviceInformationView: View {
    @State private var didCopy = false
    private let device = UIDevice.current
    private let gpu = MTLCreateSystemDefaultDevice()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 12) {
                        Image(systemName: "iphone.gen3")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(FlowTheme.accent)
                            .frame(width: 56, height: 56)
                            .background(FlowTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.name.isEmpty ? device.model : device.name)
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("DEVICE INFORMATION")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.4)
                                .foregroundStyle(FlowTheme.accent)
                        }
                        Spacer()
                    }
                    Text("Hardware and system details for troubleshooting and compatibility checks.")
                        .font(.system(size: 11))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                .padding(17)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlowTheme.separator, lineWidth: 1))

                infoSection("DEVICE") {
                    infoRow("Device", device.model)
                    infoRow("Model", hardwareIdentifier)
                    infoRow("OS", "iOS \(device.systemVersion)")
                }
                infoSection("HARDWARE") {
                    infoRow("Processor", "Apple Silicon · \(ProcessInfo.processInfo.processorCount) cores")
                    infoRow("Architecture", "ARM64")
                    infoRow("RAM", ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
                    infoRow("Storage", storageSummary)
                    infoRow("Thermals", thermalState)
                    infoRow("GPU", gpu?.name ?? "Metal unavailable")
                    infoRow("Hardware Acceleration", gpu == nil ? "Metal unavailable" : "Metal compute available")
                    infoRow("Display", screenDescription)
                }
                infoSection("APPLICATION") {
                    infoRow("App", "Flow Editor")
                    infoRow("Version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown")
                    infoRow("Build", Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown")
                    infoRow("Bundle ID", Bundle.main.bundleIdentifier ?? "Unknown")
                }

                Button(action: copyInformation) {
                    Label(didCopy ? "Copied Device Information" : "Copy Device Information",
                          systemImage: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)

                Text("This information is read locally and copied only when you choose to use the copy action. Flow does not upload diagnostics automatically.")
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            .padding(18)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
        .navigationTitle("Device Information")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var hardwareIdentifier: String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "Unavailable" }
        var value = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &value, &size, nil, 0)
        return String(cString: value)
    }

    private var storageSummary: String {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let total = (attributes?[.systemSize] as? NSNumber)?.int64Value
        let free = (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
        guard let total, let free else { return "Unavailable" }
        return "\(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)) total · \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) available"
    }

    private var screenDescription: String {
        let screen = UIScreen.main
        return String(format: "%.0f × %.0f @ %.1fx", screen.bounds.width * screen.scale, screen.bounds.height * screen.scale, screen.scale)
    }

    private var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    private var diagnosticReport: String {
        """
        Flow Editor Device Report
        Device: \(device.model)
        Model: \(hardwareIdentifier)
        OS: iOS \(device.systemVersion)
        Processor: Apple Silicon · \(ProcessInfo.processInfo.processorCount) cores
        Architecture: ARM64
        RAM: \(ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
        Storage: \(storageSummary)
        Thermals: \(thermalState)
        GPU: \(gpu?.name ?? "Metal unavailable")
        Hardware Acceleration: \(gpu == nil ? "Metal unavailable" : "Metal compute available")
        Display: \(screenDescription)
        App: Flow Editor
        Version: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown")
        Build: \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown")
        Bundle ID: \(Bundle.main.bundleIdentifier ?? "Unknown")
        """
    }

    private func copyInformation() {
        UIPasteboard.general.string = diagnosticReport
        didCopy = true
    }

    private func infoSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(FlowTheme.accent)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 14)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(FlowTheme.separator, lineWidth: 1))
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).foregroundStyle(FlowTheme.secondaryText)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(FlowTheme.primaryText)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.system(size: 11))
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { Rectangle().fill(FlowTheme.separator).frame(height: 1) }
    }
}

private struct HelpSupportView: View {
    @Environment(\.openURL) private var openURL
    @State private var selectedTab: SupportTab = .help
    @State private var bugTitle = ""
    @State private var bugDetails = ""

    var body: some View {
        VStack(spacing: 0) {
            Picker("Support", selection: $selectedTab) {
                ForEach(SupportTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case .help:
                        guideCard("Create a composition", "Open the + button, choose your aspect ratio, resolution and frame rate, then create your composition.", "plus.rectangle")
                        guideCard("Import media", "Open a project, choose Media from the editing dock and select photos or videos from your library.", "photo.on.rectangle")
                        guideCard("Build your edit", "Add layers, arrange clips on the timeline, select a layer to reveal its editing controls, and use keyframes to animate supported properties.", "timeline.selection")
                        guideCard("Export your video", "Open Export, choose the available output settings, then wait for the render to finish.", "square.and.arrow.up")
                        guideCard("Move projects between devices", "In Projects, open a project's actions and choose Export as Project File. Import the .flowproj file on the other device.", "doc.zipper")
                        Text("If a control is unavailable, its required editing or rendering capability may not be supported yet.")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowTheme.subtleText)
                    case .bug:
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Report a problem")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Describe what happened and how to reproduce it. Flow prepares an email with your device model, iOS version and app build details.")
                                .font(.system(size: 11))
                                .foregroundStyle(FlowTheme.secondaryText)
                            TextField("Short issue title", text: $bugTitle)
                                .font(.system(size: 12))
                                .padding(11)
                                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
                            TextEditor(text: $bugDetails)
                                .font(.system(size: 11))
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 140)
                                .padding(7)
                                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(alignment: .topLeading) {
                                    if bugDetails.isEmpty {
                                        Text("What did you do? What did you expect? What happened instead?")
                                            .font(.system(size: 11))
                                            .foregroundStyle(FlowTheme.subtleText)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 15)
                                            .allowsHitTesting(false)
                                    }
                                }
                            Button(action: sendBugReport) {
                                Label("Prepare Bug Report Email", systemImage: "envelope")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 9))
                            }
                            .buttonStyle(.plain)
                            .disabled(bugTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      bugDetails.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(14)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 1))
                    case .donate:
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "heart")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(FlowTheme.accent)
                            Text("Support Flow")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Flow Editor is independently developed. Official donation options will appear here once a verified support channel is available.")
                                .font(.system(size: 12))
                                .foregroundStyle(FlowTheme.secondaryText)
                            Text("DONATION LINK COMING SOON")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(FlowTheme.accent)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(FlowTheme.accent.opacity(0.1), in: Capsule())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(FlowTheme.background)
        .navigationTitle("Help & Support")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideCard(_ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FlowTheme.accent)
                .frame(width: 34, height: 34)
                .background(FlowTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(FlowTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func sendBugReport() {
        let device = UIDevice.current
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown"
        var hardwareSize = 0
        sysctlbyname("hw.machine", nil, &hardwareSize, nil, 0)
        var hardwareName = [CChar](repeating: 0, count: max(hardwareSize, 1))
        if hardwareSize > 0 {
            sysctlbyname("hw.machine", &hardwareName, &hardwareSize, nil, 0)
        }
        let modelIdentifier = hardwareSize > 0 ? String(cString: hardwareName) : "Unknown"
        let memory = ByteCountFormatter.string(
            fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory),
            countStyle: .memory
        )
        let gpu = MTLCreateSystemDefaultDevice()?.name ?? "Unavailable"
        let report = """
        Problem:
        \(bugDetails)

        Device information:
        Device: \(device.model)
        Model identifier: \(modelIdentifier)
        iOS: \(device.systemVersion)
        Processor cores: \(ProcessInfo.processInfo.processorCount)
        Memory: \(memory)
        GPU: \(gpu)
        App version: \(version)
        Build: \(build)
        """
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "officialtoxxictech@gmail.com"
        components.queryItems = [
            URLQueryItem(name: "subject", value: "[FLOW Bug] \(bugTitle)"),
            URLQueryItem(name: "body", value: report)
        ]
        guard let url = components.url else {
            AppFeedbackCenter.shared.presentError("Unable to prepare email", "Please try again.")
            return
        }
        openURL(url)
    }
}

private struct PatchNoteChange: Decodable, Identifiable {
    let text: String
    let status: String
    var id: String { "\(status)-\(text)" }
}

private struct PatchNoteRelease: Decodable, Identifiable {
    let version: String
    let date: String
    let title: String
    let changes: [PatchNoteChange]
    var id: String { version }
}

private struct PatchNotesDocument: Decodable {
    let releases: [PatchNoteRelease]
}

private struct PatchNotesView: View {
    @State private var releases: [PatchNoteRelease] = []
    @State private var loadingError: String?
    @State private var expandedReleases: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("What’s new")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(FlowTheme.primaryText)
                    Text("New features, fixes and improvements.")
                        .font(.system(size: 11))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                if let loadingError {
                    Text(loadingError).font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
                } else {
                    ForEach(releases) { release in
                        DisclosureGroup(isExpanded: Binding(
                            get: { expandedReleases.contains(release.id) },
                            set: { expanded in
                                if expanded { expandedReleases.insert(release.id) }
                                else { expandedReleases.remove(release.id) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(release.changes) { change in
                                    HStack(alignment: .top, spacing: 9) {
                                        Text(change.status.uppercased())
                                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                                            .foregroundStyle(statusColor(change.status))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 5)
                                            .background(statusColor(change.status).opacity(0.12), in: Capsule())
                                        Text(change.text)
                                            .font(.system(size: 11))
                                            .foregroundStyle(FlowTheme.secondaryText)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            .padding(.top, 10)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(release.version)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(FlowTheme.accent)
                                    Spacer()
                                    Text(release.date.uppercased())
                                        .font(.system(size: 8, weight: .semibold))
                                        .tracking(0.8)
                                        .foregroundStyle(FlowTheme.subtleText)
                                }
                                Text(release.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .tint(FlowTheme.accent)
                        .padding(13)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, lineWidth: 0.8))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
        .navigationTitle("Patch Notes")
        .navigationBarTitleDisplayMode(.inline)
        .task { loadReleases() }
    }

    private func statusColor(_ status: String) -> Color {
        switch status.lowercased() {
        case "new": return FlowTheme.accent
        case "fixed": return .green
        case "removed": return .red
        case "improved": return .blue
        default: return .orange
        }
    }

    private func loadReleases() {
        guard let url = Bundle.main.url(forResource: "PatchNotes", withExtension: "json") else {
            loadingError = "Release notes are not available in this build."
            return
        }
        do {
            let data = try Data(contentsOf: url)
            releases = try JSONDecoder().decode(PatchNotesDocument.self, from: data).releases
        } catch {
            loadingError = "Release notes could not be loaded."
        }
    }
}
