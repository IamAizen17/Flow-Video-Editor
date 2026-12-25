import Combine
import Darwin
import Dispatch
import Foundation
import os
import UIKit

enum MemoryCacheProfile: String, CaseIterable, Identifiable {
    case dynamic, conservative, balanced, performance, maximum
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    func baseBudgets(physicalMemory: UInt64, availableMemoryBytes: Int?) -> MemoryCacheBudgets {
        let mb = 1_024 * 1_024
        let selected: MemoryCacheProfile
        if self == .dynamic {
            let available = availableMemoryBytes ?? Int.max
            if available < 512 * mb || physicalMemory <= 4 * 1_024 * 1_024 * 1_024 { selected = .conservative }
            else if available < 1_536 * mb || physicalMemory <= 6 * 1_024 * 1_024 * 1_024 { selected = .balanced }
            else { selected = .performance }
        } else { selected = self }
        switch selected {
        case .dynamic: return .fallback(physicalMemory: physicalMemory)
        case .conservative: return MemoryCacheBudgets(previewFrameBytes: 40 * mb, decodedFrameBytes: 24 * mb, metalTextureBytes: 32 * mb)
        case .balanced: return MemoryCacheBudgets(previewFrameBytes: 72 * mb, decodedFrameBytes: 48 * mb, metalTextureBytes: 64 * mb)
        case .performance: return MemoryCacheBudgets(previewFrameBytes: 112 * mb, decodedFrameBytes: 80 * mb, metalTextureBytes: 112 * mb)
        case .maximum: return MemoryCacheBudgets(previewFrameBytes: 160 * mb, decodedFrameBytes: 112 * mb, metalTextureBytes: 160 * mb)
        }
    }
}

enum MemoryPressureLevel: String {
    case normal
    case warning
    case critical
}

struct MemoryCacheBudgets: Equatable {
    let previewFrameBytes: Int
    let decodedFrameBytes: Int
    let metalTextureBytes: Int

    static func fallback(physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> MemoryCacheBudgets {
        let lowMemoryDevice = physicalMemory <= 4 * 1_024 * 1_024 * 1_024
        return MemoryCacheBudgets(
            previewFrameBytes: lowMemoryDevice ? 40 * 1_024 * 1_024 : 72 * 1_024 * 1_024,
            decodedFrameBytes: lowMemoryDevice ? 24 * 1_024 * 1_024 : 48 * 1_024 * 1_024,
            metalTextureBytes: lowMemoryDevice ? 32 * 1_024 * 1_024 : 64 * 1_024 * 1_024
        )
    }

    static func live(
        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
        availableMemoryBytes: Int?,
        pressure: MemoryPressureLevel = .normal,
        profile: MemoryCacheProfile = .dynamic
    ) -> MemoryCacheBudgets {
        let base = profile.baseBudgets(physicalMemory: physicalMemory, availableMemoryBytes: availableMemoryBytes)
        // Available-memory samples are diagnostic signals, not a cache budget input.
        // Cache allocations themselves affect this value, so feeding it directly back
        // into budgets creates an unstable self-throttling loop.
        _ = availableMemoryBytes
        let pressureScale: Double
        switch pressure {
        case .normal: pressureScale = 1
        case .warning: pressureScale = 0.55
        case .critical: pressureScale = 0.25
        }
        let scale = pressureScale
        return MemoryCacheBudgets(
            previewFrameBytes: max(2 * 1_024 * 1_024, Int(Double(base.previewFrameBytes) * scale)),
            decodedFrameBytes: max(2 * 1_024 * 1_024, Int(Double(base.decodedFrameBytes) * scale)),
            metalTextureBytes: max(2 * 1_024 * 1_024, Int(Double(base.metalTextureBytes) * scale))
        )
    }
}

struct MemoryCacheUsage: Equatable {
    let previewFrameBytes: Int
    let decodedFrameBytes: Int
    let metalTextureBytes: Int

    var totalBytes: Int {
        previewFrameBytes + decodedFrameBytes + metalTextureBytes
    }

    static let zero = MemoryCacheUsage(previewFrameBytes: 0, decodedFrameBytes: 0, metalTextureBytes: 0)
}

struct MemoryPressureParticipant {
    let applyBudgets: @MainActor (MemoryCacheBudgets) -> Void
    let handleWarning: @MainActor () -> Void
    let handleCritical: @MainActor () -> Void
    let prepareForExport: @MainActor () -> Void
    let restoreAfterExport: @MainActor () -> Void
    let purgePreviewCaches: @MainActor () -> Void
    let purgeAllCaches: @MainActor () async -> Void
    let cacheUsage: @MainActor () -> MemoryCacheUsage
}

@MainActor
final class MemoryPressureMonitor: ObservableObject {
    static let shared = MemoryPressureMonitor()

    @Published private(set) var pressureLevel: MemoryPressureLevel = .normal
    @Published private(set) var availableMemoryBytes: Int?
    @Published private(set) var cacheUsage = MemoryCacheUsage.zero
    @Published private(set) var isPreparingForExport = false
    @Published private(set) var currentProfile: MemoryCacheProfile = MemoryCacheProfile(rawValue: UserDefaults.standard.string(forKey: "flow.performance.memoryProfile") ?? "dynamic") ?? .dynamic
    @Published private(set) var appResidentMemoryBytes = 0
    @Published private(set) var sessionPeakMemoryBytes = 0
    @Published private(set) var exportPeakMemoryBytes = 0
    @Published private(set) var diskCacheBytes: Int64 = 0
    @Published private(set) var memoryWarningCount = 0

    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var foregroundObserver: NSObjectProtocol?
    private var pressureRecoveryTask: Task<Void, Never>?
    private var participants: [UUID: MemoryPressureParticipant] = [:]
    private(set) var currentBudgets = MemoryCacheBudgets.fallback()

