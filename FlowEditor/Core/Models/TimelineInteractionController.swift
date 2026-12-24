import Foundation

enum TimelineLayerSelection {
    static func rangeSelection(
        layerIDs: [UUID],
        anchorIndex: Int,
        targetIndex: Int,
        adding existing: Set<UUID> = []
    ) -> Set<UUID> {
        guard !layerIDs.isEmpty else { return existing }
        let anchor = min(max(anchorIndex, 0), layerIDs.count - 1)
        let target = min(max(targetIndex, 0), layerIDs.count - 1)
        return existing.union(layerIDs[min(anchor, target)...max(anchor, target)])
    }

    static func primarySelection(layerIDs: [UUID], selectedIDs: Set<UUID>, preferredID: UUID? = nil) -> UUID? {
        if let preferredID, selectedIDs.contains(preferredID), layerIDs.contains(preferredID) { return preferredID }
        return layerIDs.first(where: { selectedIDs.contains($0) })
    }
}

enum TimelineGestureOwner: String, CaseIterable, Equatable {
    case viewportPan
    case twoFingerPan
    case pinchZoom
    case rulerScrub
    case clipMove
    case trim
    case markerMove
    case trackReorder
    case rangeSelect
    case keyframeMove
    case verticalScroll
}

enum TimelineGesturePhase: Equatable {
    case idle
    case active
    case committed
    case cancelled
}

/// Enforces one mutating timeline gesture at a time and records its terminal phase.
struct TimelineInteractionController: Equatable {
    private(set) var owner: TimelineGestureOwner?
    private(set) var phase: TimelineGesturePhase = .idle

    @discardableResult
    mutating func begin(_ nextOwner: TimelineGestureOwner) -> Bool {
        guard owner == nil else { return owner == nextOwner }
        owner = nextOwner
        phase = .active
        FlowTimelineDiagnostics.event("GestureBegin", detail: nextOwner.rawValue)
        return true
    }

    @discardableResult
    mutating func commit(_ completedOwner: TimelineGestureOwner) -> Bool {
        guard owner == completedOwner else { return false }
        owner = nil
        phase = .committed
        FlowTimelineDiagnostics.event("GestureCommit", detail: completedOwner.rawValue)
        return true
    }

    @discardableResult
    mutating func cancel(_ cancelledOwner: TimelineGestureOwner) -> Bool {
        guard owner == cancelledOwner else { return false }
        owner = nil
        phase = .cancelled
        FlowTimelineDiagnostics.event("GestureCancel", detail: cancelledOwner.rawValue)
        return true
    }
}

/// Stores the pre-gesture value so a cancelled interaction can restore it exactly.
struct TimelineGestureTransaction<Value: Equatable>: Equatable {
    private(set) var originalValue: Value?
    private(set) var previewValue: Value?

    var isActive: Bool { originalValue != nil }

    mutating func begin(with value: Value) -> Bool {
        guard originalValue == nil else { return false }
        originalValue = value
        previewValue = value
        return true
    }

    mutating func updatePreview(_ value: Value) {
        guard originalValue != nil else { return }
        previewValue = value
    }

    mutating func commit() -> Value? {
        let result = previewValue
        originalValue = nil
        previewValue = nil
        return result
    }

    mutating func cancel() -> Value? {
        let result = originalValue
        originalValue = nil
        previewValue = nil
        return result
    }
}
