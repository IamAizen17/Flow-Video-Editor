import AVKit
import CoreML
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import Vision
import VisionKit

private enum FlowAIAdvancedTool: String, CaseIterable, Identifiable {
    case opticalFlow, visualSimilarity, registration, rectangleTracking, trajectoryDetection
    case lensSmudge, customCoreML, personInstances, documentScan, liveText, imageAesthetics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .opticalFlow: return "Optical Flow"
        case .visualSimilarity: return "Visual Similarity"
        case .registration: return "Image Registration"
        case .rectangleTracking: return "Rectangle Tracking"
        case .trajectoryDetection: return "Trajectory Detection"
        case .lensSmudge: return "Lens Smudge"
        case .customCoreML: return "Custom Core ML"
        case .personInstances: return "Choose a Person"
        case .documentScan: return "Document Scanner"
        case .liveText: return "Live Text & Codes"
        case .imageAesthetics: return "Image Aesthetics"
        }
    }
}

struct FlowAIAdvancedWorkspaceView: View {
    let retryRecord: FlowAIActivityRecord? = nil
    let onCompleted: () -> Void = {}
    @EnvironmentObject private var projectStore: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var tool: FlowAIAdvancedTool = .opticalFlow
    @State private var firstPhotoItem: PhotosPickerItem?
    @State private var secondPhotoItem: PhotosPickerItem?
    @State private var firstImage: UIImage?
    @State private var secondImage: UIImage?
    @State private var firstSourceURL: URL?
    @State private var secondSourceURL: URL?
    @State private var videoURL: URL?
    @State private var modelURL: URL?
    @State private var outputURL: URL?
    @State private var outputText: String?
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var isProcessing = false
    @State private var isSaving = false
    @State private var processingTask: Task<Void, Never>?
    @State private var showingVideoImporter = false
    @State private var showingModelImporter = false
    @State private var showingDocumentScanner = false
    @State private var showingLiveScanner = false
    @State private var scannedPages: [UIImage] = []
    @State private var liveRecognizedItems: [String] = []
    @State private var personInstances: [UIImage] = []
    @State private var selectedPersonIndices: Set<Int> = []
    @State private var opticalFlowVectors: [FlowVisionMotionVector] = []
    @State private var seedX = 0.2
    @State private var seedY = 0.2
    @State private var seedWidth = 0.4
    @State private var seedHeight = 0.4
    @State private var registrationKind: FlowVisionRegistrationResult.Kind = .homography

