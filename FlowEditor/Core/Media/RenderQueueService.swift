import Combine
import Foundation
import UIKit

enum RenderQueueState: String, Codable, CaseIterable {
    case queued
    case rendering
    case done
    case failed
    case cancelled

    var title: String {
        switch self {
        case .queued: return "Queued"
        case .rendering: return "Rendering"
        case .done: return "Done"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    var isTerminal: Bool {
        self == .done || self == .failed || self == .cancelled
    }
}

struct RenderQueueJob: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let project: EditorProject
    let compositionID: UUID
    let settings: CompositionExportSettings
    let outputURL: URL
    let createdAt: Date
    var state: RenderQueueState
    var progress: Double
    var errorMessage: String?
    var photoSaveErrorMessage: String? = nil
    var photoSavedAt: Date? = nil
    var startedAt: Date?
    var finishedAt: Date?
    var progressUpdatedAt: Date? = nil
    var secondsPerProgressEMA: Double? = nil
    var elapsedSeconds: TimeInterval = 0
    var remainingSeconds: TimeInterval? = nil
}

@MainActor
final class RenderQueueService: ObservableObject {
    @Published private(set) var jobs: [RenderQueueJob] = []
    @Published private(set) var isPaused = false
    @Published private(set) var isWorking = false
    @Published private(set) var persistenceError: String?

    private struct Snapshot: Codable {
        var jobs: [RenderQueueJob]
        var isPaused: Bool
    }

    private let repository: ProjectRepository
    private let exportService: CompositionExportService
    private let queueFileURL: URL
    private let outputDirectory: URL
    private let automaticallyStarts: Bool
    private var workerTask: Task<Void, Never>?
    private var activeJobID: UUID?
    private var foregroundObserver: NSObjectProtocol?
    private var shouldResumeAfterBackgroundExpiration = false
    private var waitingForForeground = false

