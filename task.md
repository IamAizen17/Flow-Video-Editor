# FLOW Editor UI Rebuild

> **Scope:** Rebuild the in-editor experience around the Alight Motion research in Motive. This plan covers the editing workspace and its editing surfaces. It does not include Blurr research, Home/Projects redesign, or unrelated engine rewrites.
>
> **Platform:** iOS 17+ and iPadOS 17+.
> **Implementation:** SwiftUI with the existing Flow project model, renderer, timeline, audio, effects, persistence, undo/redo, and export services.
> **Design direction:** Alight Motion's layer-first mobile workflow and observable interaction patterns, expressed through Flow's own visual identity and native components.
> **Rule:** Match documented behaviour. Where the research does not establish exact dimensions or gestures, capture the current reference app before deciding. Never invent parity.
>
> **Status:** P0 workspace has been device-tested and accepted by the user. P1 implementation is in progress. P2 implementation is substantially complete, with simulator verification still pending. P3 implementation is active by explicit user direction while the P2 verification gate remains open; P3 does not imply P2 is closed.

**Checklist states:** [ ] not started; [~] implemented, verification pending; [x] verified.

---

## Non-negotiable implementation rules

1. Keep the editor touch-first. Do not compress a desktop layout onto iPhone.
2. The composition preview must be centred, preserve its aspect ratio, and use roughly 30% less vertical space than the previous layout baseline. Give the recovered space to the timeline. Confirm the result on actual simulator sizes rather than relying on a single fixed height.
3. During playback, keep the playhead visually fixed at the centre while the ruler, clips, keyframes, markers, and waveforms move underneath it. Manual pan/scrub must temporarily take control without fighting auto-follow.
4. Use one authoritative timebase and one viewport transform for ruler, clips, keyframes, markers, waveforms, snapping, and Graph Editor.
5. Every enabled control must invoke a real model/engine operation. Do not ship decorative controls, placeholder panels, fake effect previews, or UI-only edits.
6. All edits must use the existing semantic mutation/undo path, autosave correctly, and survive project close/reopen.
7. Preserve existing engine and public interfaces unless an audited defect requires a deliberate change.
8. All gestures must have explicit ownership, cancellation, and commit semantics. One continuous drag should produce one undo operation.
9. Keep the selected layer, playhead, timeline zoom/scroll, preview zoom/pan, and active composition stable while navigating contextual panels.
10. Verify compact iPhone, large iPhone, iPad portrait, and iPad landscape. No clipped controls, horizontal overflow, or unusable preview/timeline allocation.
11. Add accessibility identifiers and meaningful labels to all primary editor controls.
12. Update this file as work is completed. A task is complete only with implementation evidence and relevant passing tests.

## Priority and completion policy

- **P0:** Workspace geometry, visual system, state architecture, preview, transport, and timeline shell.
- **P1:** Timeline gestures, playback-follow, layer/clip editing, snapping, and layer actions.
- **P2:** Move & Transform, property lanes, keyframes, and animation controls.
- **P3:** Graph Editor and easing/curve editing.
- **P4:** Effects browser, effect stack, parameter editing, and compositing controls.
- **P5:** Layer types, groups, parenting, camera/null objects, and reusable elements.
- **P6:** Shape, text, drawing, masks, and advanced visual properties.
- **P7:** Project settings, media/audio workflows, export surfaces, and production polish.
- **P8:** Cross-device visual regression, accessibility, performance, and release verification.

A priority closes only when its completion gate is satisfied. A passing compile alone does not close a UI or interaction task.

## Preview pipeline stabilization gate (blocks P4)

> **Status:** Audit completed against `efe95ac12529f7cfbbc13cbf89a5af691cf48190`. Implementation and verification have not started. P4 must remain blocked until this gate is closed. Findings disproved by source inspection must not be implemented as assumed defects: the rotated-reader path already applies `preferredTransform`, and effect package passes already batch into one command buffer with one wait per chain.

### PP.1 Instrumentation and baseline

- [ ] **FLOW-PP-001** Add cache-tier hit/miss, producer lead, render duration, dropped-frame, cache-byte, budget, thermal, process-memory, and decoder-session metrics.
- [ ] **FLOW-PP-002** Add signposts for cache lookup, decode, produce, composite, present, and idle fill with composition/frame identity.
- [ ] **FLOW-PP-003** Add cache-removal reason counters and a debug HUD toggle.
- [ ] **FLOW-PP-004** Capture cold-cache, warm-cache, playback, idle-fill, scrub, export, and memory-pressure baselines.

### PP.2 Cache and memory budget

- [ ] **FLOW-PP-005** Replace count-limited decoded-image storage with typed `FrameKey` identity and explicit byte accounting.
- [ ] **FLOW-PP-006** Remove retention-window pruning from ordinary pre-render and scrub paths; retain frames until budget or explicit dirty-range eviction.
- [ ] **FLOW-PP-007** Introduce one `PreviewMemoryBudget` owner based on physical RAM/device class, with emergency headroom and timed recovery.
- [ ] **FLOW-PP-008** Replace memory-warning full clears with ordered tier eviction; preserve disk-backed and unaffected entries.
- [ ] **FLOW-PP-009** Add metadata-only `contains`, O(1) coverage snapshots, bounded disk storage, and LRU segment eviction.
- [ ] **FLOW-PP-010** Make export park/release cache memory and restore the cache budget without losing reusable disk-backed frames.
- [ ] **FLOW-PP-011** Remove hot-path regex/string-key construction and stale NSCache accounting/index entries.

### PP.3 Decoder and playback producer

- [ ] **FLOW-PP-012** Keep sequential decoding for rotated media and add regression tests proving transform correctness; do not add a generator fallback for orientation alone.
- [ ] **FLOW-PP-013** Move source-time mapping to presentation timestamps and rational timebase handling, including 29.97 fps and VFR.
- [ ] **FLOW-PP-014** Add one strictly sequential look-ahead playback producer and make display a passive cache consumer.
- [ ] **FLOW-PP-015** Cache foreground frames rendered during playback in the hot tier; persist to warm/disk tiers only under the defined policy.
- [ ] **FLOW-PP-016** Add pre-roll, producer resynchronization, loop reuse, frame dropping and adaptive quality independent of cache identity.
- [ ] **FLOW-PP-017** Add `PreviewIdleCacheFiller` with a 350 ms idle delay, playhead-to-end then wrap ordering, cancellation/pause conditions, and no scrub pruning.
- [ ] **FLOW-PP-018** Verify decoder-session arbitration under concurrent scrub, playback and idle-fill workloads; serialize access to each sequential reader.

### PP.4 Compositor and render path

- [ ] **FLOW-PP-019** Return and cache IOSurface-backed pixel buffers through preview composition; remove UIImage/CGImage round trips from the preview hot path.
- [ ] **FLOW-PP-020** Fetch independent layer source frames concurrently, then composite in deterministic layer order.
- [ ] **FLOW-PP-021** Move shape/text rasterization off the main actor, use content fingerprints, and rasterize tight bounds where visual semantics allow.
- [ ] **FLOW-PP-022** Audit effect-chain command-buffer boundaries and color-space handling with GPU captures; preserve the existing one-wait-per-package-chain batching unless measurements identify a real boundary cost.
- [ ] **FLOW-PP-023** Share CIContext and decoder ownership where safe; account decoder, raster and Metal allocations in the single budget.

