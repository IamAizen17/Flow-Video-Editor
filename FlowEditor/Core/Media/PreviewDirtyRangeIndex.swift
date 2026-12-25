import Foundation

struct PreviewDirtyRange: Equatable {
    let frames: Range<Int>
    let affectedLayerIDs: Set<UUID>
}

@MainActor
final class PreviewDirtyRangeIndex {
    private var rangesByComposition: [UUID: [PreviewDirtyRange]] = [:]

    func markDirty(
        compositionID: UUID,
        frames: Range<Int>,
        affectedLayerIDs: Set<UUID> = []
    ) {
        let lower = max(frames.lowerBound, 0)
        let upper = max(frames.upperBound, lower)
        guard lower < upper else { return }

        var pending = PreviewDirtyRange(
            frames: lower..<upper,
            affectedLayerIDs: affectedLayerIDs
        )
        var retained: [PreviewDirtyRange] = []
        for existing in rangesByComposition[compositionID] ?? [] {
            let overlapsOrTouches = existing.frames.lowerBound <= pending.frames.upperBound &&
                pending.frames.lowerBound <= existing.frames.upperBound
            if overlapsOrTouches {
                pending = PreviewDirtyRange(
                    frames: min(existing.frames.lowerBound, pending.frames.lowerBound)
                        ..< max(existing.frames.upperBound, pending.frames.upperBound),
                    affectedLayerIDs: existing.affectedLayerIDs.union(pending.affectedLayerIDs)
                )
            } else {
                retained.append(existing)
            }
        }
        retained.append(pending)
        rangesByComposition[compositionID] = retained.sorted {
            $0.frames.lowerBound < $1.frames.lowerBound
        }
    }

    func ranges(for compositionID: UUID) -> [PreviewDirtyRange] {
        rangesByComposition[compositionID] ?? []
    }

    func consume(for compositionID: UUID) -> [PreviewDirtyRange] {
        rangesByComposition.removeValue(forKey: compositionID) ?? []
    }

    func clear() {
        rangesByComposition.removeAll()
    }
}
