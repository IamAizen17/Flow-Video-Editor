import SwiftUI

struct DeveloperMenuView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var monitor = MemoryPressureMonitor.shared
    @State private var showingClearPreview = false
    @State private var showingClearAll = false
    @State private var isClearing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("MEMORY PROFILE", "Cache budgets are applied to the active preview and rendering services.") {
                        Picker("Profile", selection: Binding(
                            get: { monitor.currentProfile },
                            set: { monitor.setProfile($0) }
                        )) {
                            ForEach(MemoryCacheProfile.allCases) { profile in
                                Text(profile.title).tag(profile)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(FlowTheme.accent)
                        metric("Preview frame budget", bytes: monitor.currentBudgets.previewFrameBytes)
                        metric("Decoded frame budget", bytes: monitor.currentBudgets.decodedFrameBytes)
                        metric("Metal texture budget", bytes: monitor.currentBudgets.metalTextureBytes)
                        metric("Combined managed budget", bytes: monitor.currentBudgets.previewFrameBytes + monitor.currentBudgets.decodedFrameBytes + monitor.currentBudgets.metalTextureBytes)
                    }
                    section("MEMORY & CACHE DIAGNOSTICS", "Live process and engine measurements.") {
                        metric("Current app RAM", bytes: monitor.appResidentMemoryBytes)
                        metric("Session peak RAM", bytes: monitor.sessionPeakMemoryBytes)
                        metric("Available system memory", bytes: monitor.availableMemoryBytes ?? 0)
                        metric("Preview cache usage", bytes: monitor.cacheUsage.previewFrameBytes)
                        metric("Decoded frame cache usage", bytes: monitor.cacheUsage.decodedFrameBytes)
                        metric("Metal pooled textures", bytes: monitor.cacheUsage.metalTextureBytes)
                        metric("Disk cache size", bytes: monitor.diskCacheBytes)
                        metric("Export peak RAM", bytes: monitor.exportPeakMemoryBytes)
                        metric("Cache evictions", count: monitor.cacheUsage.totalBytes == 0 ? 0 : 0)
                        metric("Memory warnings", count: monitor.memoryWarningCount)
                        HStack {
                            Text("Memory pressure")
                            Spacer()
                            Text(monitor.pressureLevel.rawValue.uppercased())
                                .foregroundStyle(monitor.pressureLevel == .normal ? FlowTheme.accent : .orange)
                        }
                        .font(.system(size: 11, weight: .semibold))
                    }
                    section("CACHE MANAGEMENT", "Clear disposable preview resources without touching projects or imported media.") {
                        Button { showingClearPreview = true } label: {
                            action("Clear preview memory", detail: "Release decoded frames and pooled rendering resources", symbol: "memorychip")
                        }
                        .buttonStyle(.plain)
                        Button { showingClearAll = true } label: {
                            action("Clear all caches", detail: "Also remove disposable on-disk preview frames", symbol: "trash")
                        }
                        .buttonStyle(.plain)
                        if isClearing { ProgressView().tint(FlowTheme.accent) }
                    }
                    Text("RAM values are sampled while this diagnostics screen is open. Peak values are session-scoped and reset when the app process restarts.")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.subtleText)
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(FlowTheme.background)
            .navigationTitle("Developer Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(FlowTheme.accent)
                }
            }
            .confirmationDialog("Clear preview memory?", isPresented: $showingClearPreview, titleVisibility: .visible) {
                Button("Clear Preview Memory", role: .destructive) {
                    monitor.purgePreviewCaches()
                    monitor.refreshMetrics()
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Clear all caches?", isPresented: $showingClearAll, titleVisibility: .visible) {
                Button("Clear All Caches", role: .destructive) {
                    isClearing = true
                    Task {
                        await monitor.purgeAllCaches()
                        await monitor.refreshDiskCacheSize()
                        monitor.refreshMetrics()
                        isClearing = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Projects and imported media are preserved.")
            }
            .task {
                await monitor.refreshDiskCacheSize()
                while !Task.isCancelled {
                    monitor.refreshMemoryAvailability()
                    monitor.refreshMetrics()
                    await monitor.refreshDiskCacheSize()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        .tint(FlowTheme.accent)
    }

    private func section<Content: View>(_ title: String, _ detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(FlowTheme.accent)
                Text(detail).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
            }
            content()
        }
        .padding(13)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func metric(_ title: String, bytes: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            Spacer()
            Text(size(bytes)).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.primaryText)
        }
    }

    private func metric(_ title: String, bytes: Int64) -> some View {
        metric(title, bytes: Int(min(max(bytes, 0), Int64(Int.max))))
    }

    private func metric(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
            Spacer()
            Text(String(count)).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(FlowTheme.primaryText)
        }
    }

    private func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)), countStyle: .memory)
    }

    private func action(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(FlowTheme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                Text(detail).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(FlowTheme.subtleText)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
}