### PP.5 Dirty-range invalidation and acceptance

- [ ] **FLOW-PP-024** Add per-layer content fingerprints and dirty intervals, including affected higher compositing layers and nested composition parents.
- [ ] **FLOW-PP-025** Make cache variants stable across Auto preview-quality changes; invalidate only affected frame ranges after edits.
- [ ] **FLOW-PP-026** Add unit tests for budgets, interval coverage, metadata contains, dirty-range eviction, cache persistence, pressure recovery, export restoration and producer sequencing.
- [ ] **FLOW-PP-027** Add UI/performance tests for idle fill, cached playback, cold playback, scrubbing and cache coverage.
- [ ] **FLOW-PP-028** Validate on iPhone 12 and iPhone 15 Pro with Instruments, thermal states, memory warnings and jetsam monitoring.

### Preview pipeline completion gate

- [ ] Idle caching fills at least 30 seconds at 540p without pruning on scrub.
- [ ] Cached playback runs for 60 seconds with zero dropped frames in the measured cached range.
- [ ] Cold playback never blocks the UI; producer lead and dropped frames are measured.
- [ ] Playback-rendered frames are reused on the second loop.
- [ ] Memory warnings do not empty all cache tiers; filling resumes after recovery.
- [ ] Auto quality changes do not invalidate cache entries.
- [ ] Export output and performance remain unchanged.
- [ ] iPhone 12 and iPhone 15 Pro acceptance measurements are attached and reviewed.


---

# P0 - Workspace foundation and layout

## P0.1 Baseline and reference contract

- [x] **FLOW-P0-001** Inventory the current editor view hierarchy, state owners, timeline model, renderer entry points, project mutation path, undo/redo, autosave, and navigation.
- [x] **FLOW-P0-002** Map every relevant Alight Motion reference in `Motive-Video-Editor/docs/research/ALIGHT_MOTION.md` and `ALIGHT_MOTION_UI_ATLAS.md` to a Flow screen or interaction in `docs/EDITOR-ALIGHT-MOTION-MAP.md`.
- [x] **FLOW-P0-003** Record which behaviours are documented, which require a current-device capture, and which cannot be supported by the existing engine in `docs/EDITOR-ALIGHT-MOTION-MAP.md`.
- [~] **FLOW-P0-004** Capture Flow baseline screenshots on compact iPhone, large iPhone, and iPad in portrait/landscape. Include empty timeline, populated timeline, selected layer, playback, and open panel states.
- [~] **FLOW-P0-005** Define editor layout tokens: safe-area policy, top bar, preview region, transport strip, ruler, layer row, tool rail, panel, spacing, typography, icon and hit-target sizes.

## P0.2 Workspace geometry and preview

- [~] **FLOW-P0-006** Rebuild the workspace layout with explicit regions for top bar, preview, transport, timeline, and contextual editing surface.
- [~] **FLOW-P0-007** Reduce the composition preview region by approximately 30% from the previous baseline and centre the composition both horizontally and vertically within its available region.
- [~] **FLOW-P0-008** Allocate the recovered vertical space to the timeline; ensure useful ruler height, layer-row height, and visible track count on compact iPhones.
- [~] **FLOW-P0-009** Preserve the composition's exact aspect ratio at every device size; never stretch the rendered frame to fill the preview.
- [~] **FLOW-P0-010** Implement Fit, Fill, and 100% preview commands as distinct operations.
- [~] **FLOW-P0-011** Implement preview pan/zoom as presentation state, separate from layer transforms.
- [~] **FLOW-P0-012** Implement explicit preview navigation mode and deterministic gesture arbitration between canvas navigation and selected-layer manipulation.
- [~] **FLOW-P0-013** Keep selection bounds, transform handles, guides, and overlays outside the rendered/exported image.
- [~] **FLOW-P0-014** Verify preview resize/orientation changes cannot publish stale frames or reset the active composition.

## P0.3 Toolbar and transport

- [~] **FLOW-P0-015** Rebuild the top toolbar hierarchy and responsive title treatment.
- [~] **FLOW-P0-016** Replace boxed/rectangular Undo and Redo treatments with compact icon controls matching the editor's visual language.
- [~] **FLOW-P0-017** Audit every control in the transport row: icon, hit target, enabled state, accessibility label, action, and spacing.
- [~] **FLOW-P0-018** Connect Undo/Redo availability to the active project's actual history state.
- [~] **FLOW-P0-019** Connect play/pause, frame stepping, timecode, and marker actions to the authoritative playback clock and project timebase.
- [~] **FLOW-P0-020** Ensure transport controls remain reachable and do not steal timeline gesture input.

## P0.4 Timeline shell and ruler

- [~] **FLOW-P0-021** Rebuild the timeline header and ruler with legible major/minor ticks, labels, frame-aware spacing, and stable baselines.
- [~] **FLOW-P0-022** Implement ruler density that adapts to zoom without label collisions or sudden interval changes.
- [~] **FLOW-P0-023** Use consistent marker shapes, colour semantics, stems, and hit targets; align markers to exact project frames.
- [~] **FLOW-P0-024** Align ruler, clips, keyframes, markers, waveform, cache strip, and playhead through one shared transform.
- [~] **FLOW-P0-025** Keep layer headers and their corresponding timeline lanes vertically aligned during scroll and resize.
- [~] **FLOW-P0-026** Virtualize offscreen rows and expensive lane content.
- [~] **FLOW-P0-027** Implement compact and expanded timeline modes without losing scroll, zoom, selection, or playhead state.

## P0.5 State and verification

- [~] **FLOW-P0-028** Establish one canonical editor presentation state for selected layer/clip, playhead, active tool/panel, preview viewport, timeline viewport, and transient gesture.
- [~] **FLOW-P0-029** Keep temporary workspace state separate from serialized project content.
- [~] **FLOW-P0-030** Preserve editor context through panel open/close, app background/foreground, and project switching.
- [~] **FLOW-P0-031** Add stable accessibility identifiers for toolbar, preview, transport, ruler, tracks, clips, and panel entry points.
- [~] **FLOW-P0-032** Add unit/UI tests for layout breakpoints, preview aspect ratio, state preservation, and primary control actions.
- [~] **FLOW-P0-033** Capture and compare before/after simulator screenshots at all supported device classes.

### P0 completion gate

- [ ] Preview is approximately 30% smaller than the previous baseline, centred, and aspect-correct.
- [ ] Timeline receives the recovered space and exposes materially more useful track content on iPhone.
- [ ] Toolbar/transport are compact, unboxed where specified, accessible, and functional.
- [ ] Ruler and marker geometry are frame-accurate and collision-free.
- [ ] Playback, preview, and timeline use one clock and shared coordinate transform.
- [ ] No state loss or layout overflow across iPhone/iPad orientations.
- [ ] Relevant CI tests pass and simulator screenshots are reviewed.

---

# P1 - Timeline interaction and layer editing

