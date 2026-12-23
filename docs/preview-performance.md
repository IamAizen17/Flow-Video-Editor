# Preview pipeline performance contract

## Goal

Keep the composition preview responsive while preserving frame-accurate multi-layer output. Preview is a composition render, not a selected-media player. Every published frame must represent all active visual layers at the requested composition frame, in deterministic track order.

## Scheduling

- Playback permits one in-flight composition render. This prevents stale expensive frames from occupying the render budget while the playhead advances.
- Paused preview and scrubbing permit up to two in-flight renders.
- The pump retains one pending request and replaces it with the newest playhead frame. Intermediate pending frames are intentionally dropped. CI runs are isolated per commit and are not cancelled by later pushes, so an active validation run can finish while follow-up commits are audited.
- Each request carries a generation and sequence. Seek, composition changes, backgrounding and explicit invalidation advance the generation; stale work must not publish. Re-requesting a frame already in flight clears a different queued frame, because the active request will satisfy the latest playhead position.
- The playback clock derives the requested frame from CADisplayLink.targetTimestamp. Display refresh remains system-scheduled and best-effort.

## Live editing responsiveness

- Transform, effect, shape, text and keyframe edits submit a foreground composition-frame request immediately. The frame pump keeps its newest-pending-frame behavior so rapid updates do not queue an unbounded render backlog.
- Sequential pre-render remains a background cache-fill path and must not delay the first foreground frame for a changed property.
- Project persistence and composition-wide secondary work are debounced during continuous property changes. The editor flushes the latest project snapshot when closing the workspace or entering the background.
- Effect package manifests and shaders are catalogued once at app startup. Package-change notifications invalidate the shared catalog and synchronize an open Effects panel; opening/closing the panel must not reinstall or recompile an unchanged bundle set.

## Composition correctness

- TimelineFrameScheduler selects visible layers whose composition interval contains the requested frame.
- Segmented layers are inactive between clip intervals.
- Active layers are sorted by trackIndex, with a stable UUID tie-breaker.
- Each layer resolves its own clip source frame, playback rate, reverse/hold state and optional time-remap sample.
- The compositor blends all active visual layers, including effects, mattes, adjustment layers and nested compositions. Failed shape/text/precomposition/camera sources and missing or non-audio media sources invalidate the requested composite; audio-only, null and group lanes do not.
- A missing required visual source fails the composition render. Never replace a failed composition with an unlabelled raw source frame.

## Cache policy

- Memory cache is transient and budgeted. Memory warnings clear transient frame indexes and image objects.
- Disk preview frames are project-scoped under the app Caches directory. Closing an editor clears transient memory but preserves disk frames and allows already-started atomic writes to finish. The cache regression test asserts the frame is absent from memory after close before loading it back from disk.
- The operating system may purge Caches at any time. Cache files are optimization artifacts, never project data.
- Cache identity includes project/composition revision, render dimensions/quality, isolation state and effect/render-contract signatures.
- Playback reads exact in-memory composition frames first; it does not block the display path on JPEG disk reads.
- Background pre-render is speculative and must not feed its wall-clock duration into interactive Auto quality feedback.

## Adaptive quality

Auto starts with a device-memory-tiered render dimension and applies thermal caps. Foreground render duration is smoothed; 30 consecutive slow samples lower resolution, while 120 consecutive fast samples allow gradual recovery. A memory-pressure event may reduce quality immediately. These are conservative heuristics, not measured FPS guarantees.

## Verification

Simulator tests cover scheduler selection, overlapping-layer ordering, independent source-frame mapping, clip gaps, playback pump bounds, cache persistence and quality hysteresis. The CI workflow runs XcodeGen and xcodebuild test on an iOS Simulator. The first Preview-Patch run passed project validation and XcodeGen but failed Swift compilation because a stored-property initializer referenced covariant `Self`; this was corrected by using the concrete type and requires a fresh full run.

On physical devices, record:
- Presented FPS and dropped-frame ratio.
- Render latency P50/P95/P99.
- Cache hit/miss ratio for media and composition frames.
- Number of cancelled/stale render requests.
- Peak resident memory and tracked cache bytes.
- Thermal state and quality-tier transitions.

Test the minimum supported device class and iPhone 11 at 1080p with multiple overlapping video, image, shape, text, effect and precomposition layers. Do not claim 60 FPS without measured results.

## Current limitations

- The renderer still uses the existing Core Image composition path for final layer assembly. The GPU-first composition-target and pooled CVPixelBuffer/CVMetalTexture path is not complete.
- Physical-device profiling has not been completed by this automation session.
- PR #4 has a base-history conflict because its head contains the test-flight baseline while its base is main. Repository instructions prohibit retargeting; do not merge until the repository owner approves a history-resolution plan.


## Cache controls and playback scheduling follow-up

The persistent disk-cache switch gates disk frame reads and writes without disabling the in-memory frame cache. The idle-frame caching switch gates background pre-rendering. Foreground playback requests no longer cancel the current look-ahead task on every frame; look-ahead work runs at utility priority so foreground rendering can take precedence. A 1/16 preview uses a distinct cache identity matching its 67.5-pixel render target. Disk cache is intended for frame restoration and non-real-time preview, while playback consumes memory-resident frames.


## Latest follow-up: persistent cache controls and prefetch priority

The 1/16 preview scale was already calculated as 67.5 pixels on the long edge, but the two cache-variant builders did not include the 1/16 quality case. That caused the cache identity to use the default 540-pixel target even though the renderer requested 1/16 output. Both cache-variant paths now include the correct dimension, and 1/16 is exposed in the quality menu.