    private let engine = FlowVisionAdvancedEngine()
    private let vision = FlowVisionEngine()
    private let history = FlowAIHistoryStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    header
                    toolPicker
                    availabilityNotice
                    sourceControls
                    if tool == .liveText, let firstImage {
                        FlowInteractiveTextImageView(image: firstImage)
                            .frame(height: 250)
                            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    if tool == .liveText, !liveRecognizedItems.isEmpty {
                        resultPanel(liveRecognizedItems.joined(separator: "\n"))
                    }
                    if tool == .documentScan, !scannedPages.isEmpty {
                        messagePanel("\(scannedPages.count) document page(s) captured.", isError: false)
                    }
                    if tool == .registration {
                        Picker("Registration", selection: $registrationKind) {
                            Text("Perspective / Homography").tag(FlowVisionRegistrationResult.Kind.homography)
                            Text("Translation").tag(FlowVisionRegistrationResult.Kind.translation)
                        }
                        .pickerStyle(.segmented)
                    }
                    if tool == .rectangleTracking { trackingControls }
                    if needsVideo, let videoURL {
                        VideoPlayer(player: AVPlayer(url: videoURL))
                            .frame(height: 205)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay {
                                if tool == .rectangleTracking {
                                    GeometryReader { geometry in
                                        Rectangle()
                                            .stroke(FlowTheme.accent, lineWidth: 2)
                                            .frame(
                                                width: geometry.size.width * CGFloat(seedWidth),
                                                height: geometry.size.height * CGFloat(seedHeight)
                                            )
                                            .position(
                                                x: geometry.size.width * CGFloat(seedX + seedWidth / 2),
                                                y: geometry.size.height * CGFloat(1 - seedY - seedHeight / 2)
                                            )
                                    }
                                }
                            }
                    }
                    if let firstImage { imagePreview(firstImage, title: "REFERENCE / SOURCE") }
                    if let secondImage { imagePreview(secondImage, title: "TARGET IMAGE") }
                    if !personInstances.isEmpty { personChooser }
                    if tool == .opticalFlow, let secondImage, !opticalFlowVectors.isEmpty {
                        FlowOpticalFlowPreview(image: secondImage, vectors: opticalFlowVectors)
                    }
                    if let outputText { resultPanel(outputText) }
                    if let outputURL { outputActions(outputURL) }
                    if isProcessing {
                        HStack(spacing: 9) {
                            ProgressView().tint(FlowTheme.accent)
                            Text("Running Vision analysis…").font(.system(size: 10, weight: .medium)).foregroundStyle(FlowTheme.secondaryText)
                            Spacer()
                            Button("Cancel") { processingTask?.cancel() }
                                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.red)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    if let errorMessage { messagePanel(errorMessage, isError: true) }
                    if let statusMessage { messagePanel(statusMessage, isError: false) }
                }
                .padding(15).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(FlowTheme.background)
            .navigationTitle("Advanced Vision")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Run") { runSelectedTool() }.fontWeight(.semibold).disabled(isProcessing || !canRun)
                }
            }
            .fileImporter(isPresented: $showingVideoImporter, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie], allowsMultipleSelection: false, onCompletion: importVideo)
            .fileImporter(isPresented: $showingModelImporter, allowedContentTypes: [.item, .data, .folder], allowsMultipleSelection: false, onCompletion: importModel)
            .sheet(isPresented: $showingDocumentScanner) {
                FlowDocumentScannerView { pages in
                    scannedPages = pages
                    createDocumentPDF(pages)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showingLiveScanner) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    FlowLiveDataScannerView { items in liveRecognizedItems = items }
                        .ignoresSafeArea()
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "viewfinder").font(.largeTitle)
                        Text("Live scanning is unavailable on this device.")
                        Text("A supported device and camera access are required.")
                            .font(.caption).foregroundStyle(FlowTheme.secondaryText)
                    }
                    .padding(30).presentationDetents([.medium])
                }
            }
            .onChange(of: firstPhotoItem) { _, item in if let item { Task { await loadPhoto(item, isFirst: true) } } }
            .onChange(of: secondPhotoItem) { _, item in if let item { Task { await loadPhoto(item, isFirst: false) } } }
        }
        .tint(FlowTheme.accent)
        .task { await restoreSourceIfNeeded() }
        .onDisappear { processingTask?.cancel() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("FLOW INTELLIGENCE / LAB").font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1.1).foregroundStyle(FlowTheme.accent)
            Text("Advanced Vision").font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(FlowTheme.primaryText)
            Text("Tracking, motion, registration, custom models, document capture and image comparison.")
                .font(.system(size: 10)).foregroundStyle(FlowTheme.secondaryText)
        }
    }

    private var toolPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("WORKSPACE").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(FlowAIAdvancedTool.allCases) { item in
                    Button {
                        tool = item
                        clearResult()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: symbol(for: item)).foregroundStyle(tool == item ? FlowTheme.background : FlowTheme.accent)
                            Text(item.title).font(.system(size: 9, weight: .semibold)).foregroundStyle(tool == item ? FlowTheme.background : FlowTheme.primaryText).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(9).frame(maxWidth: .infinity, minHeight: 37)
                        .background(tool == item ? FlowTheme.accent : FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var availabilityNotice: some View {
        if tool == .imageAesthetics {
            if #available(iOS 18.0, *) {
                messagePanel("Available on this iOS version.", isError: false)
            } else {
                messagePanel("This feature is only available on iOS 18. Update iOS to use it. (But honestly, iOS 17 is peak asf. Don’t let us convince you.)", isError: true)
            }
        } else if tool == .lensSmudge {
            if #available(iOS 26.0, *) {
                messagePanel("Requires iOS 26 and supported hardware: A14 Bionic or later, or M1 or later.", isError: false)
            } else {
                messagePanel("Lens-smudge detection requires iOS 26 and supported hardware (A14 Bionic or later, or M1 or later).", isError: true)
            }
        } else if tool == .documentScan && !VNDocumentCameraViewController.isSupported {
            messagePanel("Document scanning is unavailable on this device. Use the photo import workflow instead.", isError: true)
        } else if tool == .liveText {
            messagePanel("Live text and barcode scanning uses the device camera. Camera access is required.", isError: false)
        } else if tool == .customCoreML {
            messagePanel("Import a trusted Apple Core ML model. Inference runs locally using Core ML.", isError: false)
        }
    }

    @ViewBuilder
    private var sourceControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("INPUT").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            if needsTwoImages {
                PhotosPicker(selection: $firstPhotoItem, matching: .images) {
                    sourceRow(firstImage == nil ? "Choose reference image" : "Change reference image", detail: "First image", symbol: "photo")
                }
                PhotosPicker(selection: $secondPhotoItem, matching: .images) {
                    sourceRow(secondImage == nil ? "Choose target image" : "Change target image", detail: "Second image", symbol: "photo.on.rectangle")
                }
            } else if needsVideo {
                Button { showingVideoImporter = true } label: {
                    sourceRow(videoURL?.lastPathComponent ?? "Choose a video", detail: "Select a movie from Files", symbol: "film")
                }
            } else if tool == .customCoreML {
                Button { showingModelImporter = true } label: {
                    sourceRow(modelURL?.lastPathComponent ?? "Choose a Core ML model", detail: "MLModel, MLPackage or compiled MLModelC", symbol: "shippingbox")
                }
                PhotosPicker(selection: $firstPhotoItem, matching: .images) {
                    sourceRow(firstImage == nil ? "Choose an image" : "Change image", detail: "Image passed to the model", symbol: "photo")
                }
            } else if tool == .documentScan {
                Button { showingDocumentScanner = true } label: {
                    sourceRow("Scan a document", detail: "Capture multiple pages and export a PDF", symbol: "doc.viewfinder")
                }
                .disabled(!VNDocumentCameraViewController.isSupported)
            } else if tool == .liveText {
                Button { showingLiveScanner = true } label: {
                    sourceRow("Open live scanner", detail: "Tap recognized text or barcodes in the camera view", symbol: "text.viewfinder")
                }
                PhotosPicker(selection: $firstPhotoItem, matching: .images) {
                    sourceRow(firstImage == nil ? "Choose a photo for Live Text" : "Change Live Text photo", detail: "Select, copy or interact with detected text", symbol: "text.viewfinder")
                }
            } else {
                PhotosPicker(selection: $firstPhotoItem, matching: .images) {
                    sourceRow(firstImage == nil ? "Choose a photo" : "Change photo", detail: "Select an image from Photos", symbol: "photo")
                }
            }
        }
    }

    private var trackingControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("INITIAL TRACK REGION").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            seedSlider("Horizontal", value: $seedX, range: 0...(1 - seedWidth))
            seedSlider("Vertical", value: $seedY, range: 0...(1 - seedHeight))
            seedSlider("Width", value: $seedWidth, range: 0.1...0.8)
            seedSlider("Height", value: $seedHeight, range: 0.1...0.8)
        }
        .padding(11).background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    private var personChooser: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("CHOOSE PERSON INSTANCES").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                ForEach(Array(personInstances.enumerated()), id: \.offset) { index, image in
                    Button {
                        if selectedPersonIndices.contains(index) { selectedPersonIndices.remove(index) }
                        else { selectedPersonIndices.insert(index) }
                    } label: {
                        VStack(spacing: 5) {
                            Image(uiImage: image).resizable().scaledToFit().frame(height: 120)
                                .frame(maxWidth: .infinity).background(FlowTheme.elevated)
                            Label("Person \(index + 1)", systemImage: selectedPersonIndices.contains(index) ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(selectedPersonIndices.contains(index) ? FlowTheme.accent : FlowTheme.secondaryText)
                        }
                        .padding(7).background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }
            Button("Export selected people", action: exportSelectedPeople)
                .buttonStyle(.borderedProminent).tint(FlowTheme.accent).disabled(selectedPersonIndices.isEmpty)
        }
    }

    private var needsTwoImages: Bool { [.opticalFlow, .visualSimilarity, .registration].contains(tool) }
    private var needsVideo: Bool { [.rectangleTracking, .trajectoryDetection].contains(tool) }
    private var canRun: Bool {
        if tool == .imageAesthetics {
            if #available(iOS 18.0, *) {} else { return false }
        }
        if tool == .lensSmudge {
            if #available(iOS 26.0, *) {} else { return false }
        }
        if tool == .documentScan && !VNDocumentCameraViewController.isSupported { return false }
        if needsTwoImages { return firstImage != nil && secondImage != nil }
        if needsVideo { return videoURL != nil }
        if tool == .customCoreML { return modelURL != nil && firstImage != nil }
        if tool == .documentScan { return !scannedPages.isEmpty }
        if tool == .liveText { return !liveRecognizedItems.isEmpty }
        return firstImage != nil
    }

    private func symbol(for item: FlowAIAdvancedTool) -> String {
        switch item {
        case .opticalFlow: return "arrow.left.and.right"
        case .visualSimilarity: return "square.on.square"
        case .registration: return "viewfinder"
        case .rectangleTracking: return "rectangle.dashed"
        case .trajectoryDetection: return "point.topleft.down.to.point.bottomright.curvepath"
        case .lensSmudge: return "camera.macro"
        case .customCoreML: return "shippingbox"
        case .personInstances: return "person.2.crop.square.stack"
        case .documentScan: return "doc.viewfinder"
        case .liveText: return "text.viewfinder"
        case .imageAesthetics: return "sparkles.rectangle.stack"
        }
    }

    private func sourceRow(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(FlowTheme.accent)
                .frame(width: 38, height: 38).background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(FlowTheme.primaryText).lineLimit(1)
                Text(detail).font(.system(size: 8)).foregroundStyle(FlowTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(FlowTheme.subtleText)
        }
        .padding(10).background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(FlowTheme.separator, lineWidth: 0.8))
    }

    private func imagePreview(_ image: UIImage, title: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                .frame(maxWidth: .infinity).background(FlowTheme.elevated).clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func resultPanel(_ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RESULT").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            Text(value).font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(FlowTheme.primaryText).textSelection(.enabled)
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    private func messagePanel(_ value: String, isError: Bool) -> some View {
        Text(value).font(.system(size: 9, weight: .medium))
            .foregroundStyle(isError ? Color.orange : FlowTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private func seedSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 9)).foregroundStyle(FlowTheme.primaryText)
                Spacer()
                Text("\(Int(value.wrappedValue * 100))%").font(.system(size: 8, design: .monospaced)).foregroundStyle(FlowTheme.secondaryText)
            }
            Slider(value: value, in: range).tint(FlowTheme.accent)
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem, isFirst: Bool) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let loaded = UIImage(data: data) else {
                throw FlowVisionEngineError.unsupportedImage
            }
            let sourceURL = try FlowAIExportService.outputDirectory()
                .appendingPathComponent("source-\(UUID().uuidString).png")
            try loaded.pngData()?.write(to: sourceURL, options: .atomic)
            if isFirst {
                firstImage = loaded
                firstSourceURL = sourceURL
            } else {
                secondImage = loaded
                secondSourceURL = sourceURL
            }
            clearResult()
        } catch { errorMessage = error.localizedDescription }
    }

    private func importVideo(_ result: Result<[URL], Error>) {
        do {
            guard let source = try result.get().first else { return }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let destination = try FlowAIExportService.outputDirectory().appendingPathComponent("source-\(UUID().uuidString).\(source.pathExtension)")
            try FileManager.default.copyItem(at: source, to: destination)
            videoURL = destination
            firstSourceURL = destination
            secondSourceURL = nil
            clearResult()
        } catch { errorMessage = error.localizedDescription }
    }

    private func importModel(_ result: Result<[URL], Error>) {
        do {
            guard let source = try result.get().first else { return }
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let destination = try FlowAIExportService.outputDirectory().appendingPathComponent(source.lastPathComponent, isDirectory: source.hasDirectoryPath)
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: source, to: destination)
            modelURL = destination
            secondSourceURL = destination
            clearResult()
        } catch { errorMessage = error.localizedDescription }
    }

    private func runSelectedTool() {
        guard canRun, !isProcessing else { return }
        if tool == .imageAesthetics {
            guard #available(iOS 18.0, *) else {
                errorMessage = "This feature is only available on iOS 18. Update iOS to use it. (But honestly, iOS 17 is peak asf. Don’t let us convince you.)"
                return
            }
        }
        if tool == .lensSmudge {
            guard #available(iOS 26.0, *) else {
                errorMessage = "Lens-smudge detection requires iOS 26 and supported hardware (A14 Bionic or later, or M1 or later)."
                return
            }
        }
        isProcessing = true
        errorMessage = nil
        statusMessage = nil
        outputURL = nil
        outputText = nil
        processingTask = Task {
            do {
                let url: URL
                let summary: String
                switch tool {
                case .opticalFlow:
                    guard let a = firstImage?.cgImage, let b = secondImage?.cgImage else { throw FlowVisionEngineError.unsupportedImage }
                    let vectors = try await engine.sampleOpticalFlow(from: a, to: b)
                    await MainActor.run { opticalFlowVectors = vectors }
                    url = try FlowAIExportService.writeJSON(vectors, name: "FLOW-Optical-Flow")
                    let average = vectors.isEmpty ? 0 : vectors.reduce(0) { $0 + $1.magnitude } / Double(vectors.count)
                    summary = "\(vectors.count) sampled motion vectors. Mean magnitude: \(String(format: "%.4f", average))."
                case .visualSimilarity:
                    guard let a = firstImage, let b = secondImage else { throw FlowVisionEngineError.unsupportedImage }
                    let distance = try await vision.compareVisualSimilarity(a, b)
                    let similarity = 1.0 / (1.0 + Double(distance))
                    url = try FlowAIExportService.writeJSON(["featurePrintDistance": Double(distance), "relativeSimilarity": similarity], name: "FLOW-Visual-Similarity")
                    summary = "Feature-print distance: \(String(format: "%.5f", distance)). Relative similarity indicator: \(String(format: "%.1f%%", similarity * 100)). Lower distance means more similar; this is not a probability."
                case .registration:
                    guard let a = firstImage?.cgImage, let b = secondImage?.cgImage else { throw FlowVisionEngineError.unsupportedImage }
                    let result = try await engine.register(reference: a, floating: b, kind: registrationKind)
                    url = try FlowAIExportService.writeJSON(result, name: "FLOW-Image-Registration")
                    summary = "\(result.kind.rawValue.capitalized) registration completed. The JSON contains the transform to align the target to the reference."
                case .rectangleTracking:
                    guard let videoURL else { throw FlowVisionAdvancedError.invalidVideo }
                    let points = try await engine.trackRectangle(in: videoURL, seed: CGRect(x: CGFloat(seedX), y: CGFloat(seedY), width: CGFloat(min(seedWidth, 1 - seedX)), height: CGFloat(min(seedHeight, 1 - seedY))))
                    url = try FlowAIExportService.writeJSON(points, name: "FLOW-Rectangle-Track")
                    summary = "\(points.count) rectangle tracking samples exported."
                case .trajectoryDetection:
                    guard let videoURL else { throw FlowVisionAdvancedError.invalidVideo }
                    let points = try await engine.detectTrajectories(in: videoURL)
                    url = try FlowAIExportService.writeJSON(points, name: "FLOW-Trajectories")
                    summary = "\(points.count) trajectories detected. The report contains sampled points and fitted curve coefficients."
                case .lensSmudge:
                    guard let cg = firstImage?.cgImage else { throw FlowVisionEngineError.unsupportedImage }
                    let confidence = try await engine.lensSmudgeConfidence(for: cg)
                    url = try FlowAIExportService.writeJSON(["smudgeConfidence": confidence], name: "FLOW-Lens-Smudge")
                    summary = "Lens-smudge confidence: \(String(format: "%.1f%%", confidence * 100))."
                case .customCoreML:
                    guard let modelURL, let firstImage else { throw FlowVisionAdvancedError.modelUnavailable }
                    let predictions = try await engine.runCoreMLModel(at: modelURL, on: firstImage)
                    url = try FlowAIExportService.writeJSON(predictions, name: "FLOW-CoreML-Predictions")
                    summary = "\(predictions.count) model observations returned."
                case .personInstances:
                    guard let firstImage else { throw FlowVisionEngineError.unsupportedImage }
                    let instances = try await vision.createPersonInstanceCutouts(from: firstImage)
                    await MainActor.run {
                        personInstances = instances
                        selectedPersonIndices = Set(instances.indices)
                    }
                    url = try FlowAIExportService.writeJSON(["detectedInstances": instances.count], name: "FLOW-Person-Instances")
                    summary = "\(instances.count) individual people detected. Choose the people to export."
                case .imageAesthetics:
                    guard #available(iOS 18.0, *) else { throw FlowVisionAdvancedError.modelUnavailable }
                    guard let firstImage else { throw FlowVisionEngineError.unsupportedImage }
                    let result = try await vision.analyzeImage(firstImage, modules: [.aesthetics])
                    url = try FlowAIExportService.writeJSON(result, name: "FLOW-Image-Aesthetics")
                    summary = "Image aesthetics score: \(result.aestheticsScore.map { String(format: "%.3f", $0) } ?? "unavailable")."
                case .documentScan:
                    guard !scannedPages.isEmpty else { throw FlowVisionEngineError.noFrames }
                    url = try createPDF(scannedPages)
                    summary = "\(scannedPages.count) scanned page(s) exported to PDF."
                case .liveText:
                    guard !liveRecognizedItems.isEmpty else { throw FlowVisionEngineError.noFrames }
                    url = try FlowAIExportService.writeJSON(liveRecognizedItems, name: "FLOW-Live-Text")
                    summary = "\(liveRecognizedItems.count) text or barcode item(s) captured."
                }
                let primarySource = needsVideo ? videoURL : firstSourceURL
                let secondarySource = tool == .customCoreML ? modelURL : (needsTwoImages ? secondSourceURL : nil)
                try await history.append(FlowAIActivityRecord(
                    toolID: "advanced.\(tool.id)",
                    toolName: tool.title,
                    sourceName: primarySource?.lastPathComponent ?? "Camera capture",
                    outputURL: url,
                    status: .completed,
                    sourceURL: primarySource,
                    secondarySourceURL: secondarySource
                ))
                await MainActor.run {
                    outputURL = url
                    outputText = summary
                    statusMessage = "Analysis complete. Source media was not changed."
                    isProcessing = false
                    onCompleted()
                }
            } catch {
                let primarySource = needsVideo ? videoURL : firstSourceURL
                let secondarySource = tool == .customCoreML ? modelURL : (needsTwoImages ? secondSourceURL : nil)
                try? await history.append(FlowAIActivityRecord(
                    toolID: "advanced.\(tool.id)",
                    toolName: tool.title,
                    sourceName: primarySource?.lastPathComponent ?? "Camera capture",
                    outputURL: nil,
                    status: error is CancellationError ? .cancelled : .failed,
                    message: error.localizedDescription,
                    sourceURL: primarySource,
                    secondarySourceURL: secondarySource
                ))
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isProcessing = false
                    onCompleted()
                }
            }
        }
    }

    private func exportSelectedPeople() {
        guard !selectedPersonIndices.isEmpty else { return }
        do {
            var urls: [URL] = []
            for index in selectedPersonIndices.sorted() where personInstances.indices.contains(index) {
                urls.append(try FlowAIExportService.writePNG(personInstances[index], name: "FLOW-Person-\(index + 1)"))
            }
            outputURL = urls.first
            outputText = "\(urls.count) selected person cutout(s) exported as transparent PNG files."
            statusMessage = "Selected people are ready to save, share or add to a project."
            Task {
                try? await history.append(FlowAIActivityRecord(
                    toolID: "advanced.personInstances",
                    toolName: "Choose a Person",
                    sourceName: firstSourceURL?.lastPathComponent ?? "Selected image",
                    outputURL: urls.first,
                    status: .completed,
                    sourceURL: firstSourceURL
                ))
                await MainActor.run { onCompleted() }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func createDocumentPDF(_ pages: [UIImage]) {
        do {
            let url = try createPDF(pages)
            outputURL = url
            outputText = "\(pages.count) scanned page(s) exported to PDF."
            statusMessage = "Document scan completed."
        } catch { errorMessage = error.localizedDescription }
    }

    private func createPDF(_ pages: [UIImage]) throws -> URL {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { context in
            for image in pages {
                context.beginPage()
                let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
            }
        }
        let url = try FlowAIExportService.outputDirectory().appendingPathComponent("FLOW-Document-\(UUID().uuidString).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private func outputActions(_ url: URL) -> some View {
        VStack(spacing: 8) {
            if ["png", "jpg", "jpeg", "heic", "tif", "tiff", "mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) {
                Button {
                    Task {
                        isSaving = true
                        do { try await FlowAIExportService.saveToPhotos(url); statusMessage = "Saved to Photos." }
                        catch { errorMessage = error.localizedDescription }
                        isSaving = false
                    }
                } label: {
                    Label("Save to Photos", systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42)
                        .background(FlowTheme.accent, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(FlowTheme.background)
                }
                .disabled(isSaving)
            }
            if url.pathExtension.lowercased() != "pdf" {
                Menu {
                    ForEach(projectStore.projects) { project in
                        Button(project.name) {
                            Task {
                                do {
                                    _ = try await projectStore.addGeneratedMedia(from: url, to: project)
                                    statusMessage = "Added to \(project.name)'s media bin. No timeline layer was created."
                                } catch { errorMessage = error.localizedDescription }
                            }
                        }
                    }
                } label: {
                    Label("Add result to a Project", systemImage: "square.stack.3d.up")
                        .font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42)
                        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(FlowTheme.primaryText)
                }
            }
            ShareLink(item: url) {
                Label("Share / Export", systemImage: "square.and.arrow.up")
                    .font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42)
                    .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(FlowTheme.primaryText)
            }
        }
    }

    @MainActor
    private func restoreSourceIfNeeded() async {
        guard let retryRecord else { return }
        do {
            guard let primary = try await history.sourceURL(for: retryRecord),
                  FileManager.default.fileExists(atPath: primary.path) else {
                errorMessage = "The original source is no longer available. Import it again to retry."
                return
            }
            if let rawTool = retryRecord.toolID.split(separator: ".").last,
               let restoredTool = FlowAIAdvancedTool(rawValue: String(rawTool)) {
                tool = restoredTool
            }
            if needsVideo {
                videoURL = primary
                firstSourceURL = primary
            } else {
                firstImage = UIImage(contentsOfFile: primary.path)
                firstSourceURL = primary
            }
            if let secondary = try await history.secondarySourceURL(for: retryRecord) {
                if tool == .customCoreML {
                    modelURL = secondary
                    secondSourceURL = secondary
                } else {
                    secondImage = UIImage(contentsOfFile: secondary.path)
                    secondSourceURL = secondary
                }
            }
            statusMessage = "Inputs restored from AI history. Run the tool to retry."
        } catch {
            errorMessage = "The original inputs could not be restored."
        }
    }

    private func clearResult() {
        outputURL = nil
        outputText = nil
        errorMessage = nil
        statusMessage = nil
        personInstances = []
        selectedPersonIndices = []
        opticalFlowVectors = []
        liveRecognizedItems = []
        scannedPages = []
    }
}

private struct FlowDocumentScannerView: UIViewControllerRepresentable {
    let onComplete: ([UIImage]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onComplete: onComplete) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onComplete: ([UIImage]) -> Void
        init(onComplete: @escaping ([UIImage]) -> Void) { self.onComplete = onComplete }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onComplete((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
            controller.dismiss(animated: true)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            controller.dismiss(animated: true)
        }
    }
}

@available(iOS 16.0, *)
private struct FlowLiveDataScannerView: UIViewControllerRepresentable {
    let onRecognized: ([String]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onRecognized: onRecognized) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.text(), .barcode()],
            qualityLevel: .balanced,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        DispatchQueue.main.async { try? controller.startScanning() }
        return controller
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onRecognized: ([String]) -> Void
        init(onRecognized: @escaping ([String]) -> Void) { self.onRecognized = onRecognized }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [DataScannerViewController.RecognizedItem], allItems: [DataScannerViewController.RecognizedItem]) { publish(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [DataScannerViewController.RecognizedItem], allItems: [DataScannerViewController.RecognizedItem]) { publish(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [DataScannerViewController.RecognizedItem], allItems: [DataScannerViewController.RecognizedItem]) { publish(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: DataScannerViewController.RecognizedItem) {
            let value: String?
            switch item {
            case .text(let text): value = text.transcript
            case .barcode(let barcode): value = barcode.payloadStringValue
            @unknown default: value = nil
            }
            if let value { UIPasteboard.general.string = value }
        }

        private func publish(_ items: [DataScannerViewController.RecognizedItem]) {
            let values = items.compactMap { item -> String? in
                switch item {
                case .text(let text): return text.transcript
                case .barcode(let barcode): return barcode.payloadStringValue
                @unknown default: return nil
                }
            }
            DispatchQueue.main.async { self.onRecognized(values) }
        }
    }
}


private struct FlowOpticalFlowPreview: View {
    let image: UIImage
    let vectors: [FlowVisionMotionVector]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MOTION VECTOR FIELD")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(FlowTheme.secondaryText)
            GeometryReader { geometry in
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    Canvas { context, size in
                        let maxX = Double(max(vectors.map(\.x).max() ?? 1, 1))
                        let maxY = Double(max(vectors.map(\.y).max() ?? 1, 1))
                        for vector in vectors {
                            let canvasWidth = Double(size.width)
                            let canvasHeight = Double(size.height)
                            let start = CGPoint(
                                x: CGFloat(Double(vector.x) / maxX * canvasWidth),
                                y: CGFloat(Double(vector.y) / maxY * canvasHeight)
                            )
                            let end = CGPoint(
                                x: start.x + CGFloat(vector.dx * canvasWidth / maxX * 0.6),
                                y: start.y + CGFloat(vector.dy * canvasHeight / maxY * 0.6)
                            )
                            var path = Path()
                            path.move(to: start)
                            path.addLine(to: end)
                            context.stroke(path, with: .color(FlowTheme.accent), lineWidth: 1.1)
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .aspectRatio(image.size.width / max(image.size.height, 1), contentMode: .fit)
            Text("\(vectors.count) sampled vectors. Longer lines indicate greater pixel displacement.")
                .font(.system(size: 8))
                .foregroundStyle(FlowTheme.secondaryText)
        }
        .padding(10)
        .background(FlowTheme.surface, in: RoundedRectangle(cornerRadius: 9))
    }
}


private struct FlowInteractiveTextImageView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.image = image
        let identity = ObjectIdentifier(image)
        guard context.coordinator.imageIdentity != identity else { return }
        context.coordinator.imageIdentity = identity
        context.coordinator.task?.cancel()
        context.coordinator.task = Task {
            let analyzer = ImageAnalyzer()
            let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
            do {
                let analysis = try await analyzer.analyze(image, configuration: configuration)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard context.coordinator.imageIdentity == identity else { return }
                    let interaction: ImageAnalysisInteraction
                    if let existing = context.coordinator.interaction {
                        interaction = existing
                    } else {
                        interaction = ImageAnalysisInteraction()
                        interaction.preferredInteractionTypes = .automatic
                        view.addInteraction(interaction)
                        context.coordinator.interaction = interaction
                    }
                    interaction.analysis = analysis
                }
            } catch {
                // VisionKit interaction remains unavailable for this image; the live scanner is still usable.
            }
        }
    }

    final class Coordinator {
        var imageIdentity: ObjectIdentifier?
        var interaction: ImageAnalysisInteraction?
        var task: Task<Void, Never>?
        deinit { task?.cancel() }
    }
}