> **P1 implementation status:** P1.1–P1.3 are in the implementation-pending-verification state. Existing timeline playback-follow, scrubbing, pan/pinch, frame/timecode navigation, fit-range, marker editing, clip/track commands, snapping, and gesture transactions were audited and retained. Two-finger pan now has its own gesture owner and cancellation snapshot. Marker dragging, undoable marker create/edit/delete/paste, and shared project-snapshot rollback for interrupted clip, trim, marker, reorder, and keyframe gestures are implemented. Explicit gesture transactions now bypass the history debounce so a long drag remains one undo record; app interruption cancels and restores an active gesture. The shared Flow button system, neutral slate surfaces, electric-blue accent, and editor-wide pressed feedback are being rolled out as P1.4. Per the current user instruction, automated tests and simulator runs are intentionally deferred until all P1 implementation and visual redesign tasks are implemented. Do not mark P1 complete before that verification pass.

## P1.1 Playback and navigation

- [~] **FLOW-P1-001** Implement fixed-centre playhead playback: move timeline content underneath the stationary playhead.
- [~] **FLOW-P1-002** Define playback-follow transitions for play, pause, resume, end-of-composition, buffering, and app interruption.
- [~] **FLOW-P1-003** Suspend auto-follow during direct user pan/zoom and resume according to a deterministic policy.
- [~] **FLOW-P1-004** Implement frame-accurate ruler tap and drag scrubbing.
- [~] **FLOW-P1-005** Implement horizontal timeline pan with composition-duration bounds, edge-aware auto-scroll, and bounded inertial settling.
- [~] **FLOW-P1-006** Implement pinch zoom around the gesture centroid while preserving the time under the fingers and clamping the visible range to composition bounds.
- [~] **FLOW-P1-007** Implement two-finger timeline navigation where supported by the reference.
- [~] **FLOW-P1-008** Implement frame stepping and validated direct timecode/frame entry.
- [~] **FLOW-P1-009** Implement fit composition and fit selected range.
- [~] **FLOW-P1-010** Implement markers: add, select with persistent visual state, rename, drag-move with frame snapping and edge auto-scroll, delete, copy/paste, and navigate. Marker create/edit/delete/paste now record project-history transactions.

## P1.2 Clips and tracks

- [~] **FLOW-P1-011** Implement stable layer/clip selection and deselection.
- [~] **FLOW-P1-012** Implement multi-selection with explicit supported-operation rules.
- [~] **FLOW-P1-013** Implement clip move with frame snapping, clear insertion feedback, and duration-bounded edge auto-scroll; refresh the preview and persist/rebuild the audio mix once on commit.
- [~] **FLOW-P1-014** Implement independent left/right trim handles, frame-accurate edge auto-scroll, and source in/out preservation; defer project persistence and audio-mix rebuild until the drag commits.
- [~] **FLOW-P1-015** Implement split at playhead without destructive source modification.
- [~] **FLOW-P1-016** Implement duplicate, delete, rename, and reorder.
- [~] **FLOW-P1-017** Implement layer visibility, lock, solo/isolate, mute, and audio state independently.
- [~] **FLOW-P1-018** Implement track expand/collapse and property-lane expansion.
- [~] **FLOW-P1-019** Implement snapping to frame grid, clip edges, playhead, markers, and keyframes with screen-space thresholds.
- [~] **FLOW-P1-020** Implement contextual layer menu with type-appropriate actions.
- [~] **FLOW-P1-021** Implement copy/paste for layers and clips with stable ID remapping and asset references.
- [~] **FLOW-P1-022** Ensure all operations use semantic commands, undo/redo, and autosave.

## P1.3 Gesture correctness

- [~] **FLOW-P1-023** Define gesture priority for ruler scrub, timeline pan, pinch, marker drag, clip drag, trim, keyframe drag, layer reorder, and vertical scroll.
- [~] **FLOW-P1-024** Make each gesture transactional: begin, preview, commit, cancel.
- [~] **FLOW-P1-025** Ensure one drag produces one undo record and cancellation restores the exact initial project snapshot and viewport state through shared history and viewport transactions.
- [ ] **FLOW-P1-026** Add tests for competing gestures, edge auto-scroll, snapping, cancellation, and frame-rate edge cases.

## P1.4 Editor-wide visual and control redesign

- [~] **FLOW-P1-027** Establish electric-blue default accent and reconcile all editor design documentation with the approved Flow visual identity.
- [~] **FLOW-P1-028** Create shared button interaction styling for primary, secondary, icon, selected, destructive, disabled, and pressed states, including reusable FlowActionButton and FlowCompactIconButton components.
- [~] **FLOW-P1-029** Migrate the editor toolbar, transport, timeline, dock, layer actions, track disclosure, multi-selection, transform, shared property panels, project settings, shape/text, graph, effects, presets, speed and advanced panels to shared pressed feedback; FlowActionButton is used for shape apply/cancel, preset save/apply and vector-path creation; the workspace supplies shared pressed feedback and Flow tint to nested controls and menus. Intentionally bordered controls retain their native outline treatment; final isolated-control and focus-state audit remains.
- [~] **FLOW-P1-030** Refresh timeline clip surfaces, selected outlines, trim handles, layer hierarchy labels, disclosure controls, snap feedback, and selected marker states; remaining gesture affordances still require redesign.
- [~] **FLOW-P1-031** Standardize shared control pressed feedback, neutral dark-slate surfaces, clip typography, surface hierarchy, borders, and corner radii; property action/tab controls and trackpad fine mode now expose stable accessibility labels, values and identifiers; complete cross-device typography/spacing and focus/accessibility audit remains.
- [ ] **FLOW-P1-032** Recreate all applicable supplied editor references at device-relative proportions without copying protected artwork or weakening Flow's identity. Exact 1:1 spacing, ordering and transition parity still require current-version Alight Motion device captures as documented in the reference contract.
- [ ] **FLOW-P1-033** Remove inconsistent one-off button treatments and verify every visible control is functional or explicitly unavailable.

### P1 completion gate

- [ ] The playhead remains fixed at viewport centre during playback while timeline content scrolls.
- [ ] Manual gestures never fight playback-follow.
- [ ] Clip move, trim, split, reorder, and selection are frame-accurate and undoable.
- [ ] Project save/reopen preserves all timeline edits.

---

# P2 - Move & Transform and keyframes

> **P2 implementation status:** The transform workspace and its existing trackpad/numeric controls are retained. Preview bounds now use the compositor's transform matrix and support direct move, scale, and rotation handles with anchor-aware composition snapping guides. The preview callback delegates to the shared `TimelineTransformMutation` service and groups each gesture into one history transaction. Transform-panel drags, numeric commits, property reset/paste, scale modes, keyframe actions, and Graph Editor keyframe/handle drags also use explicit history transaction boundaries. Graph Editor and timeline copy/paste share the same tested offset/collision policy, and graph edits persist on apply; external transform/keyframe updates keep panel readouts and anchor feedback synchronized. The timeline's existing property-specific lanes now feed selection back into the active layer/property state. Keyframes carry a persisted value-kind tag with a typed value adapter while preserving the legacy numeric-component payload. Regression coverage has been added for geometry, shared mutation policy, auto-key baseline preservation for direct edits and first manual key insertion, value-kind migration, lane ordering, segment easing, nested parent-space transform inversion, and a serialized-project/compositor/history undo-redo round trip. Preview handles convert resolved world transforms back into local layer space and reject singular parent scales. Preview and export both evaluate through `TimelineFrameCompositor`; the serialized-project regression test verifies the same transform at frames 0 and 24. The remaining P2 gate is the iOS Simulator build/test run.