    init(
        repository: ProjectRepository = ProjectRepository(),
        exportService: CompositionExportService? = nil,
        queueFileURL: URL? = nil,
        outputDirectory: URL? = nil,
        automaticallyStarts: Bool = true
    ) {
        self.repository = repository
        self.exportService = exportService ?? CompositionExportService()
        self.automaticallyStarts = automaticallyStarts

        let supportDirectory = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory
        let appDirectory = supportDirectory.appendingPathComponent("Flow", isDirectory: true)
        self.queueFileURL = queueFileURL ?? appDirectory.appendingPathComponent("render-queue.json")
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.outputDirectory = outputDirectory ?? documentsDirectory.appendingPathComponent("Flow Renders", isDirectory: true)

        restore()
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resumeAfterBackgroundExpiration()
            }
        }
        if automaticallyStarts {
            startWorkerIfNeeded()
        }
    }

    @discardableResult
    func enqueue(
        project: EditorProject,
        compositionID: UUID,
        settings: CompositionExportSettings
    ) throws -> UUID {
        guard project.compositions.contains(where: { $0.id == compositionID }),
              settings.isValid else {
            throw CompositionExportError.invalidSettings
        }
        guard jobs.count < 50 else {
            throw CompositionExportError.writerSetupFailed("The render queue is limited to 50 jobs. Remove completed or cancelled jobs to continue.")
        }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let id = UUID()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safeName = project.name
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let baseName = safeName.isEmpty ? "Flow-Render" : safeName
        let outputURL = outputDirectory.appendingPathComponent("\(baseName)-\(id.uuidString).mp4")
        let job = RenderQueueJob(
            id: id,
            name: project.name,
            project: project,
            compositionID: compositionID,
            settings: settings,
            outputURL: outputURL,
            createdAt: Date(),
            state: .queued,
            progress: 0,
            errorMessage: nil,
            startedAt: nil,
            finishedAt: nil
        )
        jobs.append(job)
        persist()
        startWorkerIfNeeded()
        return id
    }

    func pauseAfterCurrentRender() {
        isPaused = true
        persist()
    }

    func resume() {
        waitingForForeground = false
        shouldResumeAfterBackgroundExpiration = false
        isPaused = false
        persist()
        startWorkerIfNeeded()
    }

    func cancel(_ jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }),
              !jobs[index].state.isTerminal else { return }
        jobs[index].state = .cancelled
        jobs[index].progress = 0
        jobs[index].finishedAt = Date()
        if activeJobID == jobID {
            exportService.cancel()
        } else {
            try? FileManager.default.removeItem(at: jobs[index].outputURL)
        }
        persist()
    }

    func retry(_ jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[index].state == .failed || jobs[index].state == .cancelled else { return }
        try? FileManager.default.removeItem(at: jobs[index].outputURL)
        jobs[index].state = .queued
        jobs[index].progress = 0
        jobs[index].errorMessage = nil
        jobs[index].startedAt = nil
        jobs[index].finishedAt = nil
        persist()
        resume()
    }

    func remove(_ jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[index].state.isTerminal,
              activeJobID != jobID else { return }
        jobs.remove(at: index)
        persist()
    }

    func move(_ jobID: UUID, to destinationIndex: Int) {
        guard let sourceIndex = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[sourceIndex].state == .queued else { return }
        let job = jobs.remove(at: sourceIndex)
        let queuedIndices = jobs.indices.filter { jobs[$0].state == .queued }
        let insertionIndex = destinationIndex >= jobs.count
            ? jobs.count
            : min(max(destinationIndex, queuedIndices.first ?? jobs.count), jobs.count)
        jobs.insert(job, at: insertionIndex)
        persist()
    }

    private func startWorkerIfNeeded() {
        guard automaticallyStarts, !isPaused, !waitingForForeground, workerTask == nil,
              jobs.contains(where: { $0.state == .queued }) else { return }
        workerTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.processQueue()
        }
    }

    private func processQueue() async {
        isWorking = true
        var processedJobIDs = Set<UUID>()
        defer {
            let processedJobs = jobs.filter { processedJobIDs.contains($0.id) }
            let hasPendingJobs = jobs.contains { $0.state == .queued || $0.state == .rendering }
            if !isPaused, !waitingForForeground, !hasPendingJobs {
                if processedJobs.contains(where: { $0.photoSaveErrorMessage != nil }) {
                    AppFeedbackCenter.shared.presentError("Render queue finished", "One or more videos could not be saved to Photos. Use Save to Photos on the completed queue item.")
                } else if processedJobs.contains(where: { $0.state == .failed }) {
                    AppFeedbackCenter.shared.presentError("Render queue finished with errors", "One or more queued renders failed. Review the render queue for details.")
                } else if processedJobs.contains(where: { $0.state == .done }) {
                    AppFeedbackCenter.shared.presentSuccess("Render queue complete", "All queued renders finished successfully.")
                }
            }
            isWorking = false
            activeJobID = nil
            workerTask = nil
            if !isPaused, jobs.contains(where: { $0.state == .queued }) {
                startWorkerIfNeeded()
            }
        }

        while !Task.isCancelled, !isPaused,
              let index = jobs.firstIndex(where: { $0.state == .queued }) {
            let jobID = jobs[index].id
            processedJobIDs.insert(jobID)
            activeJobID = jobID
            jobs[index].state = .rendering
            jobs[index].startedAt = Date()
            jobs[index].progressUpdatedAt = jobs[index].startedAt
            jobs[index].secondsPerProgressEMA = nil
            jobs[index].elapsedSeconds = 0
            jobs[index].remainingSeconds = nil
            jobs[index].progress = 0
            jobs[index].errorMessage = nil
            persist()

            do {
                let completedURL = try await exportService.export(
                    project: jobs[index].project,
                    compositionID: jobs[index].compositionID,
                    repository: repository,
                    outputURL: jobs[index].outputURL,
                    settings: jobs[index].settings,
                    onProgress: { [weak self] value in
                        self?.updateProgress(value, for: jobID)
                    },
                    framePacingNanoseconds: 12_000_000
                )
                if UserDefaults.standard.object(forKey: "flow.export.autoSaveToPhotos") as? Bool ?? true {
                    do {
                        try await VideoPhotoLibraryService.saveVideo(at: completedURL)
                        markPhotoSaved(jobID)
                    } catch {
                        recordPhotoSaveFailure(jobID, message: error.localizedDescription)
                    }
                }
                guard let currentIndex = jobs.firstIndex(where: { $0.id == jobID }) else { continue }
                if jobs[currentIndex].state != .cancelled {
                    jobs[currentIndex].state = .done
                    jobs[currentIndex].progress = 1
                    jobs[currentIndex].remainingSeconds = 0
                    jobs[currentIndex].finishedAt = Date()
                } else {
                    try? FileManager.default.removeItem(at: jobs[currentIndex].outputURL)
                }
            } catch {
                guard let currentIndex = jobs.firstIndex(where: { $0.id == jobID }) else { continue }
                if jobs[currentIndex].state != .cancelled {
                    if let exportError = error as? CompositionExportError,
                       case .backgroundTimeExpired = exportError {
                        jobs[currentIndex].state = .queued
                        jobs[currentIndex].progress = 0
                        jobs[currentIndex].startedAt = nil
                        jobs[currentIndex].finishedAt = nil
                        jobs[currentIndex].progressUpdatedAt = nil
                        jobs[currentIndex].secondsPerProgressEMA = nil
                        jobs[currentIndex].elapsedSeconds = 0
                        jobs[currentIndex].remainingSeconds = nil
                        jobs[currentIndex].errorMessage = "iOS background time expired. This render will resume when Flow becomes active."
                        waitingForForeground = true
                        shouldResumeAfterBackgroundExpiration = !isPaused
                    } else {
                        if let exportError = error as? CompositionExportError,
                           case .exportCancelled = exportError {
                            jobs[currentIndex].state = .cancelled
                        } else {
                            jobs[currentIndex].state = .failed
                        }
                        jobs[currentIndex].errorMessage = error.localizedDescription
                        jobs[currentIndex].finishedAt = Date()
                    }
                }
                try? FileManager.default.removeItem(at: jobs[currentIndex].outputURL)
            }

            activeJobID = nil
            persist()
        }
    }

    func markPhotoSaved(_ jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].photoSavedAt = Date()
        jobs[index].photoSaveErrorMessage = nil
        persist()
    }

    private func recordPhotoSaveFailure(_ jobID: UUID, message: String) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].photoSaveErrorMessage = message
        persist()
    }

    private func resumeAfterBackgroundExpiration() {
        guard shouldResumeAfterBackgroundExpiration else { return }
        waitingForForeground = false
        shouldResumeAfterBackgroundExpiration = false
        resume()
    }

    private func updateProgress(_ progress: Double, for jobID: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[index].state == .rendering else { return }
        let now = Date()
        let nextProgress = min(max(progress.isFinite ? progress : 0, 0), 1)
        if nextProgress > jobs[index].progress,
           let previousUpdate = jobs[index].progressUpdatedAt {
            let delta = nextProgress - jobs[index].progress
            let sample = now.timeIntervalSince(previousUpdate) / delta
            if sample.isFinite, sample > 0 {
                jobs[index].secondsPerProgressEMA = jobs[index].secondsPerProgressEMA
                    .map { $0 * 0.75 + sample * 0.25 } ?? sample
            }
        }
        jobs[index].progress = nextProgress
        jobs[index].progressUpdatedAt = now
        jobs[index].elapsedSeconds = jobs[index].startedAt.map { max(now.timeIntervalSince($0), 0) } ?? 0
        jobs[index].remainingSeconds = jobs[index].secondsPerProgressEMA.map {
            max($0 * (1 - nextProgress), 0)
        }
    }

    private func restore() {
        guard FileManager.default.fileExists(atPath: queueFileURL.path) else { return }
        do {
            let data = try Data(contentsOf: queueFileURL)
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            jobs = snapshot.jobs
            isPaused = snapshot.isPaused
        } catch {
            let quarantineURL = queueFileURL.appendingPathExtension("corrupt")
            try? FileManager.default.moveItem(at: queueFileURL, to: quarantineURL)
            persistenceError = "Saved render queue is unreadable and was preserved for recovery: \(error.localizedDescription)"
            return
        }
        var recoveredInterruptedJob = false
        for index in jobs.indices where jobs[index].state == .rendering {
            jobs[index].state = .queued
            jobs[index].progress = 0
            jobs[index].startedAt = nil
            jobs[index].progressUpdatedAt = nil
            jobs[index].secondsPerProgressEMA = nil
            jobs[index].elapsedSeconds = 0
            jobs[index].remainingSeconds = nil
            jobs[index].errorMessage = nil
            try? FileManager.default.removeItem(at: jobs[index].outputURL)
            recoveredInterruptedJob = true
        }
        if recoveredInterruptedJob { persist() }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: queueFileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let snapshot = Snapshot(jobs: jobs, isPaused: isPaused)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: queueFileURL, options: .atomic)
            persistenceError = nil
        } catch {
            persistenceError = error.localizedDescription
        }
    }
}