    private init() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        memoryPressureSource = source
        source.setEventHandler { [weak self, weak source] in
            guard let events = source?.data else { return }
            Task { @MainActor [weak self] in
                self?.receive(events)
            }
        }
        source.resume()
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshMemoryAvailability()
            }
        }
        refreshMemoryAvailability()
    }

    @discardableResult
    func register(_ participant: MemoryPressureParticipant) -> UUID {
        let id = UUID()
        participants[id] = participant
        participant.applyBudgets(currentBudgets)
        refreshMetrics()
        return id
    }

    func unregister(_ id: UUID?) {
        guard let id else { return }
        participants.removeValue(forKey: id)
        refreshMetrics()
    }

    func refreshMetrics() {
        sampleProcessMemory()
        let values = participants.values.map { $0.cacheUsage() }
        let updated = MemoryCacheUsage(
            previewFrameBytes: values.reduce(0) { $0 + $1.previewFrameBytes },
            decodedFrameBytes: values.reduce(0) { $0 + $1.decodedFrameBytes },
            metalTextureBytes: values.reduce(0) { $0 + $1.metalTextureBytes }
        )
        if cacheUsage != updated {
            cacheUsage = updated
        }
    }

    func refreshMemoryAvailability() {
        let updatedAvailable = Int(os_proc_available_memory())
        if availableMemoryBytes != updatedAvailable {
            availableMemoryBytes = updatedAvailable
        }
        if updatedAvailable >= 768 * 1_024 * 1_024, pressureLevel != .normal {
            pressureLevel = .normal
        }
        let updatedBudgets = MemoryCacheBudgets.live(
            availableMemoryBytes: updatedAvailable,
            pressure: pressureLevel,
            profile: currentProfile
        )
        if currentBudgets != updatedBudgets {
            currentBudgets = updatedBudgets
            applyCurrentBudgets()
        }
        refreshMetrics()
    }

    func refreshDiskCacheSize() async {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Flow", isDirectory: true)
        let bytes = await Task.detached(priority: .utility) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return Int64(0) }
            var total: Int64 = 0
            for case let url as URL in enumerator {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            return total
        }.value
        diskCacheBytes = bytes
    }

    private func sampleProcessMemory() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let resident = Int(info.resident_size)
        appResidentMemoryBytes = resident
        sessionPeakMemoryBytes = max(sessionPeakMemoryBytes, resident)
        if isPreparingForExport { exportPeakMemoryBytes = max(exportPeakMemoryBytes, resident) }
    }

    func setProfile(_ profile: MemoryCacheProfile) {
        guard currentProfile != profile else { return }
        currentProfile = profile
        UserDefaults.standard.set(profile.rawValue, forKey: "flow.performance.memoryProfile")
        refreshMemoryAvailability()
    }

    func prepareForExport() -> [UUID] {
        isPreparingForExport = true
        let ids = Array(participants.keys)
        for id in ids {
            participants[id]?.prepareForExport()
        }
        refreshMetrics()
        return ids
    }

    func restoreAfterExport(_ ids: [UUID]) {
        refreshMemoryAvailability()
        isPreparingForExport = false
        for id in ids {
            participants[id]?.restoreAfterExport()
        }
        refreshMetrics()
    }

    func handleUIKitMemoryWarning() {
        receive(.critical)
    }

    func purgePreviewCaches() {
        for participant in participants.values {
            participant.purgePreviewCaches()
        }
        refreshMetrics()
    }

    func purgeAllCaches() async {
        let activeParticipants = Array(participants.values)
        for participant in activeParticipants {
            await participant.purgeAllCaches()
        }
        refreshMetrics()
    }

    private func receive(_ events: DispatchSource.MemoryPressureEvent) {
        let level: MemoryPressureLevel
        if events.contains(.critical) {
            level = .critical
        } else if events.contains(.warning) {
            level = .warning
        } else {
            return
        }

        pressureLevel = level
        pressureRecoveryTask?.cancel()
        pressureRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.refreshMemoryAvailability()
            if self.pressureLevel != .normal {
                self.pressureRecoveryTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    guard let self, !Task.isCancelled else { return }
                    let available = Int(os_proc_available_memory())
                    if available >= 768 * 1_024 * 1_024 {
                        self.pressureLevel = .normal
                        self.refreshMemoryAvailability()
                    }
                }
            }
        }
        memoryWarningCount += 1
        availableMemoryBytes = Int(os_proc_available_memory())
        currentBudgets = .live(
            availableMemoryBytes: availableMemoryBytes,
            pressure: level,
            profile: currentProfile
        )
        applyCurrentBudgets()

        for participant in participants.values {
            if level == .critical {
                participant.handleCritical()
            } else {
                participant.handleWarning()
            }
        }
        refreshMetrics()
    }

    private func applyCurrentBudgets() {
        for participant in participants.values {
            participant.applyBudgets(currentBudgets)
        }
    }
}