- [x] **FLOW-P2-001** Implement a dedicated Move & Transform editing surface rather than a generic settings list.
- [x] **FLOW-P2-002** Provide position X/Y (and Z only for supported 3D objects), scale, rotation, and anchor/pivot controls. Z remains explicitly unavailable because the current transform/compositor is 2D.
- [x] **FLOW-P2-003** Provide direct-manipulation touch surface and numeric entry backed by the same property mutation API.
- [x] **FLOW-P2-004** Implement transform handles and snapping guides in the preview.
- [x] **FLOW-P2-005** Implement property-specific timeline lanes with keyframe markers and current-property distinction.
- [x] **FLOW-P2-006** Add, move, delete, copy, paste, and multi-select keyframes.
- [x] **FLOW-P2-007** Implement auto-key policy and clear visual states for keyed, interpolated, and static values.
- [x] **FLOW-P2-008** Store typed keyframe values and deterministic interpolation in the project model.
- [x] **FLOW-P2-009** Support per-segment interpolation data and independent easing for adjacent keyframe pairs.
- [x] **FLOW-P2-010** Ensure property edits update preview, timeline, history, persistence, and export consistently.
- [~] **FLOW-P2-011** Add tests for transform coordinate conversion, keyframe editing, serialization, and undo/redo.

### P2 completion gate

- [ ] Transform gestures and numeric controls edit the same property values.
- [ ] Keyframe lanes remain aligned with the main timeline.
- [ ] Keyframe edits survive save/reopen and render correctly at arbitrary frames.

---

# P3 - Easing Curve Editor

> **P3 implementation status:** The previous 2,034-line multi-mode Graph Editor was replaced with a dedicated Easing Curve editor. Easing Curve is the only graph surface in this phase; value and speed graphs are intentionally excluded. The editor is hosted inside the existing Move & Transform panel for the transform-rail entry point; the standalone workspace entry point uses the same panel dimensions. Neither entry point is full-screen. It binds directly to the layer's canonical keyframe array and edits the selected property segment, supports scalar/vector dimensions and shared spatial-path progress, constrained Bézier handles, engine-defined easing presets, curve clipboard operations, segment navigation, overshoot-aware handle bounds, arbitrated pan/pinch/fit controls, and preview/history callbacks. Core Easing Curve implementation and targeted regression coverage are in place; execution and simulator verification are pending. Every existing animated property lane now exposes a direct Easing Curve entry point. The remaining property-control audit must ensure every value-editable property can create and remove keyframes, not only properties that already have keyframes. Elastic Steps is not exposed because the current engine has no Elastic Steps evaluator.

- [~] **FLOW-P3-001** Replace the legacy graph surface with a dedicated Easing Curve editor tied to the selected property channel.
- [~] **FLOW-P3-002** Make Easing Curve the only graph mode in this phase; value and speed graphs are intentionally deferred.
- [~] **FLOW-P3-003** Implement draggable outgoing/incoming Bézier handles with bounded hit targets and ordered time handles.
- [~] **FLOW-P3-004** Implement engine-backed easing presets and per-segment curve editing.
- [~] **FLOW-P3-005** Expose engine-defined Bounce, Elastic, Back, Spring, Cyclic, Random, Steps, Hold, and Linear presets. Elastic Steps remains unavailable until its evaluator exists.
- [~] **FLOW-P3-006** Implement overshoot-aware curve bounds and constrain custom handles unless overshoot is enabled; preserve the engine's defined preset output.
- [~] **FLOW-P3-007** Implement segment-level copy, paste, and paste-to-all while preserving outgoing and incoming tangent data.
- [~] **FLOW-P3-008** Implement curve pan, pinch zoom, fit/reset, segment navigation, and isolated handle dragging.
- [~] **FLOW-P3-009** Preserve property/segment selection and shared curve viewport state while entering/leaving either Easing Curve entry point.
- [~] **FLOW-P3-010** Add deterministic curve evaluation, serialization, gesture arbitration, and UI interaction tests; execution and simulator verification are pending.
- [~] **FLOW-P3-011** Expose Easing Curve directly from every animated property lane, preserving that property's selected keyframes and routing edits through the shared layer keyframe model. Audit all editable property controls for consistent keyframe creation/removal, including properties that do not yet have a lane.

### P3 completion gate

- [ ] Easing Curve edits modify the same keyframes used by the timeline/property inspector.
- [ ] Per-segment curves render consistently in preview and export.
- [ ] Gesture navigation and tangent editing do not conflict.
- [ ] Compact iPhone layout remains the same size as Move & Transform and does not become a full-screen presentation.

---

# P4 - Effects and compositing

- [ ] **FLOW-P4-001** Implement searchable, categorized Effects Browser for the effects actually supported by Flow's engine.
- [ ] **FLOW-P4-002** Add effect result name, concise description, category, and supported preview/details affordance.
- [ ] **FLOW-P4-003** Add an effect as a real versioned engine node with schema defaults and one undo operation.
- [ ] **FLOW-P4-004** Implement ordered effect stack with enable/bypass, expand/collapse, reorder, duplicate, copy, paste, reset, and remove.
- [ ] **FLOW-P4-005** Generate parameter controls from typed schemas: scalar, integer, boolean, enum, colour, vector, gradient, path, and curve.
- [ ] **FLOW-P4-006** Connect animatable effect parameters to property channels and keyframe lanes.
- [ ] **FLOW-P4-007** Implement stack-level copy/paste while preserving parameter values, keyframes, and version metadata.
- [ ] **FLOW-P4-008** Implement blend mode categories and opacity as separate controls.
- [ ] **FLOW-P4-009** Define and test alpha/premultiplication semantics for supported blend and mask operations.
- [ ] **FLOW-P4-010** Expose only effects with real preview/export implementations; accurately disable or explain unsupported effects.
- [ ] **FLOW-P4-011** Add render invalidation, dependency, ordering, and effect serialization tests.

### P4 completion gate

- [ ] Browser add, parameter edit, bypass, reorder, copy/paste, and remove all mutate the actual effect graph.
- [ ] Preview and export produce consistent results.
- [ ] Unsupported effects never appear functional.

---

# P5 - Layer system, groups, parenting, camera and Elements

- [ ] **FLOW-P5-001** Audit supported layer types and expose a typed Add Layer surface.
- [ ] **FLOW-P5-002** Implement image, video, audio, text, shape, group, and other supported layer insertion paths.
- [ ] **FLOW-P5-003** Implement group/ungroup while preserving world transforms and timeline timing.
- [ ] **FLOW-P5-004** Implement parent/unparent with cycle prevention and maintain-world-transform compensation.
- [ ] **FLOW-P5-005** Implement Null/control layers that affect transforms but produce no rendered pixels.
- [ ] **FLOW-P5-006** Implement Camera layers and Active Camera preview only if the renderer supports camera evaluation.
- [ ] **FLOW-P5-007** Separate layer stacking order from parent hierarchy.
- [ ] **FLOW-P5-008** Implement reusable Elements/library assets separately from ordinary groups.
- [ ] **FLOW-P5-009** Implement Element instances and source update propagation only with a persistent source-link model.
- [ ] **FLOW-P5-010** Add model, graph validation, rendering, persistence, and UI tests.

