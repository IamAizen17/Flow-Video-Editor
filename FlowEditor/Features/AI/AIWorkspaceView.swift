import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum FlowAITool: String, CaseIterable, Identifiable {
    case personCutout, foregroundCutout, personVideoCutout, imageAnalysis, textRecognition, objectClassification
    case faceAnalysis, bodyPose, bodyPose3D, handPose, animalPose, barcodeDetection, shapeDetection, videoAnalysis, objectTracking

    var id: String { rawValue }
    var title: String {
        switch self {
        case .personCutout: return "Person Cutout"
        case .foregroundCutout: return "Object Cutout"
        case .personVideoCutout: return "Video Person Cutout"
        case .imageAnalysis: return "Image Intelligence"
        case .textRecognition: return "Text Recognition"
        case .objectClassification: return "Scene Recognition"
        case .faceAnalysis: return "Face Analysis"
        case .bodyPose: return "Body Pose"
        case .bodyPose3D: return "3D Body Pose"
        case .animalPose: return "Animal Pose"
        case .handPose: return "Hand Pose"
        case .barcodeDetection: return "Barcode Scanner"
        case .shapeDetection: return "Shape Detection"
        case .videoAnalysis: return "Video Analysis"
        case .objectTracking: return "Object Tracking"
        }
    }
    var detail: String {
        switch self {
        case .personCutout: return "Create a transparent cutout of people in a photo."
        case .foregroundCutout: return "Separate noticeable foreground objects from the background."
        case .personVideoCutout: return "Remove the background from video and export a transparent HEVC movie."
        case .imageAnalysis: return "Run a broad visual analysis of an image."
        case .textRecognition: return "Extract readable text and its location from an image."
        case .objectClassification: return "Identify visual categories and likely subjects."
        case .faceAnalysis: return "Detect faces and facial feature landmarks."
        case .bodyPose: return "Detect human body joints and normalized pose points."
        case .bodyPose3D: return "Estimate human joint positions in 3D camera-relative space."
        case .animalPose: return "Detect animal body joints and pose landmarks."
        case .handPose: return "Detect hand joints and finger landmarks."
        case .barcodeDetection: return "Read QR codes and supported barcode formats."
        case .shapeDetection: return "Find rectangles, contours and horizon alignment."
        case .videoAnalysis: return "Sample a video and analyse selected frames."
        case .objectTracking: return "Track a selected region through a video."
        }
    }
    var symbol: String {
        switch self {
        case .personCutout: return "person.crop.rectangle"
        case .foregroundCutout: return "cube.transparent"
        case .personVideoCutout: return "person.crop.rectangle.stack"
        case .imageAnalysis: return "sparkle.magnifyingglass"
        case .textRecognition: return "text.viewfinder"
        case .objectClassification: return "viewfinder"
        case .faceAnalysis: return "face.smiling"
        case .bodyPose: return "figure.stand"
        case .bodyPose3D: return "figure.3"
        case .animalPose: return "pawprint"
        case .handPose: return "hand.raised"
        case .barcodeDetection: return "barcode.viewfinder"
        case .shapeDetection: return "scribble.variable"
        case .videoAnalysis: return "film"
        case .objectTracking: return "scope"
        }
    }
    var isVideoTool: Bool { self == .videoAnalysis || self == .objectTracking || self == .personVideoCutout }
    var isImageOutput: Bool { self == .personCutout || self == .foregroundCutout }
}

private enum FlowAICategory: String, CaseIterable, Identifiable {
    case cutout = "Cutout & Segmentation"
    case motion = "Motion & Tracking"
    case recognition = "Recognition"
    case pose = "Pose & Movement"
    case intelligence = "Image Intelligence"
    var id: String { rawValue }
    var detail: String {
        switch self {
        case .cutout: return "Isolate people and foreground objects."
        case .motion: return "Analyse video frames and track moving subjects."
        case .recognition: return "Read text, faces, barcodes and visual categories."
        case .pose: return "Extract human body and hand landmarks."
        case .intelligence: return "Inspect composition, shape, saliency and image quality."
        }
    }
    var symbol: String {
        switch self {
        case .cutout: return "person.crop.rectangle"
        case .motion: return "point.topleft.down.to.point.bottomright.curvepath"
        case .recognition: return "viewfinder"
        case .pose: return "figure.walk"
        case .intelligence: return "sparkle.magnifyingglass"
        }
    }
    var tools: [FlowAITool] {
        switch self {
        case .cutout: return [.personCutout, .foregroundCutout, .personVideoCutout]
        case .motion: return [.objectTracking, .videoAnalysis]
        case .recognition: return [.textRecognition, .objectClassification, .faceAnalysis, .barcodeDetection]
        case .pose: return [.bodyPose, .bodyPose3D, .handPose, .animalPose]
        case .intelligence: return [.imageAnalysis, .shapeDetection]
        }
    }
}

