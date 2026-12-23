# Timeline Model Ownership and Persistence

## Authoritative ownership

### Composition duration

- `TimelineComposition.contentExtentFrames` is derived from the maximum end frame of its layers and clips.
- `minimumDurationFrames` is an independent lower bound.
- `userDurationFrames` is an optional explicit user duration. A nil value means content-driven duration subject to the configured minimum.
- `durationFrames` is the persisted effective duration: the maximum of content extent, configured minimum and explicit user duration.
- For new projects and explicit settings changes, the root composition's explicit duration mirrors `EditorProject.duration`. Legacy compositions without a duration policy preserve their stored `durationFrames` as the explicit duration until the user changes it. Nested compositions default to content-driven duration.
- Recalculating content extent never overwrites the explicit user duration.

### Layer and clip placement

- `TimelineComposition.layers` owns layer order. `TimelineLayer.trackIndex` is the primary order key.
- Equal track indices are ordered by their existing serialized array position. UUID values are never used as track-order tie-breakers.
- A layer's `startFrame` and `durationFrames` own placement for non-clip layers and the envelope for clip-backed media layers.
- A media layer's `clips` array is authoritative for clip placement and source timing. `TimelineClip.startFrame`, `durationFrames`, `sourceStartFrame`, `sourceDurationFrames`, playback rate and remap state remain clip-owned.
- A clip's stored `trackIndex` is a mirror of its owning media layer's track index. It is normalized during root synchronization.
- `EditorProject.clips` is the compatibility mirror of root-composition media clips only. It is not the source of truth when a root media layer already has clips.

### Nested compositions

- A precomposition layer's `startFrame` is its offset in the parent composition's time space.
- Child layer and clip frame positions are local to the nested composition.
- `precompositionID` defines the parent-to-child composition edge.
- `parentLayerID` defines a layer hierarchy within one composition and must reference a layer in that same composition.
- `followsPrecompositionDuration` explicitly records whether a parent precomposition layer follows its child. Newly created and merged precomposition layers opt in; trimming a parent precomposition layer opts out.
- Legacy layers without this field use the prior-duration equality check as a migration fallback, preserving an explicitly shorter or longer parent trim.
- When a child composition's effective duration changes, only linked parent layers update. Their parent-time `startFrame` offset is never changed.

### Visual and audio track groups

- Visual and audio tracks retain their independent stored order.
- Audio tracks are normalized below visual tracks. Audio track indices may be negative; layer and clip constructors must not clamp them to zero.
- New visual tracks use the next unused index above existing tracks. New audio tracks use the next unused index below existing tracks.
- Reordering assigns unique indices in display order. Reconciliation does not renumber existing tracks unnecessarily.

## Mutation and persistence operations

- `TimelineGraphEngine.insertMediaClip` inserts a clip into the requested composition, reuses the composition's existing media layer when present, and keeps root compatibility clips synchronized.
- `TimelineGraphEngine.synchronizeRoot` reconciles root media layers and `EditorProject.clips`. Existing root layer placement and per-layer clips win; newly imported media receives collision-free tracks.
- `TimelineGraphEngine.invalidateCompositionsAndAncestors` recalculates affected durations child-first, propagates nested duration changes through parent offsets, and increments each affected composition revision once.
- `TimelineGraphEngine.removeTimelineLayers` batches selected-layer and media-reference removal before one ancestor invalidation.
- Root move, trim, reorder, split, clip-speed, duplicate and import commits synchronize the root and invalidate it once. Nested edits invalidate the nested composition and its ancestors once.

## Migration

- `EditorProject.timelineSchemaVersion == 0` denotes a project that has not completed timeline reconstruction.
- The first editor open reconstructs missing root clips from legacy media and saved layer clips, then persists schema version 1.
- Schema version 1 does not recreate a media layer that the user deliberately removed.
- Legacy compositions without `userDurationFrames` decode with their stored `durationFrames` preserved as the explicit duration. Newly encoded nil values remain nil, so nested content-driven duration is not accidentally converted to a fixed duration.

## Regression coverage

`FlowEditorTests/ProjectModelTests.swift` covers stable track allocation, authoritative root clip reconciliation, duplicate-index ordering, group track allocation, content/minimum/user duration, visual/audio reorder save-reopen, nested ordering and parent-child persistence, legacy migration, nested duration propagation, and atomic media/layer deletion.
