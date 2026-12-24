import PhotosUI
import SwiftUI
import UIKit

private enum FlowAITool: String, Identifiable {
    case personCutout, objectTracking, smartReframe, textRecognition, faceTracking, poseDetection, imageAnalysis
    var id: String { rawValue }

    var title: String {
        switch self {
        case .personCutout: return "Person Cutout"
        case .objectTracking: return "Object Tracking"
        case .smartReframe: return "Smart Reframe"
        case .textRecognition: return "Text Recognition"
        case .faceTracking: return "Face Tracking"
        case .poseDetection: return "Pose Detection"
        case .imageAnalysis: return "Image Analysis"
        }
    }

    var detail: String {
        switch self {
        case .personCutout: return "Isolate people from a photo with a transparent result."
        case .objectTracking: return "Track an object's position across video."
        case .smartReframe: return "Keep an important subject inside a new aspect ratio."
        case .textRecognition: return "Recognise and extract text from images and video frames."
        case .faceTracking: return "Detect faces and follow facial landmarks."
        case .poseDetection: return "Analyse body and hand pose for motion-driven edits."
        case .imageAnalysis: return "Inspect composition, saliency and visual similarity."
        }
    }

    var symbol: String {
        switch self {
        case .personCutout: return "person.crop.rectangle"
        case .objectTracking: return "viewfinder"
        case .smartReframe: return "crop.rotate"
        case .textRecognition: return "text.viewfinder"
        case .faceTracking: return "face.smiling"
        case .poseDetection: return "figure.stand"
        case .imageAnalysis: return "photo.badge.magnifyingglass"
        }
    }

    var isAvailable: Bool { self == .personCutout }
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
        case .cutout: return "Person isolation, foreground masks and background separation."
        case .motion: return "Object, face and rectangle tracking plus optical flow."
        case .recognition: return "Text, faces, objects, barcodes and document structure."
        case .pose: return "Human body, hand and animal pose estimation."
        case .intelligence: return "Saliency, image similarity, aesthetics and quality analysis."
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
        case .cutout: return [.personCutout]
        case .motion: return [.objectTracking, .faceTracking]
        case .recognition: return [.textRecognition]
        case .pose: return [.poseDetection]
        case .intelligence: return [.smartReframe, .imageAnalysis]
        }
    }
}

private enum FlowAISheet: Identifiable {
    case tool(FlowAITool)
    case category(FlowAICategory)
    var id: String {
        switch self {
        case .tool(let tool): return "tool-\(tool.id)"
        case .category(let category): return "category-\(category.id)"
        }
    }
}

struct AIWorkspaceView: View {
    @State private var activeSheet: FlowAISheet?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                introduction
                featuredTool
                quickTools
                categoryLibrary
                activitySection
                platformNote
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
            case .tool(let tool):
                FlowAIToolSheet(tool: tool)
                    .presentationDetents(tool.isAvailable ? [.large] : [.medium])
            case .category(let category):
                FlowAICategorySheet(category: category) { tool in
                    activeSheet = .tool(tool)
                }
                .presentationDetents([.medium, .large])
            }
        }
        .presentationDragIndicator(.visible)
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
            Text("Visual intelligence tools built into your editing workflow.")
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
                        Text("Separate a person from the background in a few taps.")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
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
                .overlay(alignment: .topTrailing) {
                    Text("FEATURED")
                        .font(.system(size: 7, weight: .heavy, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(FlowTheme.background)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(FlowTheme.accent, in: Capsule())
                        .padding(10)
                }
                HStack {
                    Label("Apple Vision", systemImage: "viewfinder")
                    Spacer()
                    Text("TRY TOOL")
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
        .accessibilityLabel("Featured tool, AI Person Cutout. Available now.")
    }

    private var quickTools: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowSectionLabel(title: "Quick tools", trailing: "1 AVAILABLE")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach([FlowAITool.personCutout, .objectTracking, .smartReframe, .textRecognition]) { tool in
                    FlowAIToolCard(tool: tool) { activeSheet = .tool(tool) }
                }
            }
        }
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
            FlowSectionLabel(title: "Recent activity", trailing: "HISTORY")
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
                    Text("Completed operations will appear here.")
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                }
                Spacer()
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(FlowTheme.separator, lineWidth: 0.8))
        }
    }

    private var platformNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield").foregroundStyle(FlowTheme.accent)
            Text("Image analysis runs on your device. Your original media is not modified.")
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .font(.system(size: 9, weight: .medium))
        .padding(.horizontal, 2)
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
                        .foregroundStyle(tool.isAvailable ? FlowTheme.accent : FlowTheme.secondaryText)
                    Spacer()
                    Circle()
                        .fill(tool.isAvailable ? Color.green : FlowTheme.subtleText)
                        .frame(width: 6, height: 6)
                }
                Text(tool.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.primaryText)
                Text(tool.isAvailable ? "AVAILABLE" : "PLANNED")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(tool.isAvailable ? FlowTheme.accent : FlowTheme.subtleText)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(FlowTheme.separator, lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tool.title), \(tool.isAvailable ? "available" : "planned"). \(tool.detail)")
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
                        Image(systemName: tool.symbol)
                            .foregroundStyle(tool.isAvailable ? FlowTheme.accent : FlowTheme.secondaryText)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tool.title).foregroundStyle(FlowTheme.primaryText)
                            Text(tool.detail)
                                .font(.caption)
                                .foregroundStyle(FlowTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Text(tool.isAvailable ? "AVAILABLE" : "PLANNED")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(tool.isAvailable ? FlowTheme.accent : FlowTheme.subtleText)
                    }
                }
                .listRowBackground(FlowTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(FlowTheme.background)
            .navigationTitle(category.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(FlowTheme.accent)
    }
}