private enum FlowAISheet: Identifiable {
    case tool(FlowAITool, FlowAIActivityRecord? = nil)
    case category(FlowAICategory)
    case advanced(FlowAIActivityRecord? = nil)
    var id: String {
        switch self {
        case .tool(let tool, let record): return "tool-\(tool.id)-\(record?.id.uuidString ?? "new")"
        case .category(let category): return "category-\(category.id)"
        case .advanced(let record): return "advanced-vision-\(record?.id.uuidString ?? "new")"
        }
    }
}

struct AIWorkspaceView: View {
    @State private var activeSheet: FlowAISheet?
    @State private var activity: [FlowAIActivityRecord] = []
    @State private var historyError: String?

    private let historyStore = FlowAIHistoryStore()

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 21) {
                introduction
                featuredTool
                quickTools
                advancedToolsCard
                categoryLibrary
                activitySection
                privacyNote
            }
            .padding(.horizontal, 15)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(FlowTheme.background)
        .sheet(item: $activeSheet) { destination in
            switch destination {
            case .tool(let tool, let record):
                FlowAIToolWorkspace(tool: tool, retryRecord: record) {
                    Task { await reloadHistory() }
                }
                .presentationDetents([.large])
            case .category(let category):
                FlowAICategorySheet(category: category) { tool in
                    activeSheet = .tool(tool)
                }
                .presentationDetents([.medium, .large])
            case .advanced(let record):
                FlowAIAdvancedWorkspaceView(retryRecord: record) {
                    Task { await reloadHistory() }
                }
                .presentationDetents([.large])
            }
        }
        .presentationDragIndicator(.visible)
        .task { await reloadHistory() }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                Text("FLOW INTELLIGENCE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Label("ON-DEVICE", systemImage: "iphone")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.accent)
            }
            Text("See more.\nCreate more.")
                .font(.system(size: 29, weight: .bold, design: .rounded))
                .tracking(-0.8)
                .foregroundStyle(FlowTheme.primaryText)
            Text("Apple Vision tools for images, video and motion analysis.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .padding(.vertical, 5)
    }

    private var featuredTool: some View {
        Button { activeSheet = .tool(.personCutout) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "person.crop.rectangle.stack")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(FlowTheme.accent)
                        Text("SUBJECT ISOLATION")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .tracking(1)
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text("AI Person\nCutout")
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("Create a transparent PNG from a photo.")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ZStack {
                        Circle().stroke(FlowTheme.accent.opacity(0.25), lineWidth: 1).frame(width: 112, height: 112)
                        Circle().stroke(FlowTheme.accent.opacity(0.12), lineWidth: 1).frame(width: 84, height: 84)
                        Image(systemName: "person.fill")
                            .font(.system(size: 58, weight: .ultraLight))
                            .foregroundStyle(FlowTheme.accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(FlowTheme.background)
                            .frame(width: 23, height: 23)
                            .background(FlowTheme.accent, in: Circle())
                            .offset(x: 42, y: 37)
                    }
                    .frame(width: 122, height: 150)
                }
                .padding(15)
                .background(FlowTheme.elevated)
                HStack {
                    Label("Apple Vision", systemImage: "viewfinder")
                    Spacer()
                    Text("OPEN TOOL")
                    Image(systemName: "arrow.up.right")
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(FlowTheme.secondaryText)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(FlowTheme.surface)
            }
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Featured tool, AI Person Cutout")
    }

    private var quickTools: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowSectionLabel(title: "Quick tools", trailing: "15 TOOLS")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach([FlowAITool.personCutout, .foregroundCutout, .personVideoCutout, .objectTracking, .textRecognition]) { tool in
                    FlowAIToolCard(tool: tool) { activeSheet = .tool(tool) }
                }
            }
        }
    }

    private var advancedToolsCard: some View {
        Button { activeSheet = .advanced } label: {
            HStack(spacing: 11) {
                Image(systemName: "waveform.path")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(FlowTheme.accent)
                    .frame(width: 42, height: 42)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Advanced Vision Lab")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                    Text("Optical flow, registration, custom models, scanning and more.")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            .padding(11)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private var categoryLibrary: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowSectionLabel(title: "Explore intelligence", trailing: "APPLE VISION")
            VStack(spacing: 0) {
                ForEach(FlowAICategory.allCases) { category in
                    Button { activeSheet = .category(category) } label: {
                        HStack(spacing: 11) {
                            Image(systemName: category.symbol)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(FlowTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(category.rawValue)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(FlowTheme.primaryText)
                                Text(category.detail)
                                    .font(.system(size: 9))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FlowTheme.subtleText)
                        }
                        .padding(10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if category != FlowAICategory.allCases.last {
                        Divider().overlay(FlowTheme.separator).padding(.leading, 57)
                    }
                }
            }
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                FlowSectionLabel(title: "Recent activity", trailing: "HISTORY")
                Spacer()
                Button("Refresh") { Task { await reloadHistory() } }
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                Menu {
                    Button("Clean untracked outputs", systemImage: "sparkles") {
                        Task {
                            do { _ = try await historyStore.cleanupOrphanedOutputs(keeping: Set(activity.map(\.id))) }
                            catch { historyError = "Output cleanup could not be completed." }
                        }
                    }
                    Button("Clear history and outputs", systemImage: "trash", role: .destructive) {
                        Task {
                            do { try await historyStore.deleteAll() }
                            catch { historyError = "History could not be cleared." }
                            await reloadHistory()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
            }
            if activity.isEmpty {
                HStack(spacing: 11) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .frame(width: 38, height: 38)
                        .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No AI activity yet")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text(historyError ?? "Completed operations will appear here.")
                            .font(.system(size: 9))
                            .foregroundStyle(FlowTheme.secondaryText)
                    }
                    Spacer()
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            } else {
                VStack(spacing: 0) {
                    ForEach(activity.prefix(8)) { record in
                        HStack(spacing: 10) {
                            Image(systemName: record.status == .completed ? "checkmark.circle.fill" : (record.status == .cancelled ? "xmark.circle" : "exclamationmark.circle.fill"))
                                .foregroundStyle(record.status == .completed ? FlowTheme.accent : (record.status == .cancelled ? FlowTheme.secondaryText : .red))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.toolName).font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.primaryText)
                                Text(record.sourceName).font(.system(size: 8)).foregroundStyle(FlowTheme.secondaryText).lineLimit(1)
                            }
                            Spacer()
                            Text(record.createdAt, style: .relative)
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(FlowTheme.subtleText)
                        }
                        .padding(10)
                        .contextMenu {
                            if let tool = FlowAITool(rawValue: record.toolID), record.sourceRelativePath != nil {
                                Button("Retry", systemImage: "arrow.clockwise") {
                                    activeSheet = .tool(tool, record)
                                }
                            } else if record.toolID.hasPrefix("advanced."), record.sourceRelativePath != nil {
                                Button("Retry", systemImage: "arrow.clockwise") {
                                    activeSheet = .advanced(record)
                                }
                            }
                            Button("Delete activity", systemImage: "trash", role: .destructive) {
                                Task {
                                    do { try await historyStore.delete(record.id) }
                                    catch { historyError = "Could not delete this AI activity." }
                                    await reloadHistory()
                                }
                            }
                        }
                        if record.id != activity.prefix(8).last?.id {
                            Divider().overlay(FlowTheme.separator)
                        }
                    }
                }
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield").foregroundStyle(FlowTheme.accent)
            Text("Analysis runs on-device. Results are saved separately. Source media is never overwritten.")
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .font(.system(size: 9, weight: .medium))
        .padding(.horizontal, 2)
    }

    @MainActor
    private func restoreSourceIfNeeded() async {
        guard let retryRecord else { return }
        do {
            guard let sourceURL = try await history.sourceURL(for: retryRecord),
                  FileManager.default.fileExists(atPath: sourceURL.path) else {
                errorMessage = "The original source file is no longer available. Import it again to retry."
                return
            }
            if tool.isVideoTool {
                videoURL = sourceURL
            } else {
                image = UIImage(contentsOfFile: sourceURL.path)
                sourceImageURL = sourceURL
            }
            statusMessage = "Source restored from AI history. Run the tool to retry."
        } catch {
            errorMessage = "The original source could not be restored."
        }
    }

    @MainActor
    private func reloadHistory() async {
        do {
            activity = try await historyStore.records()
            historyError = nil
        } catch {
            historyError = "Activity history could not be loaded."
        }
    }
}

private struct FlowAIToolCard: View {
    let tool: FlowAITool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(FlowTheme.accent)
                    Spacer()
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                }
                Text(tool.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(tool.isVideoTool ? "VIDEO" : "IMAGE")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(FlowTheme.secondaryText)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tool.title). \(tool.detail)")
    }
}