### P5 completion gate

- [ ] Grouping and parenting preserve transforms and remain undoable.
- [ ] Parent graphs are acyclic and stable across save/reopen.
- [ ] Camera, Null, and Element controls are shown only when backed by real engine support.

---

# P6 - Shape, text, drawing, masks

- [ ] **FLOW-P6-001** Implement shape insertion and shape-specific properties.
- [ ] **FLOW-P6-002** Implement fill, stroke, border, corner radius, gradients, and supported vector paths.
- [ ] **FLOW-P6-003** Implement text content, typography, alignment, spacing, font selection, and text layout controls.
- [ ] **FLOW-P6-004** Implement drawing/brush input with pressure support only where device and engine support it.
- [ ] **FLOW-P6-005** Implement mask creation, mode, inversion, feathering, and path editing where renderer support exists.
- [ ] **FLOW-P6-006** Implement copy/paste and reset for shape/text style properties.
- [ ] **FLOW-P6-007** Add font/resource fallback and missing-font behaviour.
- [ ] **FLOW-P6-008** Test rendered output, serialization, undo/redo, and accessibility.

### P6 completion gate

- [ ] Shape/text/drawing controls are type-specific and functional.
- [ ] Masks and vector operations match renderer semantics.
- [ ] No UI-only properties are saved as if they affect rendering.

---

# P7 - Project, media, audio and export workflow

- [ ] **FLOW-P7-001** Align project settings UI with supported canvas dimensions, frame rates, duration, background, and colour space.
- [ ] **FLOW-P7-002** Implement media import states, progress, cancellation, unsupported-file errors, and relinking.
- [ ] **FLOW-P7-003** Implement audio layer controls, waveform display, gain, pan, mute, fades, and source extraction where supported.
- [ ] **FLOW-P7-004** Preserve audio/video sync under scrubbing, playback, variable-frame-rate media, and export.
- [ ] **FLOW-P7-005** Implement export configuration for the formats and settings the engine actually supports.
- [ ] **FLOW-P7-006** Implement export preflight, progress, cancellation, completion, failure, and retry states.
- [ ] **FLOW-P7-007** Ensure preview quality reductions never silently lower export quality.
- [ ] **FLOW-P7-008** Implement project package backup/import only if archive validation and asset relinking are supported.
- [ ] **FLOW-P7-009** Add end-to-end import/edit/save/reopen/export regression tests.

### P7 completion gate

- [ ] Import and export are recoverable and accurately report errors.
- [ ] Audio remains synchronized.
- [ ] Export settings map to real encoder capabilities.

---

# P8 - Quality, accessibility and release

- [ ] **FLOW-P8-001** Verify all editor surfaces on compact/large iPhone and iPad portrait/landscape.
- [ ] **FLOW-P8-002** Verify dark/light appearance, Dynamic Type constraints, VoiceOver labels, and keyboard/trackpad navigation on iPad.
- [ ] **FLOW-P8-003** Profile timeline rendering with large layer counts, long durations, thumbnails, waveforms, and keyframes.
- [ ] **FLOW-P8-004** Profile preview playback with expensive effects and confirm adaptive preview does not affect export.
- [ ] **FLOW-P8-005** Add visual regression snapshots for core editing states.
- [ ] **FLOW-P8-006** Run all unit, UI, simulator, and archive/IPA workflows.
- [ ] **FLOW-P8-007** Resolve every failing validator/test/build job and document any intentionally skipped device-only check.
- [ ] **FLOW-P8-008** Review final diff for unrelated changes, dead code, placeholder controls, and regressions.

### Release gate

- [ ] All priority gates P0-P7 are satisfied or remaining unsupported features are explicitly documented and disabled.
- [ ] CI test and IPA workflows pass from the same commit.
- [ ] Simulator visual review is complete.
- [ ] No known critical editor interaction or data-loss regression remains.

---

### 2026-12-25 - P3 Easing Curve rebuild

- Fixed the Swift syntax error in the Easing Curve header that caused Build iOS IPA #59 to stop during source validation before archive.
- Added a per-property Easing Curve action to every existing animated property lane. The action selects that property's complete keyframe set and opens the same compact editor, using the shared layer-keyframe mutation path. Kept the property-lane label column at its existing 148-point total width by allocating 124 points to the label and 24 to the graph action.
- Added FLOW-P3-011 to track the remaining cross-inspector audit for keyframe creation/removal on every value-editable property. Existing animated lanes are now directly graph-editable; the full property-control audit is not yet claimed complete.

- Replaced the legacy multi-mode Graph Editor implementation with a purpose-built Easing Curve editor. Value and speed graphs are removed from the current UI by design.
- Moved the transform-rail Easing Curve editor into the existing Move & Transform panel host. It now uses the same panel bounds instead of opening a full-screen sheet. The standalone workspace Graph Editor path also uses the exact Move & Transform panel height.
- Added segment selection/navigation, scalar/vector channel selection, constrained outgoing/incoming Bézier handles, spatial progress editing, engine-backed presets, overshoot-aware editing bounds, curve copy/paste/paste-all, and curve pan/pinch/fit controls.
- Connected live preview, semantic history transaction callbacks, property selection, and apply/close behavior to the existing Move & Transform mutation path.
- Kept Elastic Steps unavailable because no evaluator exists in the current engine. No unsupported interpolation behavior was invented.
- Per user instruction, all P3 implementation work was completed before beginning the test pass. Targeted deterministic-evaluation, serialization, gesture-ownership, rollback, and compact-panel UI tests are now authored. CI execution and simulator visual verification remain pending; the completion gate is not closed.

### 2026-12-25 - P3 implementation pass complete; verification queued

- Added deterministic preset sampling, custom scalar Bézier serialization/evaluation, spatial progress serialization/evaluation, compiled evaluator parity across serialized segments, overshoot preset behavior, curve clipboard mutation, gesture ownership, and gesture-cancellation rollback regression tests.
- Extended the editor workspace UI test to open Easing Curve from both entry points, add a second keyframe, apply an engine-backed preset, return to the host, and assert the graph panel uses the exact same dimensions as Move & Transform rather than a full-screen sheet. Preview and export share TimelineFrameCompositor's compiled TimelineGraphEngine evaluator; a serialized-segment regression test now checks that compiled path against direct evaluation.
- Added stable accessibility identifiers for the Graph entry point and the empty-state Add Keyframe action.
- Changed the editor to bind directly to the layer's canonical keyframe array, preventing stale duplicate state when external keyframe updates arrive. Spatial handle edits now use the engine's shared spatial progress evaluator. Curve zoom, two-axis pan, overshoot range and selected dimension are host-bound so they survive leaving and reopening either Graph Editor entry point.
- Back and Done both commit the current curve before returning to Move & Transform. Curve clipboard paste preserves incoming/outgoing tangent values and makes pasted handles independent from neighboring auto-handle modes.
- Removed the obsolete transform-overlay test file that referenced deleted geometry APIs; equivalent current-API coverage remains in TimelineTransformOverlayGeometryTests, including invalid dimensions. Fixed an ambiguous CGFloat NaN/infinity fixture discovered in the previous simulator run.
- The implementation pass is complete. The post-implementation test and simulator verification pass is now authorized; no P3 completion claim is made until it passes.