Persistent disk caching is now a real setting. When disabled, disk reads and writes are gated while memory frames remain available. When re-enabled, previously persisted frames can be restored. The idle-frame cache preference now gates background pre-render work. Foreground playback no longer cancels the current look-ahead task on every displayed frame; background look-ahead runs at utility priority. This is a scheduling correction, not a measured FPS guarantee.

The cache model follows the practical distinction documented by Adobe: RAM frames are the fast path for real-time playback, while disk frames are persistent reuse and non-real-time preview material. A disk cache setting alone cannot make a frame render faster than its source decode and composition work.


## Playback UI invalidation isolation

The display-link frame observer is now a dedicated zero-size child view rather than an observed-object modifier on the full editor root. It requests the next composition frame without forcing the entire workspace body to refresh. Rendered composition images and their frame identity/sequence live in `CompositionPreviewFrameStore`; only `EditorPreviewCanvas` observes those updates. `TimelinePanel`, the playback timecode and the scrubber observe `CompositionPlaybackState` directly, while the workspace's root `currentTime` is synchronized only when playback pauses. This reduces per-frame SwiftUI invalidation across unrelated panels and timeline controls.

The persistent disk-cache switch gates both media-frame and composition-frame disk reads/writes. Memory-resident frames remain available while disk caching is disabled. Timeline cache coverage excludes disk ranges while the switch is off. This is a structural optimization; device-level smoothness and dropped-frame measurements remain pending.


## In-place property-panel docking

The per-layer Transform, Appearance, Shape, Text and Graph presentations have moved from SwiftUI sheets into the bottom workspace overlay. The overlay replaces the selected-layer action grid or EditorToolDock, fills the workspace width, and uses the shared panel shell without system sheet chrome. New Project, Project Settings, Settings, export, media information and other app-level surfaces remain sheets.


## Preview request cancellation

The frame pump previously cancelled tasks but kept them in its in-flight dictionary until their async operations returned. A slow or non-cooperative render could therefore block the new generation after a seek, project change, or switch from paused two-request mode to playback single-flight mode. The pump now invalidates the generation, cancels old tasks, clears their scheduling bookkeeping immediately, and allows the newest generation to start. Stale tasks still carry the old generation token and cannot publish a valid frame. This prioritizes responsive recovery from stale work; the compositor still performs cancellation checks before publishing.


## Compiled animation tracks and unified compositor (2026-12-15)

The MTKView/Metal drawable presentation path and the monotonic frame-store sequence watermark remain intact. The preview still presents IOSurface-backed CVPixelBuffers through Core Image into the Metal drawable; stale sequence values are rejected by CompositionPreviewFrameStore, and the workspace additionally validates the preview-pump generation and current composition revision before publishing.

TimelineGraphEngine now exposes a bounded compiled-evaluator cache keyed by composition ID, composition revision, layer ID, property, fallback values and discrete/hold mode. The cached evaluator performs property filtering and canonical ordering once per cache miss, keeps its segment cursor behind a lock for concurrent preview/export use, and is reused for transform tracks, time remapping, built-in effect parameters, native and legacy package effect parameters, shape trim operators and text animators. A new composition revision retires entries from the previous revision for that composition. The explicit invalidation API can also evict one layer's tracks without clearing unrelated compositions. The cache is capped at 1,024 entries on devices with 4 GB RAM or less and 4,096 entries on higher-memory devices.

The UIImage render API now adapts the shared renderPreviewCIImage compositor instead of maintaining a second composition loop. The shared path owns layer ordering, transforms, effect evaluation, adjustment layers, mattes and blending. The explicit matte-solo exception from the prior UIImage path is retained in the shared path. Still-cache consumers convert the shared CIImage to UIImage only at the cache boundary. Export supplies an explicit render scale, output size, final texture quality and disables preview proxies; the explicit export scale takes precedence over the preview-quality setting. A regression test covers preview-quality independence when export dimensions are specified.

RenderRequestCoordinator now rejects requests from older revisions of the same project/composition. The frame store's monotonic sequence guard and the workspace preview-pump generation check remain the final publication barriers. Preview composition rendering remains bounded by the two-request pump; the decoder is actor-serialized with bounded reader sessions and decoded-frame memory; look-ahead prefetch is single-task; AVAssetImageGenerator instances are capped; proxy generation now has a single-flight permit.

Instruments signposts now separate composition layers, source decode, per-layer effects, adjustment-layer effects, transform/matte/blend composition, Core Image effect nodes, native/legacy Metal effect batches, pixel-buffer conversion and frame presentation. The render environment event records preview quality, thermal state and available memory. These events make per-layer and per-effect CPU/GPU cost measurable in Instruments; they are not a substitute for physical-device measurements.

New regression coverage verifies compiled evaluator reuse and revision/discrete-track separation, temporal/spatial Bezier parity, compiled time-remap parity, stale render revision rejection, nested precomposition cache identity and invalidation, pixel-level blend-mode and alpha/luma matte behavior, matte-source exclusion, adjustment ordering, hidden-group visibility and export-scale independence. The model currently exposes alpha/luma matte modes but no independent first-class mask stack; pixel-level blend/matte fixtures and mask-model coverage remain open.

Physical-device profiling is still required for frame presentation, dropped frames, resident memory, thermal behavior and sustained 1080p/60 FPS. Simulator results and synthetic effect microbenchmarks must not be reported as device qualification.