private struct FlowAICategorySheet: View {
    let category: FlowAICategory
    let onSelect: (FlowAITool) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(category.tools) { tool in
                Button { onSelect(tool) } label: {
                    HStack(spacing: 11) {
                        Image(systemName: tool.symbol).foregroundStyle(FlowTheme.accent).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tool.title).foregroundStyle(FlowTheme.primaryText)
                            Text(tool.detail).font(.caption).foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(FlowTheme.subtleText)
                    }
                }
                .listRowBackground(FlowTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(FlowTheme.background)
            .navigationTitle(category.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .tint(FlowTheme.accent)
    }
}

private struct FlowAIToolWorkspace: View {
    let tool: FlowAITool
    let retryRecord: FlowAIActivityRecord? = nil
    let onCompleted: () -> Void

    @EnvironmentObject private var projectStore: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var photoItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var sourceImageURL: URL?
    @State private var videoURL: URL?
    @State private var outputImage: UIImage?
    @State private var outputURL: URL?
    @State private var reportSummary: String?
    @State private var isProcessing = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var showingVideoImporter = false
    @State private var seedX = 0.25
    @State private var seedY = 0.25
    @State private var seedWidth = 0.5
    @State private var seedHeight = 0.5
    @State private var progressValue = 0.0
    @State private var processingTask: Task<Void, Never>?

