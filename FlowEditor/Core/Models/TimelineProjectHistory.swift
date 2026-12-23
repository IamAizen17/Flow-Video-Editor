import Foundation

struct TimelineProjectHistoryMemoryReport: Equatable {
    let undoSnapshotCount: Int
    let redoSnapshotCount: Int
    let estimatedSerializedBytes: Int
    let largestSnapshotBytes: Int
}

struct TimelineProjectHistory {
    private(set) var undoSnapshots: [EditorProject] = []
    private(set) var redoSnapshots: [EditorProject] = []

    private let maximumSnapshotCount = 60

    var canUndo: Bool { !undoSnapshots.isEmpty }
    var canRedo: Bool { !redoSnapshots.isEmpty }

    mutating func record(_ project: EditorProject) {
        guard undoSnapshots.last != project else { return }
        appendBounded(project, to: &undoSnapshots)
        redoSnapshots.removeAll(keepingCapacity: true)
    }

    mutating func recordTransaction(before: EditorProject, after: EditorProject) {
        guard before != after else { return }
        record(before)
    }

    mutating func undo(current: EditorProject) -> EditorProject? {
        guard let snapshot = undoSnapshots.popLast() else { return nil }
        if redoSnapshots.last != current {
            appendBounded(current, to: &redoSnapshots)
        }
        return snapshot
    }

    mutating func redo(current: EditorProject) -> EditorProject? {
        guard let snapshot = redoSnapshots.popLast() else { return nil }
        if undoSnapshots.last != current {
            appendBounded(current, to: &undoSnapshots)
        }
        return snapshot
    }

    mutating func reset() {
        undoSnapshots.removeAll(keepingCapacity: false)
        redoSnapshots.removeAll(keepingCapacity: false)
    }

    /// Diagnostic serialized-size estimate. This measures retained project payload size,
    /// not Swift heap usage or copy-on-write page sharing.
    func memoryReport() throws -> TimelineProjectHistoryMemoryReport {
        let encoder = JSONEncoder()
        var totalBytes = 0
        var largestSnapshotBytes = 0
        for snapshot in undoSnapshots + redoSnapshots {
            let byteCount = try encoder.encode(snapshot).count
            totalBytes += byteCount
            largestSnapshotBytes = max(largestSnapshotBytes, byteCount)
        }
        return TimelineProjectHistoryMemoryReport(
            undoSnapshotCount: undoSnapshots.count,
            redoSnapshotCount: redoSnapshots.count,
            estimatedSerializedBytes: totalBytes,
            largestSnapshotBytes: largestSnapshotBytes
        )
    }

    private func appendBounded(_ project: EditorProject, to snapshots: inout [EditorProject]) {
        snapshots.append(project)
        if snapshots.count > maximumSnapshotCount {
            snapshots.removeFirst(snapshots.count - maximumSnapshotCount)
        }
    }
}