## Execution log
### 2026-12-25 - Graph Editor outgoing handle interaction correction

- Raised Bézier handles above the curve stroke and expanded each touch target to 44 points while retaining the compact visible handle.
- Replaced the named-coordinate drag read with a stable local drag origin plus translation, preventing the outgoing handle from being mapped through a mismatched coordinate space as it moves.
- Exposed editable controls for Linear, Ease In, Ease Out and Ease In-Out presets using their standard cubic control points; the first manual edit converts that segment to custom Bézier metadata. Non-cubic advanced presets remain engine-defined.
- Added accessibility identifiers for both handles and a UI regression that drags the outgoing handle and asserts that its position changes.
- Simulator test execution and visual verification are pending; P3 remains open until those checks pass.


### 2026-12-24 - New plan established

- Replaced the previous workspace-only checklist with this end-to-end editor UI execution plan.
- Research scope is limited to Alight Motion documents in Motive's `docs/research/` and the related timeline/screen/effects specifications.
- Existing workspace/timeline commit `737007cb5907ea72d9a15d8d123e7615ad79e848` is treated as unverified baseline work until CI and device review complete.
- Next action: verify that baseline workflow, inspect current workspace/timeline implementation, then continue P0 before advancing to P1.

### 2026-12-24 - First timeline interaction correction

- Updated `TimelinePanel` so playback frame updates no longer force `.centered` follow mode. Playback start still enables centred follow; manual pan/zoom can now turn follow off without being overridden on the next frame.
- Updated playhead positioning to use the fixed centre only while centred-follow is active. When the user manually takes control, the playhead is positioned from the actual shared viewport transform.
- Added `testManualPanSuspendsCenteredPlaybackFollowUntilExplicitlyResumed` to verify that manual pan remains authoritative until the user explicitly resumes centred follow.
- CI verification is pending for commit `94f33a99c588510ceafd3e1b4a97a8812cbab179`. The previous run was cancelled by a newer push; no passing test result is claimed.

### 2026-12-24 - Workspace space allocation correction

- Increased the compact workspace timeline allocation to 40% of available workspace height (up from the previous 31-34% pass) and raised the timeline cap so it does not truncate the intended allocation on common iPhone heights.
- Based on the previous 19% allocation and the fixed transport/header chrome, this targets approximately 30% less preview height on common phone viewport sizes. The actual visual acceptance remains open until simulator captures are reviewed.
- P0 layout tasks remain unchecked pending device screenshots and CI verification.


### 2026-12-24 - P0 responsive workspace implementation

- Added `EditorWorkspaceLayoutMetrics` as a pure layout-budget model. The compact workspace now targets 40% timeline height without the previous 220-point iPhone cap, and clamps the timeline against the minimum preview and fixed chrome.
- Added layout regression tests for the 30% preview reduction target, compact landscape sizing, orientation/height clamping, and non-finite inputs.
- Reduced preview canvas vertical inset from 28 to 8 points, hardened invalid aspect/zoom inputs, and clipped the canvas to its preview bounds.
- Added stable accessibility identifiers for the preview, ruler, resize handle, Undo/Redo, playback and frame-step controls.
- Updated the resize component to clamp its current height when either minimum or maximum constraints change.
- Source audit confirmed that playback start enables centered follow, frame updates respect the model's follow mode, and timeline pan disables follow. Existing project history, autosave and render services remain the authoritative mutation/persistence paths.
- CI run #243 for the previous code head is still pending and has not produced jobs/results. The newest commits will trigger a newer run; no passing test result is claimed.
- P0 layout and interaction acceptance remains open until simulator builds/tests and device-size screenshot review pass.

### 2026-12-24 - Dock overlap found during P0 audit

- Found a second layout defect: the bottom tool/layer dock was drawn as a floating overlay over the timeline, while the height calculation subtracted a fixed 58 points from the outer GeometryReader. This made the actual usable timeline height dependent on the dock type and could obscure track rows.
- Moved the dock into the workspace's vertical stack and placed the compact workspace inside an inner GeometryReader. The layout now measures the actual remaining height after the active header and dock; the dock's intrinsic height is reserved rather than guessed.
- Kept contextual property panels as overlays and retained the dock's layout footprint while those panels are open, preventing the timeline/preview from jumping when an inspector opens.
- Updated design documentation to describe the measured workspace contract. CI run #248 for the preceding source head is pending; the latest documentation commit will trigger a fresh run. Simulator evidence is still outstanding.


### 2026-12-24 - P0 layout tokens and preview geometry tests

- Centralized timeline ruler, layer row, label column, reorder grip, transport, resize-handle and timeline-header dimensions in the editor layout metrics.
- Extracted aspect-fit composition sizing into `EditorPreviewCanvasMetrics` so portrait/landscape fit, zoom bounds and invalid geometry can be tested without rendering SwiftUI.
- Added stable identifiers for the transport row, timeline header and bottom dock.
- Added preview geometry regression coverage for portrait and landscape aspect ratios, zoom scaling and invalid dimensions.
- P0 remains open pending the active Simulator workflow and screenshot review.


### 2026-12-24 - P0 preview scale modes

- Added distinct Fit, Fill and 100% preview modes. Fill uses aspect-fill and is clipped to the preview viewport; 100% maps composition pixels to display points using the current display scale.
- Double-tapping the preview resets it to 100%; the composition-view menu exposes the three modes and independent zoom presets.
- Added regression tests for fill cropping geometry and actual-pixel display sizing. Simulator visual verification remains pending.


### 2026-12-24 - P0 preview navigation

- Added a dedicated Preview Navigation mode, available only when no layer is selected. It keeps preview pan state separate from layer transforms and disables navigation while anchor/path editing overlays are active.
- Added bounded pan so the canvas cannot be dragged beyond its available overflow; Fit mode resets pan, and double-tap resets to 100% with a centred canvas.
- Added tests for pan bounds, fit-mode pan suppression and non-finite gesture values. Gesture arbitration remains subject to simulator/device review.


### 2026-12-24 - P0 source inventory and reference map

- Completed the source inventory for editor presentation, preview, playback clock, timeline viewport/gestures, semantic mutation/history, persistence and rendering boundaries.
- Added `docs/EDITOR-ALIGHT-MOTION-MAP.md` to map Alight Motion workflows to Flow views/services and separate source-confirmed behavior from device-capture requirements and unsupported engine features.
- Marked P0-001 through P0-003 complete based on the source inventory and committed reference map. Visual parity and device verification remain open.
- Switched the vertical track list to `LazyVStack` so offscreen track rows are not eagerly laid out; added stable identifiers for the track list and timeline panel.
- Added workspace-header accessibility identification. Simulator verification remains pending.


### 2026-12-24 - P0 short-height layout and accessibility audit