    private let vision = FlowVisionEngine()
    private let tracker = FlowVisionVideoTracker()
    private let history = FlowAIHistoryStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    toolHeader
                    sourcePicker
                    if tool == .objectTracking { trackingRegion }
                    if let image {
                        preview(image, title: "SOURCE")
                    }
                    if let outputImage {
                        preview(outputImage, title: "AI RESULT")
                    }
                    if let outputURL, outputURL.pathExtension.lowercased() == "mov" {
                        VideoPlayer(player: AVPlayer(url: outputURL))
                            .frame(height: 230)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    if let reportSummary {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("ANALYSIS RESULTS")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(FlowTheme.secondaryText)
                            Text(reportSummary)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(FlowTheme.primaryText)
                                .textSelection(.enabled)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                    }
                    if isProcessing {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                ProgressView().tint(FlowTheme.accent)
                                Text("Running Apple Vision analysis…")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(FlowTheme.secondaryText)
                                Spacer()
                                Button("Cancel", action: cancelProcessing)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.red)
                            }
                            if tool == .personVideoCutout {
                                ProgressView(value: progressValue).tint(FlowTheme.accent)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    if let statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.accent)
                            .padding(10)
                    }
                    if image != nil || videoURL != nil {
                        Button(action: runTool) {
                            Label(isProcessing ? "Processing…" : "Run \(tool.title)", systemImage: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowTheme.background)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .disabled(isProcessing)
                    }
                    if let outputURL {
                        outputActions(outputURL)
                    }
                }
                .padding(16)
            }
            .background(FlowTheme.background)
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") { reset() }.disabled(isProcessing)
                }
            }
            .fileImporter(
                isPresented: $showingVideoImporter,
                allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false,
                onCompletion: handleVideoImport
            )
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task { await loadPhoto(item) }
            }
        }
        .tint(FlowTheme.accent)
        .task { await restoreSourceIfNeeded() }
        .onDisappear { processingTask?.cancel() }
    }

    private var toolHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: tool.symbol).foregroundStyle(FlowTheme.accent)
                Text("APPLE VISION")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(FlowTheme.secondaryText)
                Spacer()
                Text(tool.isVideoTool ? "VIDEO WORKFLOW" : "IMAGE WORKFLOW")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(FlowTheme.subtleText)
            }
            Text(tool.title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(FlowTheme.primaryText)
            Text(tool.detail).font(.system(size: 11)).foregroundStyle(FlowTheme.secondaryText)
        }
    }

    private var sourcePicker: some View {
        Group {
            if tool.isVideoTool {
                Button { showingVideoImporter = true } label: {
                    sourcePickerLabel(
                        title: videoURL?.lastPathComponent ?? "Choose a video",
                        detail: videoURL == nil ? "Select a video from Files to analyse." : "Video selected. Tap to change it.",
                        symbol: "film"
                    )
                }
                .buttonStyle(.plain)
            } else if image == nil {
                PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                    sourcePickerLabel(title: "Choose a photo", detail: "Select an image from your Photos library.", symbol: "photo.badge.plus")
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    photoItem = nil
                    image = nil
                    clearOutput()
                } label: {
                    Label("Choose another photo", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.accent)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sourcePickerLabel(title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(FlowTheme.accent)
                .frame(width: 42, height: 42).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                Text(detail).font(.system(size: 9)).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.subtleText)
        }
        .padding(12)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private var trackingRegion: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("TRACK REGION")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(FlowTheme.secondaryText)
            Text("The tracker uses this normalized rectangle as its starting region in the first frame.")
                .font(.system(size: 9))
                .foregroundStyle(FlowTheme.secondaryText)
            seedSlider("Horizontal position", value: $seedX, range: 0...(1 - seedWidth))
            seedSlider("Vertical position", value: $seedY, range: 0...(1 - seedHeight))
            seedSlider("Region width", value: $seedWidth, range: 0.1...0.8)
            seedSlider("Region height", value: $seedHeight, range: 0.1...0.8)
        }
        .padding(12)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func seedSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Text("\(Int(value.wrappedValue * 100))%")
                    .font(.system(size: 9, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            }
            Slider(value: value, in: range)
                .tint(FlowTheme.accent)
        }
    }

    private func preview(_ image: UIImage, title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(FlowTheme.secondaryText)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 310)
                .background(FlowTheme.elevated)
                .clipShape(RoundedRectangle(cornerRadius: 9))
        }
    }

    private func outputActions(_ url: URL) -> some View {
        VStack(spacing: 9) {
            if ["png", "jpg", "jpeg", "heic", "tif", "tiff", "mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) {
                Button {
                    Task { await saveToPhotos(url) }
                } label: {
                    Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.background)
                        .frame(maxWidth: .infinity).frame(height: 43)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
            Menu {
                ForEach(projectStore.projects) { project in
                    Button(project.name) {
                        Task { await addToProject(url, project: project) }
                    }
                }
                if projectStore.projects.isEmpty {
                    Text("Create a project first")
                }
            } label: {
                Label("Add result to a Project", systemImage: "square.stack.3d.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                    .frame(maxWidth: .infinity).frame(height: 43)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
            }
            ShareLink(item: url) {
                Label("Export / Share result", systemImage: "square.and.arrow.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                    .frame(maxWidth: .infinity).frame(height: 43)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem) async {
        resetMessages()
        clearOutput()
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let loaded = UIImage(data: data) else {
                throw FlowVisionEngineError.unsupportedImage
            }
            image = loaded
            if let png = loaded.pngData() {
                let sourceURL = try FlowAIExportService.outputDirectory()
                    .appendingPathComponent("source-\(UUID().uuidString).png")
                try png.write(to: sourceURL, options: .atomic)
                sourceImageURL = sourceURL
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleVideoImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let source = urls.first else { return }
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
            do {
                let directory = try FlowAIExportService.outputDirectory()
                let destination = directory.appendingPathComponent("source-\(UUID().uuidString).\(source.pathExtension)")
                try FileManager.default.copyItem(at: source, to: destination)
                videoURL = destination
                sourceImageURL = nil
                clearOutput()
                resetMessages()
            } catch {
                errorMessage = "Could not prepare the selected video: \(error.localizedDescription)"
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func runTool() {
        guard !isProcessing else { return }
        isProcessing = true
        resetMessages()
        clearOutput()
        processingTask = Task {
            do {
                if tool.isVideoTool {
                    guard let videoURL else { throw FlowVisionEngineError.invalidVideo }
                    if tool == .personVideoCutout {
                        let destination = try FlowAIExportService.outputDirectory()
                            .appendingPathComponent("FLOW-Person-Cutout-\(UUID().uuidString).mov")
                        let exporter = FlowVisionVideoCutoutExporter()
                        let exported = try await exporter.exportPersonCutout(from: videoURL, to: destination) { value in
                            Task { @MainActor in progressValue = value }
                        }
                        await MainActor.run {
                            outputURL = exported
                            reportSummary = "Transparent HEVC video created. This first export is silent. The source video remains unchanged."
                        }
                    } else if tool == .videoAnalysis {
                        let report = try await vision.analyzeVideo(at: videoURL, framesPerSecond: 1, maximumFrames: 90)
                        let url = try FlowAIExportService.writeJSON(report, name: "FLOW-Video-Analysis")
                        await MainActor.run {
                            outputURL = url
                            reportSummary = "\(report.frames.count) frames analysed across \(String(format: "%.2f", report.durationSeconds)) seconds.\nSampling: \(report.samplingRate) fps.\nThe JSON report contains per-frame text, classification, face, pose, barcode and shape observations."
                        }
                    } else {
                        let seed = CGRect(x: seedX, y: seedY, width: min(seedWidth, 1 - seedX), height: min(seedHeight, 1 - seedY))
                        let points = try await tracker.trackObject(in: videoURL, normalizedSeed: seed, framesPerSecond: 10, maximumFrames: 900)
                        let url = try FlowAIExportService.writeJSON(points, name: "FLOW-Object-Track")
                        await MainActor.run {
                            outputURL = url
                            reportSummary = "\(points.count) tracking samples.\nFirst: \(String(format: "%.2f", points.first?.timeSeconds ?? 0))s\nLast: \(String(format: "%.2f", points.last?.timeSeconds ?? 0))s\nEach sample contains a normalized bounding box and confidence score."
                        }
                    }
                    try await history.append(FlowAIActivityRecord(
                        toolID: tool.id,
                        toolName: tool.title,
                        sourceName: videoURL.lastPathComponent,
                        outputURL: outputURL,
                        status: .completed,
                        sourceURL: videoURL
                    ))
                } else {
                    guard let image else { throw FlowVisionEngineError.unsupportedImage }
                    if tool == .personCutout || tool == .foregroundCutout {
                        let result = try await (tool == .personCutout
                            ? vision.createPersonCutout(from: image)
                            : vision.createForegroundCutout(from: image))
                        try Task.checkCancellation()
                        let url = try FlowAIExportService.writePNG(result, name: tool == .personCutout ? "FLOW-Person-Cutout" : "FLOW-Foreground-Cutout")
                        await MainActor.run {
                            outputImage = result
                            outputURL = url
                            reportSummary = "Transparent PNG created. Original dimensions preserved where supported by the source image."
                        }
                    } else {
                        let result = try await vision.analyzeImage(image, modules: Self.analysisModules(for: tool))
                        try Task.checkCancellation()
                        let url = try FlowAIExportService.writeJSON(result, name: "FLOW-Image-Analysis")
                        await MainActor.run {
                            outputURL = url
                            reportSummary = Self.summary(for: result, tool: tool)
                        }
                    }
                    try await history.append(FlowAIActivityRecord(
                        toolID: tool.id,
                        toolName: tool.title,
                        sourceName: "Selected photo",
                        outputURL: outputURL,
                        status: .completed,
                        sourceURL: sourceImageURL
                    ))
                }
                await MainActor.run {
                    isProcessing = false
                    processingTask = nil
                    statusMessage = "AI result created. The original media was not changed."
                    onCompleted()
                }
            } catch {
                try? await history.append(FlowAIActivityRecord(
                    toolID: tool.id,
                    toolName: tool.title,
                    sourceName: videoURL?.lastPathComponent ?? "Selected photo",
                    outputURL: nil,
                    status: error is CancellationError ? .cancelled : .failed,
                    message: error.localizedDescription,
                    sourceURL: videoURL ?? sourceImageURL
                ))
                await MainActor.run {
                    isProcessing = false
                    processingTask = nil
                    if error is CancellationError {
                        errorMessage = nil
                        statusMessage = "Processing cancelled."
                    } else {
                        errorMessage = error.localizedDescription
                    }
                    onCompleted()
                }
            }
        }
    }

    private static func summary(for result: FlowVisionAnalysisResult, tool: FlowAITool) -> String {
        switch tool {
        case .textRecognition:
            return result.text.isEmpty ? "No readable text detected." : result.text.map { "• \($0.text)  [\(Int($0.confidence * 100))%]" }.joined(separator: "\n")
        case .objectClassification:
            return result.classifications.isEmpty ? "No classifications returned." : result.classifications.prefix(8).map { "• \($0.identifier)  [\(Int($0.confidence * 100))%]" }.joined(separator: "\n")
        case .faceAnalysis:
            return "\(result.faces.count) face(s) detected. Facial landmarks and face bounds are included in the JSON output."
        case .bodyPose:
            return "\(result.bodyPose.count) body pose(s) detected. \(result.bodyPose.reduce(0) { $0 + $1.count }) joint points exported."
        case .bodyPose3D:
            return "\(result.bodyPose3D.count) 3D joint points exported. Coordinates are relative to the camera."
        case .animalPose:
            return "\(result.animalPose.count) animal pose(s) detected. \(result.animalPose.reduce(0) { $0 + $1.count }) joint points exported."
        case .handPose:
            return "\(result.handPose.count) hand(s) detected. \(result.handPose.reduce(0) { $0 + $1.count }) joint points exported."
        case .barcodeDetection:
            return result.barcodes.isEmpty ? "No supported barcode detected." : result.barcodes.map { "• \($0.symbology): \($0.payload ?? "No text payload")" }.joined(separator: "\n")
        case .shapeDetection:
            return "\(result.rectangles.count) rectangles detected. \(result.documentRectangles.count) document regions. \(result.contourCount) contours. Horizon angle: \(result.horizonAngle.map { String(format: "%.3f rad", $0) } ?? "not detected")."
        default:
            return "\(result.classifications.count) classifications\n\(result.text.count) text regions\n\(result.faces.count) faces\n\(result.barcodes.count) barcodes\n\(result.rectangles.count) rectangles\n\(result.documentRectangles.count) document regions\n\(result.contourCount) contours\n\(result.bodyPose.count) body poses\n\(result.bodyPose3D.count) 3D joints\n\(result.handPose.count) hand poses\n\(result.animalPose.count) animal poses\nAttention regions: \(result.attentionRegions.count)\nObjectness regions: \(result.objectnessRegions.count)\nAesthetics score: \(result.aestheticsScore.map { String(format: "%.3f", $0) } ?? "unavailable")"
        }
    }


    private static func analysisModules(for tool: FlowAITool) -> Set<FlowVisionAnalysisModule> {
        switch tool {
        case .textRecognition:
            return [.textRecognition]
        case .objectClassification:
            return [.classification]
        case .faceAnalysis:
            return [.faces]
        case .bodyPose:
            return [.bodyPose]
        case .bodyPose3D:
            return [.bodyPose3D]
        case .animalPose:
            return [.animalPose]
        case .handPose:
            return [.handPose]
        case .barcodeDetection:
            return [.barcodes]
        case .shapeDetection:
            return [.rectangles, .documents, .contours, .horizon]
        case .imageAnalysis:
            return FlowVisionAnalysisModule.all
        case .personCutout, .foregroundCutout, .personVideoCutout, .videoAnalysis, .objectTracking:
            return FlowVisionAnalysisModule.all
        }
    }

    @MainActor
    private func saveToPhotos(_ url: URL) async {
        isSaving = true
        resetMessages()
        do {
            try await FlowAIExportService.saveToPhotos(url)
            statusMessage = "Saved to Photos."
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    @MainActor
    private func addToProject(_ url: URL, project: EditorProject) async {
        isSaving = true
        resetMessages()
        do {
            _ = try await projectStore.addGeneratedMedia(from: url, to: project)
            statusMessage = "Added to \(project.name)'s media bin. No timeline layer was created."
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func cancelProcessing() {
        processingTask?.cancel()
        statusMessage = "Cancelling current operation…"
    }

    private func reset() {
        photoItem = nil
        image = nil
        videoURL = nil
        clearOutput()
        resetMessages()
        processingTask?.cancel()
        processingTask = nil
    }

    private func clearOutput() {
        outputImage = nil
        outputURL = nil
        reportSummary = nil
        progressValue = 0
    }

    private func resetMessages() {
        errorMessage = nil
        statusMessage = nil
    }
}