private struct FlowAIToolSheet: View {
    let tool: FlowAITool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if tool == .personCutout {
                    FlowPersonCutoutWorkspace()
                } else {
                    plannedToolView
                }
            }
            .background(FlowTheme.background)
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(FlowTheme.accent)
    }

    private var plannedToolView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: tool.symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(FlowTheme.accent)
            Text(tool.title)
                .font(.title2.bold())
                .foregroundStyle(FlowTheme.primaryText)
            Text(tool.detail)
                .font(.subheadline)
                .foregroundStyle(FlowTheme.secondaryText)
            Label("Not implemented yet", systemImage: "clock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(FlowTheme.secondaryText)
                .padding(10)
                .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlowPersonCutoutWorkspace: View {
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var originalImage: UIImage?
    @State private var resultImage: UIImage?
    @State private var isProcessing = false
    @State private var errorMessage: String?
    private let vision = FlowVisionService()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("Remove the background from a photo while keeping the original untouched.")
                    .font(.system(size: 12))
                    .foregroundStyle(FlowTheme.secondaryText)

                if let originalImage {
                    imagePreview(originalImage, title: "SOURCE")
                } else {
                    PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                        VStack(spacing: 10) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(FlowTheme.accent)
                            Text("Choose a photo")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowTheme.primaryText)
                            Text("Select an image from your library")
                                .font(.system(size: 10))
                                .foregroundStyle(FlowTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FlowTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    .buttonStyle(.plain)
                }

                if let resultImage {
                    imagePreview(resultImage, title: "TRANSPARENT CUTOUT")
                    ShareLink(
                        item: Image(uiImage: resultImage),
                        preview: SharePreview("FLOW Person Cutout", image: Image(uiImage: resultImage))
                    ) {
                        Label("Share cutout", systemImage: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowTheme.background)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }

                if isProcessing {
                    HStack(spacing: 10) {
                        ProgressView().tint(FlowTheme.accent)
                        Text("Analysing person with Apple Vision…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FlowTheme.secondaryText)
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

                if originalImage != nil {
                    HStack(spacing: 9) {
                        Button("Choose another") {
                            originalImage = nil
                            resultImage = nil
                            selectedPhoto = nil
                            errorMessage = nil
                        }
                        .buttonStyle(.bordered)
                        .tint(FlowTheme.secondaryText)
                        Button {
                            runCutout()
                        } label: {
                            Label("Create cutout", systemImage: "person.crop.rectangle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(FlowTheme.accent)
                        .disabled(isProcessing)
                    }
                }
            }
            .padding(16)
        }
        .background(FlowTheme.background)
        .onChange(of: selectedPhoto) { item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
    }

    private func imagePreview(_ image: UIImage, title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(FlowTheme.secondaryText)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 300)
                .background(FlowTheme.elevated)
                .clipShape(RoundedRectangle(cornerRadius: 9))
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem) async {
        errorMessage = nil
        resultImage = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                throw FlowVisionError.unsupportedImage
            }
            originalImage = image
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runCutout() {
        guard let originalImage else { return }
        isProcessing = true
        errorMessage = nil
        resultImage = nil
        Task {
            do {
                let output = try await vision.createPersonCutout(from: originalImage)
                await MainActor.run {
                    resultImage = output
                    isProcessing = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isProcessing = false
                }
            }
        }
    }
}