- Added a short-workspace layout tier for landscape phone heights. It preserves a 48-point preview minimum and a 64-point timeline minimum while keeping the transport, resize handle and timeline header within the measured vertical budget.
- Added regression coverage for a 214-point workspace so the timeline ruler and preview remain within the available height without overflow.
- Completed stable accessibility identifiers for the main editor header, transport controls, preview modes/navigation, timecode, timeline size mode, ruler, track list, timeline panel and bottom dock.
- Audited the compositor blend-mode implementation and corrected stale architecture documentation: the eight declared TimelineBlendMode values are connected; broader mode parity remains unverified.
- Updated timeline design documentation to distinguish implemented frame-snapped editing and in-session undo/redo from the remaining advanced ripple and persistent-history work.
- P0 still requires a passing simulator workflow and screenshot review across compact/large iPhone and iPad orientations.


### 2026-12-24 - P0 simulator UI coverage and CI correction

- Added an XCUITest target with portrait/landscape workspace geometry assertions and screenshot attachments for empty composition, selected shape layer, playback and Move & Transform inspector states.
- Updated the simulator workflow to run the UI regression suite on a compact/standard iPhone, a large iPhone and an iPad when those simulators are available. The xcresult artifact retains the screenshots.
- Changed workflow concurrency to use a unique group per run so a new push does not replace an active or queued test run. This allows implementation to continue while earlier test runs execute.
- The first completed simulator attempt failed to compile because shorthand .nan, .infinity and .zero literals in the new preview tests were ambiguous. Replaced them with explicit CGFloat.nan, CGFloat.infinity, Double.infinity and CGSize.zero. The corrected commit has a new test run queued.
- P0 screenshot tasks remain open until the current UI tests pass and their simulator captures are reviewed.


### 2026-12-24 - P0 implementation progress

- Marked implemented P0 work as verification-pending rather than complete. P0.015 (top-toolbar hierarchy redesign) remains unstarted.
- Added shared layout tokens for transport widths, hit targets, timeline markers/track controls and the tool dock; existing FlowTheme and FlowSpacing remain the typography/spacing foundations.
- Kept the playhead centred during playback pinch-zoom by zooming around the playhead and restoring centred follow mode. Manual pan still pauses playback and takes control.
- Added accessible ruler/playhead elements and a UI assertion that the playhead aligns with the ruler centre during playback.
- Added a regression test for extreme preview scale inputs and fixed ambiguous numeric literals found by the first simulator compile.
- Latest Test Run #308: the project-specification and workflow YAML/shell validation job passed. The iOS Simulator build/test job is queued; no simulator pass is claimed yet.


### 2026-12-24 - P0 layout assertions expanded

- Expanded the XCUITest layout gate to assert horizontal screen bounds, header/preview separation, composition centring, timeline minimum height, and no vertical overlap in portrait and landscape.
- The playback screenshot state now checks that the playhead aligns with the ruler lane centre.
- The test adds a shape layer, opens/closes Move & Transform, and switches Compact/Expanded/Compact to verify selection survives contextual panel and workspace-mode changes.
- Added cleanup to restore simulator orientation even when a UI assertion fails.
- Test Run #321 passed project/XcodeGen/workflow validation. Its iOS Simulator build/test job remains queued.


### Reference gate: P0.015 top toolbar

- The top toolbar hierarchy remains open pending a current Alight Motion device capture. The Alight Motion UI Atlas confirms structural regions but explicitly warns that exact toolbar coordinates and spacing vary by version/device and must not be inferred from marketing images. The existing Flow header is retained until a valid reference capture is available.


### 2026-12-24 - P0.2 adaptive preview reduction

- Changed the default compact/expanded workspace allocation to calculate its timeline height against the previous 19% timeline baseline and target a 30% preview-height reduction.
- The calculation respects the device-height-specific preview and timeline minimums, and it leaves an explicitly resized timeline untouched. Very short workspaces remain constrained by the minimum preview needed to keep the composition usable.
- Added regression coverage across 400, 500, 620, 700, 900, and 1,100-point workspace heights to verify the target reduction and minimum-size constraints.
- The user confirmed the current IPA builds and runs. The new adaptive allocation still requires the updated CI test run and visual review before P0.2 can be marked verified.


### 2026-12-24 - P0.2 preview gesture ownership

- Unified preview pan, pinch-zoom, and double-tap reset behind one gesture policy. Canvas navigation now requires the explicit Preview Navigation mode, is disabled when preview scale is locked, and yields while anchor-point or motion-path editing overlays are active.
- Changed magnification to a simultaneous gesture so preview navigation does not take exclusive ownership from content-specific gestures.
- Added unit coverage for navigation-mode, scale-lock, and editing-overlay arbitration.
- The new simulator workflow is still pending; no test pass is claimed yet.


### 2026-12-24 - P0.3 responsive toolbar implementation

- Added a responsive project-title metadata treatment using a width-aware fallback so the full dimensions/frame-rate label contracts cleanly on narrow iPhone widths without pushing export/settings controls offscreen.
- Added stable accessibility identifiers for the project title, metadata, rename, project actions, settings and export entry points.
- Exact Alight Motion toolbar icon ordering and spacing remain gated on a current app capture; the responsive Flow toolbar is implemented without claiming pixel parity.

### 2026-12-24 - P0.4 ruler density and P0.5 workspace context

- Replaced the ruler's fixed candidate list with a 1-2-5 interval progression. At high zoom, intervals resolve to whole-frame multiples; at lower zoom they use stable time divisions with at least 64 points of separation to reduce label collisions.
- Added regression tests for ruler density, frame alignment and invalid geometry. Tests are intentionally deferred until the implementation pass is complete.
- Added a project-scoped, UI-only workspace session snapshot covering active composition, selected layer/clip, current time, timeline centre/zoom/follow mode, preview scale/mode/pan, selected tool, workspace mode and active inspector.
- Session state is stored separately from the serialized project, restored after project timeline initialization, and saved on scene inactivity/background and workspace close. Invalid or stale layer/composition selections are discarded during restore.
- Added round-trip and invalid-value regression tests. P0.1 baseline captures and all P0 verification gates remain open for the later test/review pass.


# Rendering stabilization - before continuing P2

- [x] Keep portrait/transformed video on the sequential CVPixelBuffer reader path; apply the preferred transform during CIImage conversion instead of abandoning the reader for AVAssetImageGenerator.
- [x] Use linear RGBA16Float for preview and final Metal effect working textures to avoid preview-only 8-bit quantization.
- [x] Correct Gaussian Blur edge normalization so excluded out-of-bounds taps do not darken image borders.
- [x] Preserve values above SDR white in the Unsharp Mask shader.
- [ ] Retain CVPixelBuffer/IOSurface-backed frames through compositor inputs and avoid GPU-to-CPU-to-GPU UIImage round trips.
- [x] Replace FlowEffectRuntime per-pass command-buffer waits with a dependency-safe batched pass graph; keep intermediate passes GPU-resident and synchronize once after the complete pass chain.
- [x] Reuse invariant ABI parameter and path-point buffers across passes and add a bounded, memory-budgeted Metal ABI buffer pool; per-pass render-context buffers are recycled after GPU completion.
- [x] Remove composition-wide revision from the render-session effect cache key and fingerprint the complete layer value so unrelated composition edits do not invalidate unchanged layer results.
- [ ] Rasterize shape/text into tight bounds and remove full-canvas intermediates.
- [ ] Resolve independent layer sources concurrently while preserving adjustment-layer, matte, and compositing order.
- [ ] Add a bounded export render/append pipeline with explicit pixel-buffer ownership and cancellation backpressure.
- [ ] Consolidate CIContext/decoder ownership and enforce a measured global decoder-session budget.
- [ ] Review all bundled shaders for filtering, alpha/premultiplication, HDR, bounds, and ABI correctness; add shader golden tests.
- [ ] Profile on device with Metal System Trace, Allocations, and signposts; validate preview/export parity and memory-pressure recovery.

### 2026-12-25 - Build regression audit and consolidated P1-P3/engine test gate

- Audited failed iOS Simulator and IPA workflow logs. Fixed the detached disk-cache trim actor-isolation error, the missing cache-variant resolution identity, and the graph-editor initializer/binding regressions across audio gain, built-in/package effects, shape trim, text animators, and time remapping.
- Split the nested delay-effect controls into a dedicated view builder to reduce SwiftUI type-checker complexity. Replaced async directory-enumerator iteration that emitted a Swift 6 compatibility warning.
- Expanded simulator preflight checks to require the preview/cache, scheduler, timeline/graph, time-remap, history, effect ABI/render-planning, FlowVision engine, and workspace UI test suites.
- The simulator workflow now enables code coverage, runs the complete Xcode scheme test targets (unit and UI), and uses branch-scoped cancellation so new main-branch validation supersedes stale queued runs.
- Repository inventory found no standalone C++/Objective-C++ engine target or separate native engine test bundle. The comprehensive run covers the available Swift timeline, compositor, effect-package, audio-effect, preview, and FlowVision engine tests plus editor UI tests. Native C++ engine validation is not claimed.
- CI execution remains pending. Do not mark P1-P3 or the preview stabilization gate verified until the consolidated simulator run passes and its result bundle is reviewed.

### 2026-12-25 - Release archive follow-up

- The first current Release archive reached Swift compilation and exposed additional errors that were not visible in the earlier simulator failures: audio-effect controls had been extracted into the wrong view scope; the EQ expression still exceeded type-check limits; preview-cache support wrapper types were missing; disk-variant inference widened to `[Any]`; and two effect-rendering call sites still converted CIImage values as though they were UIImages.
- Moved audio EQ/delay helpers into `AudioLayerSettingsPanel`, split EQ bands into smaller view builders, added the preview pixel-buffer/UIImage encoding support types, constrained disk variant inference to `[String]`, and kept CIImage-native effect inputs/temporal dependencies.
- Release IPA and comprehensive simulator validation must be rerun against the follow-up commit. No passing archive or XCTest result is claimed from the failed attempt.

### 2026-12-25 - First comprehensive simulator compile

- The updated app target compiled past the previously reported application-source errors. The test target then failed to compile because `CGSize(width: .nan, height: 0)` left the NaN type ambiguous in `TimelineTransformOverlayGeometryTests`.
- Made the invalid-dimension fixture explicit with `CGFloat.nan`. The simulator suite must be rerun before any XCTest pass or P1-P3 verification is claimed.


### 2026-12-25 - Preview playback and memory stabilization implementation

- Corrected sequential video decoding to seek by composition-frame timestamps and map returned sample presentation timestamps back onto the composition timebase. Source minimum frame duration is no longer treated as the composition frame duration, preventing high-frame-rate source footage from advancing the preview at the wrong rate.
- Cached decoded samples under the requested composition frame identity rather than incrementing a source-sample counter as though it were a composition-frame counter.
- Reduced low-memory-device decoder concurrency/session retention and tightened the conservative cache profile from 96 MB to 56 MB across preview frames, decoded frames, and pooled Metal textures.
- Added pressure-driven decoder session/generator eviction and bounded playback pre-render batches/lead to reduce in-flight preview memory.
- Added regression tests for composition timestamp mapping, higher-rate source-to-composition mapping, low-memory budgets, and playback pre-render limits.
- Simulator and device verification are pending. No playback synchronization or resident-memory improvement is claimed until the iOS Simulator suite and on-device Instruments profiling complete.


### 2026-12-25 - Preview cache capacity and idle composition coverage

- Restored the previous low-memory device budgets: 40 MB preview frames, 24 MB decoded frames, and 32 MB Metal textures (96 MB combined); restored the previous 24-frame/64 MB decoded-frame ring and 3-session/2-concurrent decode limits. Higher-memory decoder limits are restored to 48 frames/128 MB and 4 sessions/3 concurrent decodes.
- Restored the conservative memory profile and dynamic fallback budgets to their previous values. Warning/critical memory-pressure scaling remains active.
- Idle composition pre-render continues from the playhead, wraps through the beginning, and covers the full active composition duration in bounded chunks. It now drains the queued disk writes before reporting idle-fill completion, so the full composition cache is persisted rather than leaving asynchronous writes outstanding when the editor task ends.
- The whole composition is retained in the disk cache; RAM remains an LRU hot cache bounded by the restored budgets. This avoids attempting to pin an arbitrarily long/high-resolution composition in physical memory.
- Simulator tests and device memory/cache-miss profiling are pending for this change.


### 2026-12-25 - Timeline playhead and cache-stripe alignment

- Fixed the paused-seek/follow-mode mismatch: seeking previously updated only the playhead frame while leaving the centered viewport origin unchanged. The playhead overlay could therefore remain visually centered while ruler ticks, cache coverage, clips, and keyframes still represented the previous time.
- Added a frame-rate-aware viewport seek that updates the shared viewport transform in centered/edge follow modes while preserving independent manual navigation when follow mode is off.
- Routed TimelinePanel initial positioning, paused playhead changes, and timecode navigation through the synchronized seek path.
- Added regression tests for centered seeking across multiple timeline positions and for preserving manual viewport offset when follow is disabled.
- Simulator validation pending.

### 2026-12-25 - Alight Motion XML project import

- Added a bounded Alight Motion scene XML parser with external entity resolution disabled, document/node/depth limits, scene-signature validation and explicit unsupported-effect warnings.
- Added conversion into native Flow project/composition/layer models for media-backed video and audio, shapes, text, null objects, nested compositions, bookmarks, static transforms, transform keyframes, blend modes and the currently mapped built-in effects.
- XML media URIs become missing-media placeholders with the original filenames and stable asset UUIDs. Added a project action to relink selected source files by filename without changing media IDs referenced by timeline layers.
- Added XML to the project-library import picker and a dedicated importer/relink XCTest suite plus `Scripts/test-alight-motion-import.sh`.
- Added `docs/ALIGHT_MOTION_XML_IMPORT.md` describing the conversion map, relinking flow, unsupported semantics and focused test command.
- The uploaded samples were inspected for scene structures including nested `embedScene`, `nullobj`, media-backed `shape`, audio, text, bookmarks and effect stacks. The new tests use compact representative fixtures; the full uploaded edits have not yet been added as repository fixtures.
- Parser and relinking implementation is committed. The full simulator workflow must compile and run before marking this feature verified. Pixel-identical effect parity, advanced shape operators, masks/mattes, text animators and audio automation remain unsupported and are reported or documented rather than fabricated.
