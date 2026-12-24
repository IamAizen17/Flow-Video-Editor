> **Historical document:** This archived plan predates the current FLOW platform decision. Its iOS 16 compatibility requirements are obsolete; the active minimum deployment target is iOS/iPadOS 17.0.

# Flow Editor: Editor and Timeline Rebuild Plan

> Updated: 2026-12-18  
> Target branch: `rebranding`  
> Scope: native SwiftUI editor workspace, timeline interaction, timeline domain engine, playback, preview, audio, rendering, persistence and regression coverage.  
> Product direction: Alight Motion editor UI and interaction parity is the acceptance target. The editor must reproduce the reference product's observable layout, hierarchy, control placement, gestures, panels, menus, states and workflows. No independent redesign is permitted in the editor scope. See [ALIGHT-MOTION-PARITY-RESEARCH.md](docs/ALIGHT-MOTION-PARITY-RESEARCH.md).


## Alight Motion 1:1 editor parity program

**This program supersedes earlier editor UI direction wherever the two conflict.** Existing progress checkboxes below are historical implementation status, not proof of Alight Motion parity. The detailed research, evidence register, screen capture plan, full implementation checklist and acceptance criteria live in [docs/ALIGHT-MOTION-PARITY-RESEARCH.md](docs/ALIGHT-MOTION-PARITY-RESEARCH.md).

### Non-negotiable parity rules
- [ ] Use the current Alight Motion iOS app as the behavioural reference and the supplied `docs/References` images as binding visual requirements.
- [ ] Do not invent Flow-specific editor layouts, controls, docks, panel taxonomy, banners, cards, gradients or interaction patterns.
- [ ] Match screen hierarchy, geometry, spacing, typography, icon placement, timeline density, gestures, menus, panel transitions and state feedback from captured references.
- [ ] Do not implement unknown behaviours from assumptions. Capture the behaviour first and mark evidence as confirmed, inferred or unknown.
- [ ] Preserve Flow's existing rendering, Metal preview, compositor, effects, audio, timeline, project and export engines. All visible controls must invoke real engine APIs.
- [ ] Every edit must be transactional, frame-accurate, undoable, saveable and reproducible after reopening.
- [ ] Require side-by-side screenshot comparison and interaction recordings. Code review alone cannot establish UI parity.
- [ ] Platform adaptation is allowed only for unavoidable iOS safe-area, accessibility, keyboard and device constraints; document every deviation.
- [ ] Do not copy Alight Motion source code or proprietary assets. Reproduce observable behaviour and screen structure with Flow-owned implementation assets.

### P0 — Capture and specification
- [ ] Record current Alight Motion iOS version, device, iOS version, orientation and display settings.
- [ ] Capture the full reference matrix: home/projects, project setup, editor, preview, timeline, add menu, all layer panels, graph editor, effects, audio, text/shape/vector, groups/masks/parenting/camera, elements and export.
- [ ] Capture gesture recordings for selection, long-press, multi-select, reorder, pan, pinch, scrub, trim, split, keyframe edit, graph edit and panel navigation.
- [ ] Annotate reference geometry, typography, icons, spacing, touch targets, transitions and UI states.
- [ ] Map each reference to its Flow SwiftUI view, state owner, engine API and test.
- [ ] Resolve every unknown before implementation; do not fill evidence gaps with a design invention.

### P1 — Editor shell and timeline parity
- [ ] Rebuild editor chrome to match the captured iPhone Alight Motion screen.
- [ ] Match preview/timeline allocation, transport, time display, ruler, layer headers, tracks, clips, waveforms, keyframe glyphs and playhead.
- [ ] Match layer/clip selection, multi-selection, context menus, long-press actions and overflow actions.
- [ ] Match clip movement, both-edge trim, split, duplicate, delete, reorder, markers and snapping.
- [ ] Match viewport pan, pinch zoom, ruler scrub and playback-follow semantics.
- [ ] Make compact/expanded/full timeline states match the reference and always fit the actual safe-area viewport.
- [ ] Validate portrait, landscape, iPhone 11 and iPad without hiding essential controls.

### P2 — Contextual property panels
- [ ] Match Move & Transform to the supplied panel and annotated requirements.
- [ ] Match Color & Fill, Border & Shadow and Blending & Opacity.
- [ ] Match Effects browser, effect stack and effect parameter editor.
- [ ] Match Text, Shape, Vector Drawing and Audio panels.
- [ ] Match panel navigation, scrolling, keyboard, numeric entry, reset and keyframe states.
- [ ] Bind all property controls to real Flow model/engine operations.

### P3 — Keyframes and Graph Editor
- [ ] Match keyframe glyphs, property lanes, selection, movement, snapping and copy/paste.
- [ ] Match Curve Editor entry, selected-segment behaviour, Bezier handles, presets and advanced easing.
- [ ] Match overshoot, curve copy/paste and paste-to-all behaviour.
- [ ] Match Value Graph and Speed Graph layouts and synchronise graph, timeline, playhead and preview.
- [ ] Add deterministic interpolation and interaction regression tests.

### P4 — Composition objects and advanced editing
- [ ] Match groups, ungrouping, masks, parenting and null objects.
- [ ] Match cameras, Active Camera View, focus blur and fog controls.
- [ ] Match reusable Elements, linked editing, conversion to groups and retiming modes.
- [ ] Match text/vector workflows and audio extraction/automation.
- [ ] Complete effects stack and package-runtime integration.

### P5 — Project library, setup and export
- [ ] Match project navigation/list, selection, project actions and Elements library.
- [ ] Match New Project sheet, aspect ratios, resolution, frame rate and background controls.
- [ ] Match existing Project Settings entry and panel behaviour.
- [ ] Match export format selection, video encoding settings, GIF, PNG sequence, stills and project packages.
- [ ] Match export progress, completion, error, retry and share states.
- [ ] Verify media/project import-export round trips and backwards compatibility.

### P6 — Parity verification and release gate
- [ ] Create fixed project fixtures for screenshot and interaction regression.
- [ ] Compare reference and Flow at matching device resolution, orientation and UI state.
- [ ] Verify geometry, alignment, text baselines, spacing, icons, hit targets and transition states.
- [ ] Run the full simulator suite and IPA archive workflow after the final UI changes.
- [ ] Test on physical iPhone 11, a newer iPhone and iPad.
- [ ] Measure interaction latency, playback frame pacing, memory and export stability.
- [ ] Do not mark parity complete while any required reference screen or workflow remains unmatched.

## Legacy UI implementation history (not parity acceptance)

- [x] Establish Flow technical-mobile design direction: near-black/charcoal surfaces, electric-blue accent, compact contextual controls and adaptive iPhone/iPad layouts.
- [x] Add a direct Home-to-Projects library action and tighten Home/New Project spacing and control density.
- [x] Compact Projects sorting/import controls, remove the oversized import information card and increase responsive grid density.
- [ ] Complete Home and Projects responsive layouts against docs/References.
- [x] Make the compact editor preview/timeline allocation responsive to short landscape viewports.
- [ ] Rebuild the editor shell and contextual tool dock against the supplied workspace references.
- [x] Rebuild the Graph Editor surface against the Value Graph, Speed Graph and Easing Curve references; centralize graph sampling in TimelineGraphEngine and add sampling regression tests.
- [ ] Complete reference-by-reference editor panel implementation and engine coverage audit.

## 2026-12-18 Home, Projects, Setup and Editor UI pass

- [x] Fix malformed Swift statement in TimelineGraphEditorPanel that blocked compilation.
- [x] Add a shared Flow brand header and Avenir Next display typography to Home, Projects, AI and Settings.
- [x] Move the AI entry point into the five-item navigation dock.
- [x] Add an animated Home welcome banner and aspect-ratio-aware recent-project thumbnails.
- [x] Persist project favorite, pinned and tag metadata with legacy-project decoding defaults.
- [x] Add Favorites and Pinned First sorting, visible active-sort text, tag editing and tag search.
- [x] Add an animated selected-aspect preview to New Project setup.
- [x] Redesign Project Settings format selection with a ratio preview, menu selection and unified resolution/frame-rate controls.
- [x] Set the default Effects comparison source to Flow Default and rename 1/16 preview quality to Sixteenth.
- [x] Fix export project-dimension and frame-rate interpolation.
- [x] Remove floating preview controls, center the composition canvas and expose current preview quality in the transport.
- [x] Restyle transport controls, animate the play/pause accent while playing and make the marker button add/remove at the playhead.
- [x] Shorten the timeline ruler and root-composition range presentation without changing timeline time geometry.
- [x] Normalize mono and non-48 kHz source audio to the stereo 48 kHz offline-render format before building the Audio Unit graph.
- [x] Bypass unavailable simulator-only Reverb and Delay Audio Unit factories while preserving the native device Audio Unit path.
- [x] Verify the full iOS Simulator test suite after the audio format normalization fix.
- [x] Verify the IPA archive again after the audio format normalization fix.
- [ ] Verify the unsigned IPA archive and package artifact on the latest rebranding commit.
- [ ] Validate visual spacing and preview behavior on physical iPhone and iPad hardware.

## Engineering rules

- [ ] Preserve the existing project format and backwards compatibility unless a migration is explicitly designed and tested.
- [ ] Keep all work on `rebranding` and the existing PR. Do not create branches or PRs.
- [ ] Keep the app native Swift/SwiftUI and iOS/iPadOS 16 compatible.
- [ ] Preserve the existing composition renderer, Metal preview surface, effects runtime, keyframe data, audio engine and import pipeline where they are sound.
- [ ] Do not replace working subsystems with placeholders or simplify away existing editing features.
- [ ] Every edit operation must be frame-accurate, undoable, saveable and reproducible after reopening.
- [ ] Do not perform expensive sorting, decoding, allocation or project-wide synchronization inside per-frame SwiftUI body evaluation.
- [ ] Keep gestures deterministic, cancellable and mutually exclusive where appropriate.
- [ ] Validate every model change with unit tests and every interaction change with UI/integration coverage where feasible.
- [ ] Do not claim physical-device performance or correctness without measurements on actual hardware.

## Current audit findings

The editor has substantial existing functionality, but the workspace and timeline do not yet provide a coherent professional multi-track editing workflow. The highest-risk findings are:

- [ ] Timeline horizontal navigation is coupled to playhead time. Horizontal drag currently scrubs rather than maintaining an independent viewport.
- [ ] Timeline coordinate state is not independently modeled for pan, zoom anchor and playhead position.
- [ ] Clip trim operations cannot reliably extend a previously trimmed clip back into available source media.
- [ ] `TimelineEngine.ensureClips` rewrites existing track indices from media enumeration order, which can destroy persisted ordering.
- [ ] Lock UI state is transient workspace state instead of persisted `TimelineLayer.isLocked`.
- [ ] Solo scheduling filters only the selected layer ID and does not resolve group descendants.
- [ ] Group track-index allocation can collide with the zero-clamped model index.
- [ ] The timeline renders a flat asset list even though the project model supports parent-child relationships.
- [ ] Timeline clip, layer, project and composition duration/placement values are duplicated and synchronized through multiple manual code paths.
- [ ] Keyframe evaluators are repeatedly built during compositor evaluation instead of being compiled and reused per revision.
- [x] Reverse audio is rendered through bounded PCM resampling; hold-frame audio remains intentionally silent and explicitly reported.
- [ ] Graph Editor time navigation is independent from the timeline viewport.
- [ ] Timeline interaction UI has insufficient touch targets and gesture arbitration.
- [ ] Editor workspace, timeline view, model/engine and compositor files are oversized and mix unrelated responsibilities.
- [ ] Physical-device performance, complex nested timelines and high-layer-count editing still require qualification.

## P0: Correctness and data integrity

### Timeline model and persistence
- [ ] Define authoritative ownership for composition duration, layer placement, clip placement, source in/out, track order and nested composition offsets.
- [ ] Preserve existing track order when ensuring or reconstructing clips.
- [ ] Allocate stable track indices for newly imported media without renumbering existing tracks.
- [ ] Keep `EditorProject.clips`, root composition layers and per-layer clips synchronized through one tested model operation.
- [ ] Verify reorder -> save -> close -> reopen -> same order for visual and audio tracks.
- [ ] Verify nested composition ordering and parent-child relationships survive persistence.
- [ ] Prevent duplicate track indices or define deterministic tie-breaking independent of UUID ordering.
- [ ] Make group creation allocate a valid track index without negative-index clamping collisions.
- [ ] Keep audio tracks grouped below visual tracks without corrupting their stored order.
- [ ] Make duration policy explicit: content extent, configured minimum duration and user-set composition duration must not be conflated.
- [ ] Recalculate content extent after deletion, trim, split, movement, import and precomposition without silently shrinking a user-defined duration.
- [ ] Ensure every edit invalidates the affected composition and all required ancestors exactly once.
- [ ] Verify project migration and legacy clip reconstruction against existing saved projects.

### Clip editing engine
- [ ] Implement source-bounded leading-edge trim in both directions.
- [ ] Implement source-bounded trailing-edge trim in both directions.
- [ ] Correctly handle forward, reverse, hold-frame and non-1x playback-rate clips.
- [ ] Preserve source-frame mapping when moving, trimming, splitting and duplicating clips.
- [ ] Clamp destination start to frame zero and prevent integer overflow.
- [ ] Handle unknown source duration conservatively without inventing extendable media.
- [ ] Ensure clip extension cannot exceed actual source boundaries.
- [ ] Ensure adjacent clip segments do not overlap unintentionally unless overlap is explicitly supported.
- [ ] Verify trim/split operations update layer bounds and root-project clip mirrors.
- [ ] Add property-based or table-driven tests for source-frame mapping and trim boundaries.

### Layer state
- [ ] Persist lock/unlock on `TimelineLayer.isLocked`.
- [ ] Enforce locks in clip move, trim, reorder, delete, split, keyframe edits, transform gestures and batch operations.
- [ ] Persist visibility and solo state where they are intended to be project properties; keep temporary preview isolation separate.
- [ ] Resolve solo for groups and descendants.
- [ ] Define solo behavior for nested precompositions, audio, nulls, adjustment layers and mattes.
- [ ] Prevent hierarchy cycles and invalid parent references.
- [ ] Make grouping and ungrouping preserve visual order, transforms, keyframes, effects, audio and clip timing.

## P1: Timeline viewport and interaction rebuild

### Viewport and navigation
- [ ] Introduce a dedicated timeline viewport model with independent `centerTime/offset`, `zoomScale`, `visibleTimeRange` and playhead frame.
- [ ] Keep one shared coordinate transform per render/update and pass it to ruler, clips, keyframe lanes, cache strip, playhead and graph editor.
- [ ] Horizontal pan must move the viewport, not the playhead.
- [ ] Ruler scrubbing must move the playhead without changing viewport offset.
- [ ] Support programmatic seek and playback-follow without resetting a manually navigated viewport.
- [ ] Implement pinch zoom around the gesture anchor so the time under the fingers remains stable.
- [ ] Add fit-composition and fit-selection navigation.
- [ ] Add frame-step, second-step and timecode navigation with consistent frame rounding.
- [ ] Add edge auto-scroll during clip/keyframe movement and trimming.
- [ ] Keep playhead visible during playback with a configurable follow mode.
- [ ] Support very long compositions without unbounded view width or integer overflow.
- [ ] Ensure timeline coordinates remain stable across rotation, split view, safe-area changes and panel resizing.

### Gesture arbitration
- [ ] Separate viewport pan, ruler scrub, clip move, trim, track reorder, range select, keyframe move and vertical scroll.
- [ ] Avoid simultaneous gestures mutating multiple editor states.
- [ ] Add clear gesture start/cancel/commit phases.
- [ ] Make cancellation restore the pre-gesture model state.
- [ ] Use frame-snapped model values while preserving smooth visual drag feedback.
- [ ] Add haptic feedback for snap points, frame boundaries and edit commits where supported.
- [ ] Provide accessible controls for operations that cannot be performed reliably with gestures.

### Clips and tracks
- [ ] Increase touch targets for clip edges, track controls and reorder handles.
- [ ] Add independent clip-body movement and left/right trim handles.
- [ ] Support clip edge extension within source bounds.
- [ ] Show live snap guides and snap targets while dragging, not only on gesture completion.
- [ ] Snap to playhead, clip edges, markers, composition boundaries and keyframes according to user settings.
- [ ] Keep snapping preferences consistent across mouse/trackpad and touch input.
- [ ] Add edge auto-scroll while dragging clips and trim handles.
- [ ] Keep clip drag offset stable when the pointer begins away from the clip origin.
- [ ] Support selecting clips independently from selecting their containing layer.
- [ ] Support layer reorder with stable insertion previews and audio/visual track boundaries.
- [ ] Preserve selected layer and clip identity through reorder and edit commits.

### Layer list and hierarchy
- [ ] Replace flat asset listing with a proper track list derived from composition layers.
- [ ] Display layer name, type, thumbnail/icon and relevant source identity.
- [ ] Add per-track visibility, lock, solo, audio mute/solo and expand/collapse controls.
- [ ] Render group hierarchy with indentation and expandable/collapsible children.
- [ ] Define parent selection and child selection behavior.
- [ ] Keep group parent rows distinct from renderable child tracks.
- [ ] Provide a clear visual separation between visual and audio tracks.
- [ ] Identify the root/composition track separately from the first ordinary media layer.
- [ ] Make multi-selection primary selection deterministic and independent of Set iteration order.
- [ ] Support swipe/range selection from the layer-info column without triggering reorder or scroll.
- [ ] Ensure property-panel presentation does not discard surrounding timeline context.

## P2: Animation and keyframe workflow

- [ ] Add direct keyframe selection and dragging inside each layer's timeline lane.
- [ ] Support multi-keyframe selection, move, copy, paste and delete.
- [ ] Preserve temporal Bezier speed/influence while moving keyframes.
- [ ] Preserve spatial tangents and roving behavior after edits.
- [ ] Add frame snapping and snap guides for keyframe movement.
- [ ] Keep keyframe local time and composition time conversions centralized.
- [ ] Synchronize Graph Editor visible time range with the timeline viewport.
- [ ] Synchronize playhead, selection and current property between timeline and Graph Editor.
- [ ] Keep graph edits live, undoable and persisted.
- [ ] Handle duplicate keyframe frames deterministically.
- [ ] Verify keyframe rebasing after split, trim, duplicate, group and precompose.
- [ ] Add regression coverage for all animated properties, effect parameters, audio automation and time remap.

## P2: Editor workspace and property panels

- [ ] Superseded: rebuild workspace around a custom docked-preview layout. Follow the captured Alight Motion editor composition instead.
- [ ] Support compact, expanded and full-screen timeline modes.
- [ ] Preserve useful timeline context while property panels are open.
- [ ] Use a consistent contextual inspector/dock for transform, effects, appearance, text, shape, audio, speed and remapping.
- [ ] Keep panel navigation, selection and keyboard focus predictable.
- [ ] Avoid full-workspace relayout for small property state changes.
- [ ] Keep numeric editing, touch gestures, keyboard dismissal and live preview synchronized.
- [ ] Ensure transform anchor, position, scale and rotation controls share one coordinate convention.
- [ ] Keep property edits transactional and undoable.
- [ ] Verify panel layout on small iPhones, large iPhones and iPads in portrait/landscape.

## P2: Preview and compositor

- [x] Preserve the MTKView/Metal-backed preview display and existing frame-store sequence guard.
- [x] Compile and cache keyframe evaluators by composition revision, layer ID and property.
- [x] Invalidate compiled animation data only when the relevant layer/revision changes.
- [x] Avoid repeated keyframe filtering, sorting and keyframe-array allocations in per-frame compositor paths for transforms, remapping, built-in/package effects, shape operators and text animators. Evaluated value arrays and output images still allocate as required.
- [x] Consolidate duplicated composition logic between preview CIImage and final render paths.
- [x] Keep preview and export rendering on the same compositor path; explicit export dimensions/scale take precedence over preview quality.
- [x] Add Instruments signposts for per-layer source, effects, adjustment, transform/blend, Core Image/Metal effect batches, pixel-buffer conversion and frame presentation.
- [x] Bound composition render requests to two, limit decode concurrency to two on low-memory and three on higher-memory devices, cap decoder sessions/generators, keep look-ahead prefetch single-task and serialize proxy generation.
- [x] Reject stale composition-revision requests and retain the preview generation and monotonic frame-store sequence publication guards.
- [x] Test nested precomposition cache identity and revision invalidation.
- [x] Add pixel-level blend-mode and alpha/luma matte primitive tests; scheduler tests cover matte-source exclusion, adjustment ordering and hidden-group visibility.
- [ ] Add end-to-end multi-layer composite fixtures and a first-class mask stack. The current layer model supports alpha/luma mattes but has no independent editable mask stack.
- [x] Test that preview quality changes do not alter explicit export scale or output dimensions.
- [ ] Measure frame presentation, dropped frames, memory and thermal behavior on physical devices.
- [ ] Qualify 1080p 60 FPS targets on supported hardware rather than assuming performance from Simulator.

## P2: Audio timeline and playback

- [x] Implement reverse audio playback using bounded PCM resampling while preserving clip playback rate and duration.
- [x] Keep hold-frame clips intentionally silent and report the unsupported audio state.
- [x] Derive audio segments from the same clip source-time mapping used by video; refresh the audio signature after moves, trims, splits, speed changes and time-remap edits.
- [x] Map layer-local volume and time-remap keyframes into the shared root composition time domain before audio rendering; keep effect automation aligned to destination frames.
- [x] Apply fades only at the first/last clip boundaries and transfer the outer fade-out to the final split segment.
- [x] Convert nested source frames using each nested composition's frame rate while keeping destination frames in the root composition rate; cover remapped nested timing.
- [x] Use the shared visibility and solo-inclusion rules for audio scheduling, apply per-layer mute state, and cover audio/visual parity with regression tests.
- [x] Keep waveform generation cancellable and cached; invalidate active waveform work/data when project media changes and include file identity metadata in cache keys.
- [x] Move audio signature generation and audio composition preparation off the main actor; add 48-track mixing coverage with automation and effect chains.

## P2: History, autosave and transactions

- [x] Coalesce continuous updates and wire explicit begin/commit boundaries for clip moves, trims and keyframe drags.
- [x] Record split, precompose, group and duplicate operations as atomic history transactions; multi-select keyframe edits use the same gesture transaction boundary.
- [x] Preserve valid layer selection across undo/redo; playhead and timeline viewport remain workspace state and are not reset by project restoration.
- [x] Keep autosave writes separate from history recording; autosave persistence does not add history entries.
- [x] Add retained snapshot byte/count diagnostics and an XCTest memory profile using 60 full-project snapshots.
- [ ] Consider command-based or diff-based history after correctness coverage is established.
- [x] Add deterministic interruption points before atomic manifest replacement and tests for last-committed manifest preservation and backup recovery.
- [x] Commit pending history transactions and flush pending project saves on workspace close and background transitions.


## P3: Architecture and maintainability

- [x] Extract timeline coordinate conversion from `TimelinePanel` into `TimelineCoordinateSpace.swift`.
- [x] Keep timeline viewport state and shared transform ownership in the dedicated `TimelineViewport.swift` model.
- [x] Extract gesture arbitration and gesture transaction lifecycle into `TimelineInteractionController.swift`.
- [x] Extract scrollable track-list composition, layer hierarchy labels and disclosure controls into reusable SwiftUI views.
- [x] Extract reusable clip visual and audio waveform rendering into `TimelineClipLaneItemView.swift`; gesture arbitration remains owned by the interaction layer.
- [x] Extract keyframe-lane rendering into `TimelineKeyframeLaneView.swift`.
- [x] Extract trim, move, reorder, group, ungroup, parent/unparent, precompose, duplication, layer-property and batch-clip mutations into `TimelineWorkspaceCommandService.swift`.
- [ ] Move remaining delete/media, transform, text, shape, effect and time-remap commands out of `EditorWorkspaceView`.
- [x] Split `TimelineModels.swift` into domain models, `TimelineEditingOperations.swift`, `TimelineGraphEvaluation.swift` and `TimelineProjectHistory.swift`.
- [x] Split compositor source resolution, layer composition, effect processing and output publication into dedicated extension files.
- [ ] Keep SwiftUI view bodies declarative; move sorting, graph compilation, project synchronization and expensive allocations out of body evaluation.
- [x] Add signpost diagnostics for edit transactions, viewport coordinate changes, playback lifecycle and render prewarm scheduling.

## Required regression and acceptance tests

- [x] Pan timeline without changing playhead.
- [x] Scrub ruler without changing viewport offset.
- [x] Zoom around a fixed anchor without content jump.
- [x] Playback-follow without breaking manual navigation.
- [x] Move clips left/right and clamp at frame zero.
- [x] Trim either edge inward/outward within source bounds.
- [x] Trim forward, reverse, hold and retimed clips.
- [x] Reorder visual tracks and audio tracks independently.
- [x] Save/reopen after reorder and preserve exact order.
- [x] Lock a track and reject destructive and positional edits.
- [x] Solo ordinary layers, groups, nested compositions and audio layers.
- [x] Group/ungroup while preserving render order and animation.
- [x] Deterministically select multiple layers and undo the operation.
- [x] Move keyframes while preserving Bezier evaluation.
- [x] Split and precompose animated clips without changing rendered values.
- [x] Verify duration after adding, removing, trimming and moving final clips.
- [x] Verify no stale preview frame after rapid scrubbing or project mutation.
- [ ] Verify audio/video sync during playback and scrubbing.
- [x] Stress 50+ tracks, 500+ clips and nested compositions.
- [ ] Run full iOS Simulator build and test workflow.
- [ ] Run unsigned IPA archive workflow when required.
- [ ] Verify on the minimum supported performance tier and a current iPhone/iPad.

### Audio and history implementation status (2026-12-15)

- Reverse audio and variable-rate media-layer time remapping are rendered through a bounded, cancellable PCM resampling path. Stationary time-remap intervals and hold-frame clips are silent.
- Time-remapped precomposition audio remains explicitly unsupported and is surfaced as a warning rather than scheduled at an incorrect speed.
- Nested source frame positions use the nested composition frame rate; destination scheduling remains in the root composition frame domain.
- Split operations transfer the layer's outer fade boundaries so there is no unintended fade at the edit point.
- Audio signature generation and composition preparation run off the main actor. Integration coverage includes 48 simultaneous tracks, automation and effect processing.
- Timeline clip move, trim and keyframe-drag gestures have explicit history begin/commit callbacks. Split, group, duplicate and precompose actions record atomic history transactions.
- Full-project history remains bounded to 60 undo and 60 redo snapshots. Diagnostic serialized-size reports and an XCTest memory metric profile are available; serialized size is an estimate, not a direct measure of copy-on-write heap residency.
- Persistence tests inject failures before atomic manifest replacement and verify the previous committed manifest and backup recovery. ProjectStore flush behavior is covered; process-kill and real scene-transition integration tests remain device-level follow-up work.
- Command/diff-based history remains deferred until snapshot correctness and measured memory costs justify migration.

## Implementation log

- [x] P3 architecture extraction batch implemented on `rebranding`; final Simulator verification is pending on the latest command-service and stress-test changes.
- [ ] Keep a short dated entry here after each implementation batch, including commit SHA and CI result.
- [ ] Physical-device items remain unchecked until tested on hardware.

---

## Historical project task log

## Editor panel, effects and live-preview responsiveness (2026-12-13)
- [x] Constrain contextual property panels to their measured bottom-dock region and remove safe-area background expansion that could paint over the workspace.
- [x] Shorten panel/timeline transitions and remove the root-level selection animation that animated the full editor tree.
- [x] Make Move & Transform numeric readouts directly editable with decimal keyboard input, explicit apply, and a downward-swipe dismissal gesture.
- [x] Add persistent Trackpad Snapping preference to Transform Options and Settings; apply five-pixel relative increments to Move only. Anchor trackpad explicitly bypasses snapping.
- [x] Keep effect package catalog shared and preloaded at app launch; synchronize the open Effects panel when the package-change notification fires, and avoid invalidating renderer caches on initial catalog hydration.
- [x] Submit the latest composition frame immediately during live property edits instead of waiting for sequential pre-render work to finish.
- [x] Debounce project persistence and composition-side effects while values are changing; flush the latest project when the editor closes.
- [x] Add unit coverage for trackpad snapping math.
- [ ] Run the full iOS Simulator build and test workflow; inspect and fix all failures.
- [ ] Verify panel sizing, keyboard entry/dismissal, effect import synchronization, snapping and live preview latency on physical iPhone/iPad hardware. Do not claim near-instant rendering or 60 FPS without device measurements.

## Build regression fix (2026-12-12)
- [x] Correct composition-layer transform semantics: normalized anchor coordinates place the layer center in composition space; position offsets are applied on the compositor's output coordinate axes. The first correction incorrectly inverted Y and was caught by the off-center-anchor golden assertions.
- [ ] Verify the off-center-anchor and combined-transform golden cases, then run the complete iOS Simulator test workflow on `rebranding`.


> Historical task entries may mention `.flowpjf` and password-encrypted packages. Those refer to retired, unshipped implementation and are not supported by the current Flow runtime.

## System rebrand (2026-12-11)
- [x] Rename app, test, effects resource directories, Swift symbols, XcodeGen targets/scheme, bundle display name and bundle identifier to Flow.
- [x] Update app-facing copy, settings labels, repository links, docs and CI artifact/workflow names.
- [x] Remove unshipped Flow project-package compatibility, old AES-GCM password import, unwrapped-manifest migration and non-preview Flow preference migration. Keep preview preference migration plus renderer/effect/timeline compatibility required by current preview, rendering and export pipelines.
- [x] Keep the existing AppIcon asset catalog unchanged; do not add the supplied new icon yet.
- [x] Run XcodeGen validation, iOS simulator build and unit tests on GitHub Actions; inspect failures and fix regressions. Verified on 2026-12-13 at `94669e790b9f688493b1381f3333267aeadc69da`: both validation and iOS Simulator jobs passed; 318 XCTest cases passed with 0 failures.


## Preview-Patch work (2026-12-07)

### Metal composition preview and performance instrumentation
- [x] Present composed CIImage frames through an MTKView/Metal drawable using IOSurface-backed pooled CVPixelBuffers; retain the established UIImage renderer for export and still-cache consumers.
- [x] Add project/revision-scoped shape raster and text glyph-layout caches and keep live composite frames out of UIImage conversion.
- [x] Match the preview surface and playback CADisplayLink preferred cadence to the composition frame rate, bounded to the supported 1–120 FPS range.
- [x] Add signposts for compositor rendering, pixel-buffer publication, Metal draw submission, GPU completion and display-refresh presentation sampling; calculate rolling mean, variance and p95 intervals for playback, reverse scrub and static multi-layer scenarios.
- [ ] Capture and evaluate actual presentation jitter, dropped frames and thermal behavior on iPhone 11. Current CADisplayLink targetTimestamp sampling is a display-refresh proxy after GPU completion, not a direct CAMetalDrawable presented-time measurement.
- [ ] Complete the Simulator build/test gate on the latest branch head. The prior run compiled and executed 277 tests but failed two assertions in the spatial Bézier path test; incoming-handle orientation was corrected and a new run is queued.

### Playback and cache follow-up
- [x] Correct both cache-variant builders so 1/16 output dimensions use the 67.5-pixel quality target and cannot collide with 540p cache identities.
- [x] Make persistent disk-cache enablement a real shared setting: disable disk reads/writes while preserving in-memory frames; re-enable reuse of previously persisted frames.
- [x] Stop cancelling sequential look-ahead caching on every foreground playback frame; run look-ahead work at utility priority and honor the idle-cache toggle.
- [x] Isolate playback frame publication from the editor root view: the preview canvas observes a dedicated frame store, the timeline/timecode/scrubber observe playback state locally, and root currentTime is no longer mutated on every playback tick.
- [ ] Continue playback scheduling and compositor profiling; confirm actual presented FPS and dropped-frame behavior on iPhone 11 hardware. Foreground renders no longer cancel the look-ahead task every frame; look-ahead now runs at utility priority.
- [ ] Validate persistent disk-cache toggle, cache coverage indicators and cache restoration on a physical iPhone. Simulator coverage is being rerun after the latest cache-index and staged-write changes.
- [x] Add the shared FlowPropertyPanel shell with fixed left utility rail, central control surface, right vertical mode rail and persistent numeric readout strip.
- [x] Rebuild Transform around Move trackpad, Rotate ruler, linked Scale rulers, Anchor utility and live keyframe insertion. Skew remains unavailable because TimelineTransform has no persistent skew fields and the task explicitly excludes changing that model.
- [x] Rebuild Appearance around Border, Shadow and Blend modes; blend mode and opacity now share the panel and preview updates are live.
- [x] Rebuild Shape around Geometry, Fill, Stroke and Trim modes with live preview callbacks.
- [x] Rebuild Text around Text, Style and Animate modes with live preview callbacks.
- [x] Rebuild Graph Editor around the shared shell; keyframe and easing-handle edits publish live preview updates.
- [x] Reskin the selected-layer action surface as a flat three-row, hairline-divided grid.
- [x] Replace per-layer Transform, Appearance, Shape, Text and Graph sheets with a full-width in-place bottom-dock overlay. The selected-layer tool dock is hidden while the property surface is active; project/app-level settings remain modal sheets.
- [ ] Add a dedicated HSL/RGB colour wheel/rulers, eyedropper and saved palettes. Current implementation is system ColorPicker plus HEX entry.
- [x] Match timeline playhead and keyframe-diamond accent styling to the shared property-panel language; cache-strip playhead uses the same accent.
- [ ] Validate all panel gestures and preview updates on physical iPhone/iPad hardware.
- [x] Audit Flow New Effects.zip inventory. Five effects were already present (Brightness & Contrast, Mosaic, Find Edges, Levels and Posterize); Tint was already added separately. Added the four missing archive packages: Sharpen, Exposure, Tritone and Color Balance.

- Branch: `Preview-Patch`; PR #4 targets `main` and its head branch must remain unchanged. Keep all follow-up commits on this branch; AGENTS.md prohibits retargeting the PR.
- [x] Exclude segmented timeline layers while the playhead is in a clip gap so one empty lane cannot invalidate the full multi-layer composite.
- [x] Use single-flight, newest-pending-frame-wins scheduling during playback; retain two-request capacity for paused scrubbing.
- [x] Base Auto quality changes on sustained foreground frame cost; exclude background pre-render timing from interactive quality feedback.
- [x] Preserve project-scoped disk preview frames when closing an editor and allow atomic writes already in progress to finish; verify memory is cleared before the persisted disk frame is reloaded.
- [x] Add regression tests for overlapping layer order, independent source-frame mapping across video layers, clip-gap handling, cache persistence and playback pump concurrency.
- [x] Prevent a playhead return to an already-rendering frame from leaving a stale queued frame to render afterward; cover it in the playback-concurrency regression without a separate asynchronous wait.
- [x] Treat failed required visual layers and missing media references as failed composition frames instead of silently publishing a partial composite; preserve audio-only/null/group lanes as non-visual.
- [ ] Resolve the PR #4 base-history conflict through an owner-approved repository-history plan. Keep the PR head branch `Preview-Patch`; do not retarget, force-push or merge under the current repository contract.
- [ ] Run the complete iOS Simulator build/test workflow on this branch and fix all failures. The first Simulator run (1464) exposed a Swift compile error in the pump's stored-property initializer. The next run exposed an existing LayerTransformPanel call-site/API mismatch; the panel now exposes live-preview and cancel callbacks expected by the workspace.
- [ ] Profile playback, cache hit rate, dropped frames, render latency and thermal behavior on iPhone 11 and an iPhone XS-class device.
- [ ] Continue GPU-first composition-target work only after the above correctness and CI gates are green.

## After Effects effect recreation

- [x] Research and document a curated 50-effect set with official Adobe effect names and the publicly documented control labels.
- [x] Make package discovery resilient: malformed or uncompileable bundled/installed effects are diagnosed and skipped independently.
- [x] Isolate runtime package failures so a failed effect does not prevent later package effects from being attempted.
- [x] Prevent duplicate installed package identifiers from crashing the built-in package dictionary; retain the first valid package and diagnose duplicates.
- [x] Add Sharpen, Exposure, Tritone and Color Balance from Flow New Effects.zip; Tint was already present. Existing archive overlaps were retained rather than overwritten.
- [x] Add an independent Curves package using the ABI v2 path buffer and a draggable point-curve control.
- [ ] Capture exact control defaults, ranges, precision, units and enum options for all 50 effects against a pinned After Effects version.
- [ ] Implement and parity-test all 50 effects as independent .floweffect packages. Do not label an effect 1:1 until visual fixtures and parameter evidence pass.
- [ ] Finish Adobe parity gaps: pinned-version slider ranges/defaults and pixel-transfer fixtures for Exposure/Sharpen/Color Balance; Curves Auto adjustment and .amp/.acv interchange; exact Color Balance tonal weighting.
- [x] Add regression coverage for malformed metadata, Metal shader compilation failure and duplicate installed identifiers; healthy packages remain discoverable.
- [ ] Add dedicated parameter-pack and runtime command-buffer failure tests.

### Effects panel overhaul
- [x] Add project-persisted effect comparison source: Current Frame, Project Thumbnail or Flow Default; bundle a generated 16:9 studio still-life image for Flow Default.
- [x] Keep one source image pinned above stack and detail views, split vertically at exactly 50% between Original and Effect.
- [x] Make effect sliders publish every drag update, snap consistently relative to the range lower bound, display step-appropriate precision and emit selection haptics at step boundaries.
- [x] Add an accessible custom toggle style with animated state and haptic feedback for effect enablement and boolean parameters.
- [x] Add circular colour controls for typed colour parameters and Shadows/Midtones/Highlights wheels for Color Balance.
- [x] Add Curves channel selection, point-based Bezier editing, freehand Pencil editing, Smooth, Reset, Add Point and Remove Point; curve edits update while dragging. Validate normalized monotonic path points and use binary-search segment lookup in the Metal shader.
- [x] Reskin the effect stack with active-state labels, flat dark rows, hairline separators and an explicit Reorder/Done mode for drag handles.
- [x] Isolate effect-package discovery, manifest validation and Metal compilation failures; skip a bad package without blocking healthy packages.
- [x] Keep partial package-load failures non-blocking and visible through an in-panel diagnostics banner.
- [x] Upgrade Sharpen, Exposure, Tint, Tritone and Color Balance package versions while preserving compatibility with existing 1.0.0 project references.
- [x] Implement Exposure Channel (Master/Individual Channels), per-channel Exposure/Offset/Gamma Correction and Bypass Linear Light Conversion.
- [x] Implement Tint Swap Colors, including swapping animated property tracks; align Amount To Tint label with Adobe.
- [x] Align Tritone control order and Blend With Original behavior.
- [x] Import the missing packages from Flow New Effects.zip and add the Curves package. The app currently bundles 20 effect packages.
- [ ] Complete 1:1 recreation and reference-image/pixel-parity verification for all 50 researched After Effects effects; remaining effects and exact defaults/ranges are tracked in docs/after-effects-50-effect-reference.md.
- [ ] Verify preview-source changes, slider haptics, wheel behavior, stack reordering, live effect updates and VoiceOver behavior on iPhone/iPad hardware.

Reference: docs/after-effects-50-effect-reference.md.

## Product constraints
- Minimum deployment target: iOS/iPadOS 16.0; support iPhone X and newer hardware that can run iOS 16, plus iPad.
- Use one SwiftUI codebase with adaptive layouts. Gate iOS 26+ visual enhancements behind availability checks; keep a complete iOS 16 fallback.
- Use XcodeGen through `project.yml`. Never commit a generated `.xcodeproj`.
- For this preview task, keep all commits on `Preview-Patch` and update PR #4 without changing its head branch. Unrelated work follows its own active branch instructions.
- Vanta Studio is a technical reference for media workflows only. Do not port its compressor, compression UI, or source code.
- Flow Editor is proprietary and closed source. Do not add an open-source license.
- Engine implementation is active; prioritize the frame-based composition timeline and playback pipeline over UI-only placeholders.

## Composition and timeline layout corrections
- [ ] Verify collapsed-timeline composition is centered and scaled down consistently; preserve expanded-timeline sizing.
- [ ] Align the ruler zero tick with the fixed playhead origin and keep clip/marker coordinates frame-accurate.
- [ ] Keep second labels legible at maximum zoom and add unobtrusive frame subdivision ticks without duplicate time labels.
- [ ] Reduce the layer metadata strip to compact number/type glyphs, approximately 70% less footprint.
- [ ] Put an independent reorder handle in a fixed right-side column for every visible layer row.
- [ ] Verify Shapes dock and Preview settings icons render on the iOS 16 deployment target.

## App shell and project setup
- [x] Home, Projects, centered create action, AI Features and Settings dock.
- [x] Home quick-create action and latest three projects.
- [x] Recent-project labels update on a minute cadence and show "just now" for the first minute.
- [x] Project search, sorting, rename, duplicate, delete and manifest-only .flowpjf export/import.
- [x] Project row tap opens the editor; project selection is a separate multi-select workflow.
- [x] Long-press project row opens contextual selection; context menu exposes project actions.
- [x] Multi-project selection dock with close and confirmed destructive bulk delete.
- [x] Import UI clearly distinguishes implemented .flowpjf import from planned .aep support.
- [x] Keep the app dock anchored to the screen bottom while the Projects search keyboard is visible.
- [x] Add explicit keyboard dismissal and interactive scroll-to-dismiss for project search.
- [x] Add shared system colour picker and validated six-digit HEX entry to default, new-composition and project background controls.
- [x] Display named preset colours instead of raw HEX values in Settings.
- [x] Center the New Composition heading and apply the uppercase display typography.
- [x] Add Photos picker import for multiple images and videos, copied into project-owned media storage.
- [x] Settings redesign, proprietary license information, repository/help links and device information.
- [x] Add local CPU workload and Metal GPU compute diagnostics.
- [x] Add Device Information fields for device/model, OS, RAM, storage, thermals, processor, GPU and app version/build, with copy-report action.
- [ ] Validate diagnostics and device-information accuracy on physical iPhone and iPad hardware.
- [x] Implement password-encrypted .flowpjf packages with optional media bundling and authenticated import.
- [ ] Implement After Effects .aep parsing and defined XML interchange formats.
- [ ] Add real media-derived project thumbnails.
- [ ] Add complete localized string catalogs and translated resources.

## UI completion
- [x] Rebuild the home dock with a centered create action and balanced destination spacing.
- [x] Make preview quality interactive and explain Auto, Full, Half, Quarter and Eighth.
- [x] Replace standard preview-setting sliders with custom Flow controls.
- [x] Show custom dimensions only when the composition aspect preset is Custom.
- [x] Persist the explicit aspect preset so custom dimensions remain custom even when their ratio matches a standard preset.
- [x] Add preview scale presets, pinch scaling, double-tap reset and a persisted scale lock.
- [x] Separate Main Camera selection from the future 3D Camera option.
- [x] Refresh timeline presentation with a layer rail, clip lanes and ruler. Clip editing and timeline zoom behavior remain engine work.
- [x] Add Flow Default, White, OLED Dark, Eye Protection and Custom appearance themes.
- [x] Replace the composition Media dock action with a Photos / Files import menu and remove the separate Photos shortcut beside preview quality.
- [x] Reorder transport controls to Previous, Play/Pause, Next, with a separate marker control and spacing for Undo/Redo and full-screen preview.
- [x] Center the transport cluster independently of the left and right tool groups.
- [x] Remove the decorative ACTIVE COMPOSITION overlay from the preview canvas.
- [x] Connect ruler scrubbing to source playback time and keep the playhead fixed while ruler ticks, markers and layer lanes scroll beneath it.
- [x] Snap ruler scrubbing to composition frames and nearby manual markers.
- [x] Allow tapping the active layer or clip again to clear its selection, including when the layer is locked.
- [x] Add a full-screen composition preview action.
- [x] Remove the timeline add button and reduce layer-row and clip heights.
- [x] Replace the normal bottom dock with a compact three-row contextual panel when a layer is selected.
- [x] Add a selected-layer header with rename, 3D conversion entry, parenting entry, delete and overflow actions.
- [x] Add layer overflow UI for motion blur, lock, hide, solo, keyframe tracks, duplicate, copy/paste, layer order, labels, precompose, replace media, media information and audio extraction.
- [x] Implement layer rename, delete, duplicate, clipboard copy/paste, style-label copy/paste, layer reordering and media replacement.
- [ ] Finish review of Home, Projects, AI Features, Settings, Help and Support.
- [ ] Review multi-selection behavior, context menus and destructive confirmation on iPhone and iPad.
- [ ] Validate accessibility labels, Dynamic Type, VoiceOver and landscape layout.
- [ ] Complete physical iPhone/iPad UI review.

## Preview performance implementation (3GB RAM floor)
- [ ] Step 1: bounded composition-frame pump with maxInFlight=2, newest-pending-frame replacement, stale-result rejection and legacy fallback.
- [x] Step 2: preview-resolution NV12 decode path with AVAssetImageGenerator fallback; retain up to two sequential AVAssetReader sessions and cancel them on render invalidation.
- [x] Add disk-backed 540p proxies for 1080p-or-higher or >=20 Mbps video, with a Preview setting toggle and per-clip proxy indicator; keep export bound to original media.
- [ ] Step 3: reusable AVAssetReader sessions per active clip segment, cancelled on seek and segment boundary.
- [ ] Step 4: GPU-first multi-layer composition target and bounded CVPixelBufferPool/CVMetalTextureCache path; retain current CI/UIKit compositor as fallback.
- [ ] Step 5: frame-time Auto quality policy (3GB cap, 30-frame degrade, 120-frame recover, memory-warning emergency 1/4).
- [ ] Step 6: profile existing synchronized multi-track audio before deciding whether AVAudioEngine clock migration is justified.
- [ ] Preserve multi-layer ordering, mattes, adjustment layers, nested compositions, blend modes, effects and transform semantics in preview. Never replace a missing composite with a raw source except explicit isolation mode.
- [ ] Validate on 3GB floor and 4GB iPhone 11 at 1080p; simulator tests do not establish physical-device 60fps.

## Engine implementation
- [x] Add persisted frame-based timeline clip and marker models with backward-compatible project decoding.
- [x] Replace the selected-source preview with a composition-level frame compositor, deterministic playback clock, multi-track layer scheduler and cache-backed preview path.
- [x] Deterministic frame/timebase and tested frame conversion.
- [x] Add frame-based clip placement data, trim/split/move primitives, shared timeline scrolling and playhead scrubbing.
- [x] Render multiple clip segments on each layer using one shared ruler/playhead transform.
- [ ] Wire clip drag/trim gestures, edge snapping, magnetic ripple edits and timeline zoom to the engine.
- [ ] Implement clip cut-left, split-at-playhead, cut-right and speed changes.
- [x] Add layer volume, mute and fade UI backed by persisted per-layer audio settings.
- [x] Add audio extraction to a separate linked audio layer, cached PCM waveform generation, and audio layer volume/mute/fade inspection controls.
- [ ] Persist layer visibility, solo, lock, motion blur, parenting, 3D state and keyframe-track visibility.
- [x] Implement precomposition as a nested composition that replaces selected source layers with a single composition layer while preserving editable child layers.
- [x] Persist frame-addressed markers; add/remove at the current playhead frame and navigate between markers.
- [ ] Add marker labels, colours, contextual editing and marker inspector.
- [x] Implement true compositing for multiple visible layers, solo/hide preview semantics, stable track order and opacity.
- [ ] Project duration derived from the furthest clip end while preserving a user minimum.
- [ ] Undo/redo command history, autosave and crash recovery.
- [x] Synchronize selected-source playback to its clip start, source in-frame and playback rate.
- [x] Build deterministic composition-frame scheduling and cache-backed preview prefetch across simultaneous tracks.
- [ ] Complete real-time multi-track video preview synchronized to the playback clock.
- [x] Position, scale, rotation, anchor and opacity properties are editable through the connected Move & Transform panel.
- [ ] Add AE-compatible 3D transform model: XYZ position/anchor/scale, orientation, independent X/Y/Z rotation, axis mode, camera-space projection and keyframe mapping.
- [x] Connect Border & Shadow, blending/opacity, shape editing and persistent layer presets; effect controls remain under the modular effect-runtime follow-up.
- [ ] Precision numeric/ruler controls and continuous position trackpad.
- [x] Add persisted keyframe models, interpolation evaluation and keyframe capture/track display.
- [ ] Add draggable keyframe editing and Bezier graph editor.
- [x] Add Metal-backed Core Image effect rendering and a multi-layer composition compositor foundation.
- [x] Connect live playback scheduling and measured Auto preview quality adaptation.
- [ ] Add active render-stall recovery and direction-aware decode scheduling.
- [x] Make composition preview render resolution follow Auto/Full/Half/Quarter/Eighth quality tiers.
- [x] Reduce decoded-frame prefetch resolution to 540 px to lower CPU, memory and decode pressure.
- [x] Coalesce immediate composition preview renders during timeline scrubbing to avoid rendering every transient seek.
- [x] Reduce decoded-frame memory budget and JPEG cache encoding cost for lower-memory devices.
- [x] Add persisted effect stack, Radial/Zoom Blur control, shape and text layer models, vector point drawing and text styling controls.
- [x] Add a central effect category catalogue and category-filtered effect library.
- [ ] Complete advanced masks, SVG command coverage, layered PSD import and advanced effect graph.
- [x] Complete text typography controls and app-owned custom font installation.
- [x] Define the versioned .floweffect directory-package manifest and strict metadata validation.
- [x] Add bounded package loading, path/symlink checks, Metal kernel compilation validation and staged installation.
- [x] Add installed-package browsing, `.floweffect` folder import, package previews and manifest-driven parameter controls.
- [x] Persist package effects per layer with enable/disable, reorder, duplicate and remove controls.
- [ ] Merge package effects and legacy effects into one interleaved ordered layer stack with copy/paste and per-instance controls.
- [ ] Add a single-file .floweffect archive transport and package signing/trust policy.
- [ ] Fixture-tested FFX parsing/conversion; keep shader implementation internal.
- [ ] Implement first conservative FFX transform parser for 2D/3D transform properties and apply recognized values/keyframes on import.
- [ ] Add Twixtor-style temporal retiming effect with documented controls; do not claim compatibility with RE:Vision's proprietary optical-flow implementation.
- [x] Audio tracks, waveform generation and audio controls.
- [ ] Beat/transient detection and marker generation.
- [x] Export configuration, frame rendering, progress, cancellation, partial-file cleanup and synchronized audio muxing.
- [ ] Export queue, background/interruption recovery and export history.

## Media pipeline backlog
- [ ] Import progress, cancellation and duplicate detection.
- [x] Asynchronously inspect video/audio source durations and populate imported clip lengths in composition frames.
- [x] Add asynchronous cached image/video project thumbnail generation for Home and Projects cards.
- [ ] Add image duration/hold controls.
- [x] Add a bounded decoded CVPixelBuffer cache fed by AVPlayerItemVideoOutput for video preview frames.
- [x] Add idle frame prefetch, bounded cache pruning, memory-pressure cleanup and precomposition disk caching.
- [x] Add cached PCM waveform generation and source-trim-aware timeline waveform display.
- [ ] Add missing-media relinking.
- [ ] Asset cleanup and missing-media recovery.

## Release readiness
- [ ] Accessibility, localization, privacy and permission review.
- [ ] UI/integration tests and physical device matrix.
- [ ] Configure Apple signing and App Store Connect credentials for signed TestFlight builds.
- [ ] Verify signed archive and TestFlight upload only after credentials are configured.

## Current status
- The project is in engine development. Frame scheduling, decoded-video caching, Metal package execution, automatic bundled-effect discovery, manifest-driven package library controls, render cancellation, effect-aware cache identity, memory-pressure cleanup and a CADisplayLink-driven composition clock are implemented. The next milestone is unified ordered effect stacks, simultaneous visual-track playback and export.
- The timeline persists frame-addressed clips and markers, supports clip move/trim/split primitives and renders multiple clip segments under a shared playhead transform. The compositor now uses deterministic active-layer/source-frame scheduling, supersedable render request identities, resolution/effect-stack-specific precomposition cache variants, and package-backed layer effects. The deterministic monotonic composition clock is connected to the workspace playhead and frame-preview prefetch. AVMutableComposition/AVAudioMix now schedules audible multi-track audio against the composition clock, while selected-source AVPlayer remains the video decode fallback. Export, interactive clip gestures, image hold-duration controls and full composition-wide render-graph migration remain in progress.
- Project import currently supports Flow manifests only. After Effects .aep parsing and media bundling are not implemented.
- Active development branch: `test-flight`; active PR: #2.


## Editor interaction and multi-selection pass
- [x] Selecting one layer filters the timeline to that layer; deselecting restores the full layer list.
- [x] Multi-select mode exposes all layers and supports adding/removing layers from the selection.
- [x] Multi-selection header and floating action dock with select-all, clear, done, pull-to-playhead, spacing-preserving pull, and left/center/right alignment.
- [x] Layer action palette floats over the workspace instead of consuming a permanent layout row.
- [x] Full-screen preview has a dedicated playback interface and dismisses with a downward swipe.
- [x] Timeline expansion animates to a capped partial-height workspace rather than occupying the entire screen.
- [x] Nested composition graph, editable precompositions, and parent-composition navigation.
- [x] Alpha/luma track-matte relationships and transformed matte compositing.
- [x] Null parenting, group hierarchy, cycle prevention, and inherited transform evaluation.


## Engine progress: 2026-12-04

- [x] Add encrypted .flowpjf export/import. The package uses a password-derived key (PBKDF2-HMAC-SHA256, 200,000 rounds) and AES-256-GCM authenticated encryption. Passwords are never stored in the package.
- [x] Let users include or omit imported media during export. Import verifies the authentication tag before writing project files and rejects unsafe or missing media paths.
- [x] Import another saved project into the active composition as a nested project group, with an Include Media toggle and copied media paths.
- [x] Add Elements panel entries for Null, Adjustment Layer, Empty Group, Project, Auto Caption and Camera. Auto Caption remains disabled until the Whisper model/runtime is integrated.
- [x] Add vector drawing surface and trackpad point capture, plus a basic SVG point/path import entry.
- [x] Add persisted text styling controls for font size, colour, weight, italic, alignment, letter spacing and shadow.
- [x] Add an ordered per-layer effect model and first Radial/Zoom Blur effect using Core Image backed by a Metal CIContext.
- [x] Apply adjustment-layer effects to the already-composited lower tracks during composition rendering.
- [x] Route CPU and GPU diagnostics through the effect renderer and add a bounded memory-allocation assessment with preview-quality recommendation.
- [ ] Implement full SVG path command/style/group import and true layered PSD decoding.
- [ ] Integrate the Whisper transcription model, caption timing and editable caption tracks.
- [ ] Add null parenting, group child management, camera transforms and full adjustment-layer property semantics.
- [x] Connect multi-track audio to the composition playback clock.
- [ ] Connect the full composition video compositor and export pipeline to the same clock.


## Timeline, composition preview and cache
- [x] Make the ruler and main timeline surface draggable with a consistent left-drag/left-content direction.
- [x] Drag clips directly, snap to nearby clip boundaries and markers, and support playhead-based trim-in, trim-out and split.
- [x] Display selected-layer keyframes at frame positions and capture transform keyframes with selectable easing.
- [x] Add custom transform controls, shape sizing/fill controls and editable text styling.
- [x] Render active compositions from multiple visual layers, including media, shapes, text, nested precompositions, mattes, parenting and adjustment effects.
- [x] Add the Cache Frames When Idle setting. Pre-render the active composition and nested groups ahead of the playhead, reuse decoded source frames, and prune stale frame ranges.
- [x] Invalidate precomposition caches when the composition revision changes. Clear preview caches when the project closes, when the app enters the background, and at app launch.
- [x] Real-time multi-track audio mixing synchronized to the composition clock.
- [ ] Composition-level multi-track video preview synchronized to the same clock.
- [ ] Complete export pipeline with synchronized audio mixdown, queue recovery and history.
- [ ] Graph Editor with editable Bezier handles, keyframe selection/move/copy/paste and spatial motion paths.
- [ ] Frame blending, motion blur, 3D camera projection, full vector path editing and expanded effect graph.


## Rendering foundation: Phase 1

- [x] Add a shared render context that selects the CPU or Metal-backed Core Image backend and carries frame and output-size metadata.
- [x] Centralize Metal device, command queue, Core Image contexts, shader compiler, compute dispatcher, pipeline cache and texture pool ownership.
- [x] Add an ordered render graph and a composition-independent render executor for CIImage processing.
- [x] Route built-in layer effects through the render graph without changing their persisted effect models or parameter ranges.
- [x] Add Metal shader compilation, compute-pipeline caching, byte- and count-bounded reusable texture allocation, and compute dispatch primitives.
- [x] Add unit coverage for render-node ordering, render output dimensions and CPU fallback when Metal is unavailable.
- [x] Add simulator integration coverage for Metal kernel compilation, pipeline caching, compute dispatch, texture reuse, and all built-in Core Image effects.
- [x] Validate the rendering foundation with the iOS Simulator workflow. PR #2 run 47364548084 completed successfully: project specification validation and iOS Simulator build/tests both passed.
- [x] Connect package-backed Metal kernels to the render graph with an explicit, versioned shader input/output contract.
- [x] Add GPU texture conversion and render-target integration for package effects; Simulator pixel verification is pending.
- [x] Add ordered package render-graph nodes, request cancellation, stale-result suppression and bounded texture resource lifetime handling.

Phase 1 establishes reusable CPU/Metal rendering services, executes installed .floweffect kernels through the shared ordered effect graph, and routes package references from composition layers through that graph. The overall layer compositor still uses UIKit/Core Graphics for layer assembly; migrating the complete composition graph, verifying pixel-level GPU parity and integrating package browsing/controls remain separate milestones.


### Phase 1 validation status (2026-12-04)
- The initial Phase 1 simulator run exposed a Swift initializer function-reference mismatch in `MetalDeviceManager`; `RenderContext.swift` now uses an explicit closure.
- PR #2 workflow run `47364548084` completed successfully. Both `Validate project specification` and `iOS Simulator build and tests` passed.
- This validates compilation and the current automated test suite only. It does not validate physical-device GPU behavior, sustained playback, or export performance.


## Rendering and playback roadmap

### Phase 1: Shared rendering runtime and effect-package execution

**Completed implementation:** Shader ABI v1 is defined and validated. The contract specifies the Metal entry-point signature, texture slots and format, pixel-coordinate origin, colour space, parameter-buffer layout/order, bounds checks, and error behavior. Manifest version validation and regression tests are present. Simulator validation of the ABI commit is tracked separately.
Phase 1 is complete only when the shared renderer can execute built-in and installed package effects through one deterministic, cancellable frame-rendering path, with bounded resource ownership and regression coverage.

**Implemented on `test-flight`:** RGBA16Float CIImage/Metal conversion, ABI parameter packing and capacity validation, package-kernel dispatch through ordered graph nodes, shader-digest pipeline cache identity, pooled texture lifetime management, package-backed timeline layer references, stale render cancellation, and resolution/effect-stack cache identity. The previous Simulator workflow for head `bc078ea93c32aa74811c9d0f450b336545da3724` completed successfully: PR run `47390325164` passed both project-specification validation and iOS Simulator build/tests. The modular-effect changes on the current head require a new Simulator validation run.

- [x] Shared CPU/Metal render context, ordered graph and built-in Core Image effect routing.
- [x] Metal shader compiler, compute-pipeline cache, bounded texture pool and dispatch primitives.
- [x] Simulator tests for graph ordering, CPU fallback, Metal compilation/dispatch and built-in effects.
- [x] Initial simulator build and test validation (run 47364548084).
- [x] Define and document shader ABI v1: input/output textures, pixel format, coordinate origin, colour space, parameter buffer layout, thread bounds and failure contract.
- [x] Validate ABI metadata and reject unsupported shader contract versions before package installation.
- [x] Add CIImage-to-Metal texture conversion with explicit RGBA16Float format, top-left orientation, linear-sRGB conversion and premultiplied-alpha handling; Simulator pixel verification remains pending.
- [x] Execute installed package kernels using the ABI, cached pipelines and pooled render targets.
- [x] Add package-effect render graph nodes and deterministic parameter-buffer encoding.
- [x] Add render request identity, cancellation and stale-result suppression in the compositor; newer requests invalidate older decode/render results.
- [x] Integrate precomposition frame-cache keys with composition revision, frame index, output dimensions, linear-sRGB contract and effect-stack revision (composition revision).
- [x] Route per-layer and adjustment-layer package effects through the shared render graph while preserving the existing UIKit layer assembly path. Full composition-wide graph migration remains open.
- [x] Add package fixture, malformed ABI, parameter-capacity, cancellation identity, cache variant and legacy project decoding tests.
- [x] Add pixel-level texture orientation/colour round-trip test; Simulator verification is pending.
- [x] Add CPU/GPU pixel-parity coverage for built-in Core Image effects; device execution remains pending.
- [x] Trigger the iOS Simulator build/test workflow for each implementation batch. Continue independent work while a run is active, then inspect the latest run and fix failures before declaring the batch verified.
- [ ] Review the final diff and update architecture, limitations and version history.

### Modular effect catalogue and package runtime

- [x] Add a build-bundled FlowEffects directory and copy it into app/test bundles through XcodeGen.
- [x] Automatically discover bundled .floweffect folders, validate manifests, compare versions and shader digests, and install updates atomically.
- [x] Compile each bundled Metal shader into an isolated runtime MTLLibrary and cache its kernel/pipeline through the existing render runtime.
- [x] Drive the Effect Library categories and package parameter controls from manifests rather than a hardcoded catalogue.
- [x] Add a bundled Soft Glow package as the first end-to-end fixture.
- [x] Add tests that install and compile every bundled built-in package; current Simulator run is the validation gate.
- [x] Route all existing TimelineEffectKind values through bundled Metal shader packages while preserving old project and saved-stack decoding.
- [ ] Remove the legacy Core Image fallback and hardcoded effect parameter UI after a complete CPU fallback/migration strategy exists.
- [ ] Add keyframe animation for manifest parameters, with per-instance keyframes and host-side interpolation before shader parameter packing.
- [ ] Add declarative input-region expansion/output bounds for blur, glow and displacement effects in a versioned shader ABI v2.
- [ ] Add effect runtime capability metadata for precision, temporal dependencies, deterministic rendering and concurrent execution.
- [ ] Replace separate built-in/package effect arrays with one ordered effect-instance model so users can interleave all effects.
- [ ] Add shader package signing, publisher identity, permission/trust policy and safe update/rollback UI.
- [ ] Add static thumbnail validation and generated before/after previews to the bundled-effect build check.

### Phase 2: Real-time composition playback and export pipeline
Phase 2 builds on the shared renderer while Phase 1 composition-graph migration and regression hardening continue. The goal is one frame-accurate composition evaluator shared by preview and export, with synchronized audio/video playback and a recoverable export queue.

- [x] Introduce a deterministic composition playback clock using the project frame rate and monotonic host-time input.
- [x] Connect the clock to a CADisplayLink-driven workspace playhead, frame-accurate seeks and preview prefetch requests; selected-source AVPlayer supplies video decode while AVMutableComposition/AVAudioMix supplies synchronized multi-track audio.
- [x] Add deterministic active-layer and source-frame scheduling for visible tracks at a requested composition frame and integrate it with the compositor.
- [x] Resolve nested prefetch frame positions in both parent-to-child and child-to-parent frame rates; coalesce in-flight requests to the newest playhead frame and prefetch a bounded three-frame look-ahead.
- [x] Resolve source time from clip start, source-in and playback rate; add reverse and held-frame mapping with explicit clip/source-zero boundaries.
- [x] Persist measured source duration, clamp source-frame resolution and bound clip trim/split plus audio segments to valid source frames.
- [ ] Add reverse/hold audio playback semantics and pitch-preserving time stretch.
- [x] Use asynchronous AVAssetImageGenerator decoding, bounded decoded-frame caches and cancellable prefetch around the playhead; cancel obsolete requests after seeks, project changes and playback stops.
- [ ] Add decode concurrency limits and measured prefetch windows for multi-track playback.
- [x] Composite simultaneous tracks bottom-to-top so higher track indices appear above older layers, with visibility, solo/hide preview filtering and transform opacity.
- [x] Add eight persisted blend modes and include blend settings in composition render/cache identity.
- [x] Synchronize audio track scheduling to the same composition clock, including gain, mute, trim, playback rate and fades.
- [ ] Mix audio to a defined PCM format and sample-rate timeline for export; handle gaps, overlaps and end-of-composition boundaries.
- [x] Add play, pause, seek, loop and AVAudioSession interruption/route-change handling.
- [ ] Add step-frame controls and active render recovery after render stalls.
- [x] Add adaptive Auto preview quality based on measured render latency, device memory and thermal pressure; explicit user-selected quality remains authoritative.
- [x] Implement export settings for dimensions, frame rate, H.264 codec, bitrate and colour format.
- [x] Render export frames through the composition evaluator and shared render graph used by preview.
- [x] Encode video with AVAssetWriter, mix scheduled multi-track audio with AVMutableComposition/AVAudioMix, and mux the mixed audio into the MP4 with AVAssetExportSession.
- [x] Add export progress, cancellation and partial-file cleanup.
- [ ] Add export queue, background/interruption handling and atomic finalization.
- [ ] Persist export history and recover or clean incomplete jobs after relaunch.
- [x] Add AVFoundation audio-mix and export-mux integration tests using generated CAF source assets.
- [x] Add deterministic video export and audio-mux integration tests.
- [ ] Validate sustained audio/video timing on physical devices.
- [ ] Profile memory, frame latency and export throughput on supported physical devices before claiming real-time or performance targets.

### Execution order and validation gate
1. Keep Phase 1 package execution, full composition-graph migration and regression hardening moving together; do not expose partially rendered output.
2. Build Phase 2 services in parallel where dependencies permit, then connect the clock, frame scheduler, compositor and AVFoundation playback into one live path.
3. Implement audio synchronization/mixdown and export as connected vertical slices after frame timing and compositing contracts are stable.
4. Every code batch must trigger the repository's iOS Simulator workflow. Continue independent implementation while workflows run, then inspect the latest run, fix failures and rerun.
5. Do not mark a phase complete based on scaffolding, compilation alone, or documentation. All listed acceptance checks and regression tests must pass.

- [x] Hold the nearest valid composition frame for up to six frames when the next playback render is late, with cache identity isolated by composition, revision and visibility state.


### Composition export
- [x] Add frame-by-frame H.264 MP4 export from the composition renderer with explicit output dimensions, frame rate, bitrate, progress reporting and cancellation.
- [x] Propagate export resolution through nested compositions and video decoding; isolate render cache variants by output size.
- [x] Add synchronized multi-track audio mixdown and muxing to exported MP4.
- [x] Add export resolution/frame-rate/quality controls, progress/cancel presentation, Photos save and share workflow.
- [ ] Verify full-resolution export performance and memory limits on iPhone X-class and newer devices.

### AE and Alight Motion parity research follow-up
- [x] Research public After Effects effect SDK, SmartFX pre-render/input-region contract, GPU/MFR capabilities and Alight Motion effect/keyframe/stack workflows.
- [ ] Add per-effect parameter keyframes and host-side frame evaluation.
- [ ] Implement a unified ordered effect-instance stack with effect copy/paste.
- [ ] Design shader ABI v2 region-of-interest and output-bounds declarations.

## Active milestone: engine wiring, timeline UX, media and project packages

User-requested acceptance criteria, in priority order:

### Playback and preview performance
- [x] Connect the composition compositor to the live preview through exact-frame cache lookup, nearest-frame fallback, coalesced prefetch targets and stale-request rejection.
- [ ] Add direction-aware prefetch; current prefetch coalesces to the newest requested frame and Auto preview resolution adapts to measured render latency.
- [x] Bound decoded-frame and image caches for 4 GB devices, cap decoder generators, adapt Auto preview size to memory/thermal state, and release resources on close and memory warning.
- [x] Adapt Auto preview dimensions to device memory and thermal state while preserving explicit Full/Half/Quarter/Eighth choices.
- [ ] Validate frame pacing, memory and thermal behavior on the iPhone 11; simulator success is not physical-device evidence.

### Timeline interaction and layer presentation
- [x] Pinch out to zoom in and expand the timeline; pinch in to zoom out and compress it.
- [x] Reduce layer rail width and row height; use compact source-type icons and truncated names.
- [x] Ensure newly created layers appear above existing layers in timeline ordering and compositing, including root media synchronization.
- [x] Tapping unused timeline space clears active layer selection.
- [x] Add Settings > Editing option to show all layers with an active highlight or filter to the active layer.
- [x] Confirm effect/property ruler gestures increase values on rightward movement and decrease on leftward movement.

### Media and editing engines
- [x] Add asynchronous metadata inspection for filename, file size, dimensions, aspect ratio, frame rate, codec, bitrate and media type.
- [x] Replace Extract Audio placeholder with AVFoundation M4A extraction, a linked audio layer and original-video audio muting to avoid duplicate playback.
- [x] Wire clip speed UI to persisted playbackRate, duration recalculation, preview, audio scheduling and composition export.
- [x] Wire Precompose to the nested-composition engine, preserve clip timing and transforms, and remove dangling cross-composition parenting/matte references.
- [ ] Add undo/redo, missing-media relinking and project recovery after core edit actions.

### Shapes and typography
- [x] Connect Move & Transform to persisted anchor, position, scale, rotation and opacity values used by preview and export.
- [x] Connect Border & Shadow controls to persisted layer appearance and compositor rendering.
- [x] Register persisted custom fonts during app startup so preview and export resolve them before the font panel opens.
- [x] Preserve original filenames for Photos video and image imports by copying into per-item temporary directories.
- [x] Add synchronized multi-track audio mixdown and muxing to exported MP4, with an export integration test.
- [x] Composite timeline layers bottom-to-top so higher track indices appear above older layers.
- [x] Replace the shape confirmation dialog with a dedicated grid picker for 23 shape primitives.
- [x] Extend the shape model and renderer with editable fill, stroke, dimensions and rounded-rectangle geometry.
- [x] Add app-owned TTF/OTF/TTC font import, Core Text registration and persisted font metadata.
- [x] Add a dedicated font picker and connect font family, size, weight, style, alignment, tracking, leading and text shadow to the renderer.

### Project package format correction
- [x] Replace new .flowpjf exports with a password-free, versioned LZFSE-compressed and Base64-encoded package format.
- [x] Explicitly document that encoding is not cryptographic protection and cannot prevent reverse engineering.
- [x] Keep bounded package sizes, path validation, SHA-256 corruption checks and legacy v1 AES-GCM import behind a legacy-only password prompt.
- [x] Remove password creation and password prompts from new package export/import; only legacy v1 imports request a password.

### Deferred follow-up requested by the user
- [x] Research official After Effects effect SDK and Alight Motion public workflows, then document effect identity, descriptions, parameter naming/units/defaults/ranges, keyframe behavior and stack ordering.
- [x] Document effect package authoring, validation, compilation, build-time bundling and runtime installation.
- [ ] Remove the remaining hardcoded TimelineEffectKind/CPU effect registry so package discovery is the single source of truth.
- [ ] Add typed parameter controls, parameter keyframes and one interleaved ordered stack for built-in and third-party effects.
- [ ] Add plugin author/description/version detail UI and effect/stack copy-paste.
- [ ] Continue FFX parsing only after the engine/UI milestone is stable.

- [x] Generate cached PCM peak waveforms for audio assets and draw source-trim-aware waveforms in timeline clips.
- [x] Cancel background waveform extraction on app background/close and resume from disk cache on foreground.
- [ ] Add waveform zoom/detail levels, beat/transient detection and marker generation.


## Active task: real-time preview profiling and optimization

- [x] Instrument compositor frame renders and exact/nearest precomposition cache lookups with os_signpost.
- [x] Confirm nonisolated async compositor work runs on the generic executor when awaited from the MainActor prefetch task; no MainActor isolation is applied to the render hot path.
- [x] Remove synchronous precomposition disk decode and nearest-frame dictionary scans from the SwiftUI view body.
- [x] Move media/precomposition decode, JPEG encode/write and cache directory maintenance off the main actor.
- [x] Add a sorted per-composition frame index with binary-search nearest-frame lookup.
- [x] Batch all package effects in one layer stack into one Metal command buffer and await completion asynchronously.
- [x] Move layer transform, opacity, shadow, matte and blend composition into a CIImage graph with one final frame CGImage materialization.
- [x] Use source-frame tolerance during real-time playback/prefetch and exact decode for paused/export frames.
- [x] Memoize effect-stack signatures by composition revision.
- [x] Use BGRA8Unorm for preview Metal textures and RGBA16Float for final/export, preserving conservative low-memory limits.
- [x] Serialize AVAssetImageGenerator dictionary access across concurrent render/cancel/release and separate exact/realtime generator identities.
- [x] Correct track-matte precomposition ordering so the matte remains in the parent composition and the fill is nested.
- [x] Fix async Metal package pipeline cache-key interpolation so each package version and shader digest resolves to its own pipeline.
- [x] Move media-frame cache pruning and full cache deletion off the main actor.
- [x] Serialize debounced project writes and background flushes so an older in-flight write cannot overwrite the latest snapshot.
- [x] Correct matte precomposition ordering for both default external-matte selection and explicit exclude-top-layer mode.
- [x] Saturate extreme finite seconds-to-frame conversions and protect clip/layer end-frame arithmetic from integer overflow.
- [x] Respect transient solo/hidden layer selection in the synchronized audio preview mix.
- [x] Preserve disk-backed preview and project-thumbnail caches across application launches.
- [x] Move project-package reads, decoding, media packaging, encoding and import copies off the Projects UI path with visible activity feedback.
- [x] Download iCloud placeholders before duplicate fingerprinting so duplicate reuse is not skipped for cloud-only files.
- [x] Fall back to a video's first frame when the preferred thumbnail timestamp is outside a short clip.
- [x] Remove obsolete duplicate font-library initialization and clean Swift concurrency/deprecation warnings in the preview/audio path.
- [x] Reject stale timeline-cache coverage results when the active preview variant changes.
- [ ] Run and pass the complete iOS Simulator suite on the final combined audit commit.
- [ ] Capture Instruments signpost traces and compare per-frame render/cache costs on physical iPhone X/A11 hardware and a newer iPhone.
- [ ] Validate image orientation, transform/matte/blend parity and memory behavior on representative projects.

## Active task: import, persistence and repository regression pass

- [x] Make file import asynchronous while preserving security-scoped access and all existing path checks.
- [x] Add iCloud download state, per-file progress, validation, duplicate decisions and retryable per-file failures.
- [x] Generate and display cached media-derived project thumbnails.
- [x] Debounce/coalesce edit saves and flush pending saves on backgrounding and editor close.
- [x] Move the asynchronous save path's JSON encoding and atomic write off the main actor; add rotating .json.bak recovery.
- [x] Reduce duplicate package-export buffers with file-backed media entries while preserving the v2 package schema and compression/checksum behavior. The final payload remains memory-resident.
- [x] Fix partial media-copy rollback in project merge.
- [x] Audit compositor synchronization and preview-cache I/O; serialize generator access and move cache file maintenance off the main actor.
- [ ] Add semantic validation for decoded project manifests and package payloads before accepting their model graph.
- [ ] Move large .flowpjf reads, decode/encode and media packaging off the project-library UI path.
- [x] Ensure duplicate detection downloads iCloud placeholders before computing the fingerprint.
- [x] Align implementation and limitation documentation.
- [ ] Run and wait for the iOS Simulator workflow after the full implementation batch.

## Active task: synchronized preview and timeline interaction remake

- [x] Remove normal-playback raw-layer fallback; show a rendering state until a composited frame is ready.
- [x] Restrict raw single-source display to explicit solo/isolation mode and identify it with a visible isolation label and border.
- [x] Retain the last valid composited frame for the current composition identity while a newer frame is loading.
- [x] Route all direct-edit preview invalidations, including built-in and package effect changes, through the interactive refresh path.
- [x] Use one center-locked TimelineCoordinateSpace for ruler ticks, markers, cache coverage, playhead and clip lanes.
- [x] Rebuild track presentation with a primary visual row, lower visual layers, grouped audio rows, duration-scaled clips, draggable trim handles and in-row keyframe diamonds.
- [x] Add asynchronous green-memory/blue-disk preview cache coverage directly beneath the ruler.
- [x] Add preview publication signposts with requested/displayed frame and isolation state.
- [ ] Run and pass the complete iOS Simulator suite on the final timeline/preview commit.
- [ ] Capture Instruments playback/effect traces and validate the approximately 220 ms interactive refresh target on physical hardware.
- [ ] Review touch gesture arbitration, trim behavior and layout on iPhone X/iOS 16 and a newer device.


## Active task: preview cache and rasterization regression fixes
- [x] Fix long visibility/quality cache variants and include render dimensions in decoded media-frame cache identity.
- [x] Downsample and cache image layers; cache shape and text raster output by serialized content/style and render dimensions.
- [x] Skip unsupported package effects on CPU and preserve unaffected layer rendering.
- [x] Remove confirmed unreferenced compositor/cache prefetch implementations.
- [x] Add pixel-level golden transform regression coverage for anchor, position, rotation and scale combinations.
- [ ] Run the iOS Simulator build/test workflow and inspect the result; capture physical-device os_signpost traces before claiming frame-time improvements.

### Effects ABI v2
- [x] Keep ABI v1 packages and scalar packing intact while adding explicit ABI v2 validation and typed parameter serialization.
- [x] Add a 16-byte header, 32-byte typed records, path-point buffer and declared v2 dependency limits.
- [x] Persist typed parameter values separately from legacy scalar values.
- [x] Add grouped typed parameter controls for numeric, boolean, enum, colour, point, path, layer and reset-button parameters; typed keyframe interpolation remains open.
- [x] Add and validate the v2 render-contract schema and its layer, temporal and region limits.
- [ ] Connect layer-reference texture binding and render-graph dependency scheduling.
- [ ] Apply input-padding/output-expansion metadata to texture allocation and coordinate mapping.
- [ ] Add temporal frame checkout, dependency revisioning and temporal cache identity.
- [x] Migrate all eight shipped GPU effect packages to ABI v2 and align their display names/categories with Adobe's public taxonomy.
- [ ] Audit each built-in effect's exact Adobe property set, defaults, ranges, units and render semantics; keep Flow-specific effects explicitly labelled.
- [ ] Pass the full simulator suite after the complete effects/UI migration.

- [x] Verify public After Effects effect names/categories against Adobe's effect list and community discussions; document the reference set and compatibility boundary.
- [ ] Audit every shipped effect's actual parameter set, range, units, render semantics and multi-frame behavior before declaring it After Effects-compatible.

- [x] Gaussian Blur: add Blurriness, Blur Dimensions and Repeat Edge Pixels controls with matching shader behavior; exact Adobe range parity remains under review.
- [x] Replace the custom Hue Shift package presentation with Hue/Saturation Master and Colorize property groups.
- [ ] Brightness & Contrast: verify modern/legacy curves against Adobe reference renders; the Use Legacy switch and shader branch are present.
- [x] Glow: implement the documented base threshold/radius/intensity/dimensions/source/color controls; Glow Operation and color-loop controls remain incomplete.
- [x] Radial Blur and Invert: align the public property names and supported option sets with Adobe's documented controls; shader-level parity remains to be fixture-tested.


## Effects system parity and controls
- [x] ABI v2 typed parameter controls support Boolean switches, enum menus, colors, points, paths and numeric controls.
- [x] Effect Controls provides a per-instance enable switch and collapsible parameter groups.
- [ ] Rebuild each bundled effect against documented After Effects property names, defaults, ranges and render semantics.
- [ ] Validate each Metal shader against reference renders and add deterministic fixture tests for every effect.
- [ ] Integrate layer references, temporal frame dependencies and non-default output bounds into actual render scheduling before advertising those capabilities.

- [x] Rebuild Invert with typed Channel selection (RGB, per-channel, HLS, YIQ and Alpha) and Blend With Original.
- [x] Rebuild Glow with typed threshold, radius, intensity, source, dimensions, composite and A/B color controls.
- [ ] Complete Glow Operation and color-loop compatibility; verify Glow against Adobe reference renders.
- [x] Preserve legacy Glow Threshold values when migrating the normalized 0–1 scale to the native 0–100 percentage control.
- [x] Add Low, Medium and High antialiasing choices to Radial Blur; document that this is an Flow quality extension beyond Adobe's Draft/Best quality control.
- [x] Preserve manifest group and parameter order in the generated Effect Controls UI.
- [x] Add Glow Operation menu and Metal blend modes for Add, Screen, Color Dodge, Lighten, Multiply, Overlay, Soft Light and Hard Light.
- [x] Correct Glow Radius to scale the shader's sample footprint in pixel units.
- [ ] Complete Adobe Glow Operation choices, arbitrary maps and Color Looping/Loops/Phase/A & B Midpoint.
- [x] Fix composition layer affine transform coordinate conversion; the combined anchor/position/non-uniform scale/rotation golden case had exposed a horizontal translation error.
- [x] Fix Brightness & Contrast Metal output constructor so the package compiles on the iOS Simulator.
- [x] Replace async-context DirectoryEnumerator iteration with explicit nextObject() traversal and remove redundant await in import progress reporting.
- [ ] Re-run full simulator suite after the transform and Metal shader fixes; investigate any remaining failures before completion.
- [x] Normalize Metal texture output construction across Gaussian Blur, Invert, Hue/Saturation and Radial Blur to use explicit half-vector conversions.
- [x] Correct Gaussian Blur Repeat Edge Pixels=false behavior to include out-of-bounds zero samples in the kernel weight.
- [x] Expand Invert to the documented RGB, HLS, YIQ and Alpha channel groups and correct Blend With Original semantics (0% full effect, 100% original).
- [x] Migrate saved Invert blend values from the previous inverted scale while preserving old package versions.
- [x] Resetting all or one effect parameter group now clears the affected keyframes as well as values.
- [x] Order Effect Browser categories by Adobe's public category order, with Flow-specific categories after them.
- [x] Replace the GLSL-only radians() helper in Radial Blur with an explicit Metal-compatible degree-to-radian conversion.
- [ ] Re-run the simulator suite after the Radial Blur Metal compiler fix.
- [x] Add Channel Control selection for Master, Reds, Yellows, Greens, Cyans, Blues and Magentas to Hue/Saturation.
- [x] Add manifest-driven conditional Effect Controls groups so only the selected Hue/Saturation channel is shown; Colorize controls appear only when enabled.
- [ ] Add editable Channel Range graph controls and validate per-channel Hue/Saturation against Adobe reference renders.


## Active task: playback preview and timeline interaction regression

- [x] Make composition playback independent of selected-layer AVPlayer availability; enable the transport when a composition is active.
- [x] Render the requested composition frame on cache miss, coalesce to the latest requested frame and reject stale render publications.
- [x] Pre-cache a bounded frame window around the playhead and use the compositor's actual adaptive render scale for cache lookup and coverage.
- [x] Publish source and composition frames to memory before asynchronous disk persistence; use memory-only source lookups and skip disk writes for transient playback frames.
- [x] Reorder timeline layers vertically from a dedicated drag handle and clip body, preserving compositor track order and audio/visual grouping.
- [x] Clamp live clip drag preview and committed positions to frame zero; retain snapping to markers and clip edges.
- [x] Derive timeline extent from composition duration and the maximum layer/clip end frame.
- [x] Add regression tests for playback without a selected player, memory-only cache coverage, timeline duration and layer reordering.
- [x] Fix the invalid Hue/Saturation typed parameter identifiers that caused bundled package validation and GPU parity tests to fail.
- [ ] Run the full iOS Simulator suite and keep fixing regressions until green.
- [ ] Record remaining physical-device 60 fps profiling requirements; do not claim measured 60 fps without an iPhone X/A11 trace.

- [x] Use clip-aware duration for nested composition preview and export.
- [x] Permit bounded late-frame display and adapt Auto quality from foreground render timings.
- [x] Make the right-edge layer movement grip interactive and high-priority.
- [x] Await asynchronous cache writes in disk-restoration tests and verify memory-only cache coverage.
- [x] Bound in-memory cache indexes during playback while deferring disk pruning and disk enumeration until pause.
- [x] Request display-link updates at the composition frame rate, capped at 60 Hz.
- [x] Use a single compositor-owned render-timing path for Auto quality adaptation.
- [x] Replace repeated per-layer media scans with an ID-indexed lookup; keep the movement grip independent of the selection button.
- [x] Confirm all simulator tests green after these fixes (CI run #1172: 139 tests, 0 failures).


## User issue sweep: 2026-12-05

- [x] [P1] Prevent 960x540 preview proxies from being selected when the requested preview raster exceeds the proxy's maximum long edge; preserve original media for Full/high-resolution preview and all export.
- [x] [P3] Use a shared center-anchor coordinate helper for ruler labels, markers and keyframe diamonds.
- [ ] [P13] Verify orientation with asymmetric source/output fixtures through decoded source, compositor output, pixel buffer and encoded MP4; only change transforms at the boundary proven incorrect.
- [ ] [P2] Audit and refresh every existing screen while keeping unavailable engine capabilities hidden or disabled with an explicit reason.
- [ ] [P5] Add layer-info-column swipe range selection with additive selection and gesture arbitration against row taps/reordering.
- [x] [P4]/[P16] Existing horizontal clip-body drag and frame-zero clamping retained; add focused regression coverage and verify snap/commit behavior.
- [ ] [P14] Split the right-hand clip segment into a new media layer immediately above the original; preserve source in/out and layer rendering state; add undo/redo coverage.
- [ ] [P15] Verify leading/trailing trim frame bounds and snapping; prevent zero/negative duration.
- [ ] [P6] Make RAM/disk cache coverage status readable and ensure updates track the active preview identity.
- [ ] [P7] Reduce SwiftUI ruler view churn with a bounded drawing path and improve visible tick density at all zoom levels.
- [ ] [P8] Add available storage, estimated output size, elapsed/remaining render time and a live countdown.
- [ ] [P9] Profile the current compositor/encoder path before changing scheduling or encoder strategy.
- [ ] [P10] Rename user-facing Export workflow to Render and introduce a persistent render queue with truthful states.
- [x] [P12] Audio mixdown and MP4 muxing are already implemented; correct stale UI/documentation that claims otherwise and add A/V regression checks.
- [ ] [P11] Do not add a separate rendering engine unless P9 profiling identifies a concrete bottleneck that the current AVFoundation/VideoToolbox path cannot address.

### Batch verification
- [ ] Batch A simulator suite after [P1], [P3], [P13].
- [ ] Batch B simulator suite after [P4], [P5], [P14], [P15], [P16].
- [ ] Batch C simulator suite after [P2], [P6], [P7].
- [ ] Batch D simulator suite after [P8], [P9], [P10], [P12]; [P11] only if profiling justifies it.

### Implementation progress: 2026-12-05

The following implementation changes are in the branch; completion remains gated on the full Simulator workflow:

- [P5] Layer-info-column vertical swipes now select a contiguous range and preserve the existing selection as an additive set. The gesture is isolated to the metadata column and uses a 14-point vertical threshold.
- [P14] Splitting a media clip now keeps the left segment on the source layer and places the right segment on a new layer directly above it. The new layer receives a distinct media identity while reusing the original media path and proxy metadata.
- [P14] Added bounded project-snapshot undo/redo history for all observed project edits, including split, with a maximum of 20 in-session snapshots.
- [P15] Leading/trailing trim handles snap to nearby markers and other clip edges and clamp to valid frame boundaries.
- [P6] Cache strip now reports memory-resident and disk-resident frame counts.
- [P7] Ruler ticks/labels are drawn through one bounded Canvas pass; tick density is reduced at zoom levels where labels would overlap.
- [P8] Render UI now reports available storage, estimated output size, elapsed time and a progress-derived remaining-time estimate. Audio mix and mux stages contribute progress rather than leaving the countdown frozen at video completion.
- [P9] Added separate render-frame and writer-append signposts. Physical-device Instruments profiling remains required before changing the encoder architecture.
- [P10] Added a persistent sequential render queue with queued/rendering/done/failed/cancelled states, queue reordering, pause-after-current, cancellation, retry and completed-output sharing. Interrupted jobs are requeued after partial output cleanup.
- [P2] Removed inactive controls for 3D conversion/camera, shutter-sampled motion blur, Auto Caption, PSD import, unfinished settings tabs and unsupported layer actions. The current settings surface exposes only active Format and Preview controls.
- [P13] Added asymmetric encoded-MP4 and rotated-source fixtures comparing NV12 decode orientation against AVAssetImageGenerator's preferred-transform output.

No issue above is marked verified until the Simulator build and test suite passes on the final implementation commit. Physical iPhone orientation, gesture and sustained-performance checks remain separate.


## Engine implementation program: UI-to-engine completion

The editor must not expose controls that only mutate presentation state. Every visible tool must be backed by persisted model state, deterministic evaluation, rendering/playback integration, and regression tests. If a feature is not ready, hide it or show an explicit unavailable state until its capability is implemented.

### Phase A: correctness and interaction contracts
- [x] Re-verify preview proxy selection against Auto/Half/Quarter/Eighth and Full quality; Full must use original media and export must always use original media.
- [x] Prove export orientation with an asymmetric color-quadrant fixture through CGImage -> CVPixelBuffer -> MP4 -> AVAssetReader. Fix only the boundary demonstrated by the fixture.
- [x] Keep ruler, playhead, marker, clip and keyframe positions on one center-anchored frame-to-x transform.
- [x] Add gesture tests for horizontal clip movement, edge trimming, vertical layer reorder and layer-column range selection; test gesture arbitration on iPhone and iPad.
- [x] Verify split creates an independent right-side layer, preserves the original media source, shifts track order correctly and undo restores the pre-split project.

### Phase B: animation and scene graph
- [ ] Introduce a versioned, backward-compatible 3D transform model: XYZ position/anchor/scale, orientation and independent X/Y/Z rotation.
- [ ] Implement deterministic 3D transform evaluation and parent-chain composition; preserve existing 2D transform results for legacy projects.
- [ ] Implement a real camera model with projection, field of view, near/far planes and animated camera transform; connect camera selection and preview/export projection.
- [ ] Persist layer visibility, solo, lock, motion-blur enablement, camera/3D state and keyframe-track visibility instead of relying on transient view state.
- [ ] Add typed keyframe interpolation with cubic Bezier temporal handles and spatial tangents; add keyframe move/copy/paste and a Graph Editor.
- [ ] Implement undo/redo command transactions for timeline, layer, effect, keyframe and composition edits; coalesce continuous drags and persist recovery-safe snapshots.

### Phase C: composition and effects runtime
- [ ] Unify built-in and installed package effects into one ordered, versioned effect-instance stack with per-instance typed parameters, animation, copy/paste and cache identity.
- [ ] Add render planning with declared input dependencies, temporal look-back/look-ahead and output bounds before pixel execution.
- [ ] Implement editable mask paths, feather/expansion, alpha/luma modes and mask animation; preserve existing track-matte behavior.
- [ ] Implement temporal motion blur from evaluated transform samples and shutter settings; never approximate it with a static Gaussian blur.
- [ ] Implement frame blending and frame-rate-aware retiming; label optical-flow interpolation as an approximation unless a real optical-flow engine is integrated.
- [ ] Complete synchronized multi-track visual playback using bounded decode sessions, frame scheduling and cancellation; preserve audio clock synchronization.
- [ ] Profile the GPU-first composition target and CVPixelBufferPool/CVMetalTextureCache path before replacing the existing compositor. Keep a tested fallback.

### Phase D: media, audio and interchange engines
- [ ] Integrate an on-device Whisper transcription runtime with model download/storage, cancellation, language selection, timestamps and editable caption layers. Auto Caption remains unavailable until end-to-end tests pass.
- [ ] Add beat/transient analysis from decoded PCM and optional marker generation; make analysis cancellable and cache results by media fingerprint.
- [ ] Complete SVG path command, style and group import with bounded parsing and fixture coverage.
- [ ] Add layered PSD decoding only through a maintained, compatible parser or documented native implementation; preserve layer order, visibility, opacity and blend modes.
- [ ] Add missing-media relinking and asset cleanup with path validation and recovery tests.

### Phase E: UI completion and release validation
- [ ] Audit every editor control against a capability registry and the underlying model/service call. No decorative or transient-only controls may imply persisted functionality.
- [ ] Keep the Flow visual system; use After Effects and Alight Motion only as interaction/feature references.
- [ ] Complete accessibility, Dynamic Type, VoiceOver, iPad layout, iPhone X/iOS 16 fallback and physical-device performance validation.
- [ ] Update architecture, design, research, bug ledger and this task plan after each completed engine batch.

### Engine acceptance gate
A feature is complete only when model persistence, frame/time evaluation, preview behavior, export parity, cancellation/error behavior and targeted tests are all verified. UI availability must be driven by implemented capability, not by a planned feature name.


## Verified CI baseline: 2026-12-05

- [x] Workspace SwiftUI presentation split into smaller typed subviews; render-queue service is initialized by the export panel.
- [x] Preview proxy tests now enforce that Full quality uses original media and that a 540p proxy is not upscaled beyond its maximum long edge.
- [x] Rotated video frames use a preferred-transform-correct fallback while the native NV12 transform path remains a performance follow-up.
- [x] CGImage-to-CVPixelBuffer conversion preserves the CGImage's existing upright pixel row order; no extra vertical flip is applied.
- [x] Asymmetric pixel-buffer and encoded-MP4 orientation regression tests pass.
- [x] Render queue recovery fixture creates its temporary directory before writing the partial output.
- [x] Audio export regression test validates decoded PCM coverage rather than relying on compressed packet grouping.
- [x] Split-layer regression test validates the shape layer's track order without assuming that shape layers contain media clips.
- [x] GitHub Actions Test Run: 165 tests, 0 failures.


## Cache diagnostics follow-up

- [x] Replace URL-backed ImageIO cache reads with detached Data-backed decoding so a normal missing cache frame does not emit an ImageIO file-open error.
- [x] Make the timeline cache strip readable and show memory/disk frame counts plus whether the playhead is cached.
- [ ] Verify cache coverage and indicator updates on-device during play, pause, scrub and cache invalidation.


## Editing settings engines

- [x] Add functional clip-boundary snapping and independent magnetic playhead/marker snapping controls.
- [x] Add keyframe-all-unlocked-layers behavior using the active composition frame rate.
- [x] Add a remove-empty-gaps engine that preserves source in-points, durations and existing overlaps.
- [x] Add Editing and Import project-settings tabs; proxy controls now live under Import.
- [ ] Verify these gestures and settings on iPhone and iPad hardware.

## Proactive memory management

- [ ] Verify DispatchSource warning/critical delivery and iOS memory-warning coexistence in Simulator and on-device.
- [ ] Verify live available-memory budget recalculation, including zero headroom and foreground recovery, preserves physical-memory fallback tiers and updates all three cache limits.
- [ ] Verify warning pressure performs bounded LRU trimming and one-tier preview-quality reduction without cancelling foreground playback or invoking the full teardown.
- [ ] Verify critical pressure and didReceiveMemoryWarningNotification preserve the existing cancel/releaseResources/videoFrameDecoder.cancelAll teardown chain.
- [ ] Verify Settings reports preview-frame, decoded-frame and pooled-Metal occupancy and both manual purge actions preserve project files and imported media.
- [ ] Verify export trims editor and export caches before rendering and restores the current live budgets after success, failure and cancellation.
- [x] Add regression coverage for fallback/live budget calculations, zero headroom, cache cost accounting, Metal pool reuse and export lease restoration.
- [x] GitHub Actions iOS Simulator build and test passed: 178 tests, 0 failures on commit f9779636.
- [ ] Profile memory headroom, peak export memory and pressure recovery on iPhone X/A11-class and iPhone 11 hardware.


## Effect ABI v2 render-contract completion

- [x] Add a pre-render region planner that computes required input region and output bounds from the requested output region plus manifest padding/expansion.
- [x] Add ABI v2 render-context buffer and extended Metal texture bindings for region, temporal and layer inputs.
- [x] Add temporal look-back/look-ahead declarations, composition-boundary resolution, temporal frame caching and render-plan cache identity.
- [x] Resolve `.layer` typed parameters through the composition dependency graph; render dependencies first and reject missing references/cycles.
- [x] Include installed package shader digests and render-contract declarations in the compositor effect-stack cache identity.
- [ ] Run the complete iOS Simulator suite green after this ABI v2 batch.
- [ ] Validate extended MSL texture-array binding and partial-region output on Metal-capable physical devices.
- [ ] Profile command-buffer batching for compatible extended effect stacks.

## Built-in effect library research gate

- [x] Review Adobe effect documentation and SmartFX pre-render guidance.
- [x] Decode the available real FFX samples and record hashes, effect identities and observed parameter values.
- [ ] Obtain matching decoded presets for Curves, Levels, Color Balance, Tritone, Bilateral Blur, Directional Blur, Displacement Map, Turbulent/Fractal Noise, Mesh Warp, Find Edges, Mosaic, Posterize, Cartoon, Echo, Time Displacement and Posterize Time.
- [ ] Author new `.floweffect` manifests only after the matching documentation and decoded preset evidence is recorded.


## Requested animation, audio, shape/text, and export engine expansion (2026-12-06)

### Phase 1: Graph Editor and per-keyframe Bezier easing
- [x] Replace stored fixed easing cases with per-dimension ease-in/ease-out speed and normalized influence arrays; retain a legacy decode/source adapter for existing projects.
- [x] Reconstruct Bezier control handles from speed, influence and frame span; solve the time component before evaluating each value dimension.
- [x] Add a native SwiftUI Graph Editor with property/dimension selection, draggable value keyframes and draggable incoming/outgoing ease handles.
- [x] Connect selected-layer Graph Editor edits to project persistence and composition invalidation.
- [x] Add legacy decode, per-dimension evaluation and handle round-trip regression tests.
- [ ] Run the full iOS Simulator build/test workflow against the final phase commit; fix all failures before phase acceptance.

### Phase 2: Layer-level time remapping
- [x] Add optional layer-local time-remap keyframes and Nearest Frame / Frame Blend modes; projects without remap data keep existing clip source-frame behavior.
- [x] Evaluate remap curves in TimelineFrameScheduler and return source-frame samples.
- [x] Decode and blend adjacent source frames for Frame Blend preview; this is frame blending, not optical flow.
- [x] Add a layer Time Remapping panel that edits the curve through the Graph Editor.
- [x] Include remap source ranges in preview cache retention and preserve remap metadata through precompose/split model paths.
- [x] Add nearest/blended source-frame regression tests.
- [ ] Run the full Simulator suite and validate non-monotonic remap, clip boundaries, nested compositions, frame blend, and cache invalidation.

### Phase 3: Audio automation and effect chain
- [x] Add optional per-layer audio gain keyframes and map them to root-composition frame time.
- [x] Combine keyframed gain and existing fade envelopes into AVMutableAudioMix automation.
- [x] Include complete audio automation data in the audio-mix cache signature.
- [x] Add gain keyframe and Graph Editor controls to Audio Settings.
- [x] Research official After Effects Parametric EQ, Reverb and Delay control names; document that the public AE docs do not specify numeric bounds for those effect controls.
- [x] Record Alight Motion evidence limits: official retrieved docs establish audio extraction/resampling, not a Parametric EQ/Reverb/Delay chain.
- [x] Add AVAudioUnitEQ/AVAudioUnitReverb/AVAudioUnitDelay package models and per-layer AVAudioEngine routing.
- [x] Integrate the shared AVAudioUnit effect graph into synchronized preview and offline export through TimelineAudioMixer and TimelineAudioEffectRenderer.
- [x] Add signal-level Parametric EQ regression coverage and verify effect-specific PCM cache identities.
- [x] Evaluate Bezier audio gain at fractional output-frame positions during offline PCM rendering to avoid video-frame-rate gain stepping.
- [x] Cache property-track ordering and segment lookup during sample-rate Bezier evaluation.
- [x] Use a Newton-first Bezier time solver with bounded bisection fallback.
- [x] Account for source/output sample-rate conversion when sizing rendered PCM.
- [x] Exercise enabled effects through preview mixer and MP4 export integration tests.
- [x] Harden adaptive AVAudioMix ramp sampling against non-finite curve probes and long automation spans.
- [x] Verify emitted linear ramps stay within the configured gain error at every integer frame.
- [x] Add source-boundary, non-monotonic remap, fractional frame-blend, split-rebase and precomposition time-remap regression tests, including audio effect/keyframe preservation.
- [x] Validate legacy projects with no gain automation/effects render identically through the unchanged raw-track mixer path.

### Phase 4: Shape operators and per-character text animation
- [ ] Add an ordered, versioned shape operator stack with Trim Paths start/end/offset keyframes.
- [ ] Apply Trim Paths after base shape geometry in TimelineFrameCompositor.
- [ ] Add text range selectors with percentage/character units and per-glyph opacity, position, scale and tracking animators.
- [ ] Replace whole-bitmap text caching with cached glyph layout keyed by content/style; animate glyphs at render time.
- [ ] Add deterministic geometry, range-selection, text-layout, cache and export parity tests.
- [ ] Verify layers without operators/animators preserve existing output.

### Phase 5: Background export continuation
- [ ] Wrap export with UIApplication background-task lifecycle and expiration handling.
- [ ] Ensure expiration cancels rendering, removes partial output and routes the job through RenderQueueService recovery/requeue semantics.
- [ ] Test backgrounding, expiration, cancellation, completion and relaunch recovery on a physical iOS device.

### Validation loop
- [ ] Run tests after each phase; while a workflow is running, continue source audits, regression tests and documentation updates.
- [ ] Do not start the next phase until the current phase's Simulator suite is green.
- [ ] Re-run the full suite on the final combined head and inspect the complete PR diff.
- [ ] Physical-device validation remains separate from Simulator CI and must be recorded explicitly.


## Preview-Patch validation and performance audit (2026-12-07)

- [x] Add push-triggered Simulator validation for Preview-Patch; isolate each commit's run and do not cancel an in-progress Simulator suite when a newer commit is pushed.
- [x] Add Preview-Patch to the unsigned IPA workflow's push allowlist.
- [x] Document playback/scrub concurrency, newest-frame coalescing, target display timestamp scheduling, cache retention and Auto quality hysteresis.
- [ ] Complete the active Simulator build and test run; inspect job logs and fix failures. Run 1473 found a missing required `trackIndex` in the visual-source test fixture; fixed. The active-frame pump regression now uses a bounded XCTest expectation instead of an unbounded actor-yield loop.
- [ ] Complete the unsigned IPA archive, package integrity check and artifact upload.
- [ ] Re-run both workflows on the final combined commit after all code/documentation changes.
- [ ] Inspect the final PR diff and ensure PR #4 head remains Preview-Patch.
- [ ] Profile 3GB-class and iPhone 11 hardware for actual FPS, P50/P95/P99 render latency, cache hits, dropped frames, RSS and thermal response. Simulator success is not a performance certification.


## Preview pipeline Part A follow-up (2026-12-07)

- [x] Replace fragile 30/120 consecutive-frame quality counters with a bounded 24-sample render-duration window. Auto quality now steps down after a short sustained overload window and only recovers after a longer, consistently fast window; one fast frame no longer erases the overload signal.
- [x] Expand video reader reuse from a 12-frame forward gap to 75 frames and raise the bounded reader-session pool to three sessions on devices with 4 GB RAM or less, four on larger devices.
- [x] Add an explicit memory-bounded LRU frame ring keyed by source URL, frame rate, decode dimensions and source frame. Recently decoded pixel buffers can be reused for short backward scrubs without creating a new AVAssetReader; the ring has hard frame-count and byte limits, and is preserved across ordinary seeks.
- [x] Verify existing static shape and ordinary text raster caching: both already use content fingerprints, so geometry/style edits naturally produce new cache identities without flushing unrelated layers. Extend the text raster cache to enabled text animators whose values are static (no animator keyframes); only genuinely keyframed text animators include local frame in the cache identity.
- [x] Extract the decoded-frame LRU ring into a small independently testable type and verify backward-frame hits plus least-recently-used eviction under a strict byte budget.
- [ ] Add a fixture-backed AVAssetReader integration test for end-to-end backward-scrub reuse; the AVAssetWriter fixture was removed after repeated readiness races in the simulator.
- [x] Preserve decoder sessions and the recent-frame ring across routine seek/scrub cancellation; only memory-pressure, app-background, explicit purge and resource-release paths flush them.
- [ ] Add fixture-backed assertions for long forward skips, session eviction and decoder cancellation; verify decoder hit counters and session bounds under 3+ video layers.
- [ ] Run full iOS Simulator build and XCTest suite on GitHub Actions; validate playback jitter and memory pressure on physical iPhone 11. Do not claim device smoothness from simulator results.

### Part B architecture pass (not started)

- [ ] Design a Metal-backed preview surface that presents compositor output without UIImage/SwiftUI Image allocation in the live playback path.
- [ ] Design a bounded producer/consumer frame ring with explicit frame identity, deadlines, cancellation and back-pressure.
- [ ] Match display-link cadence to composition frame rate without assuming ProMotion will honor every requested refresh.
- [ ] Define per-layer dirty-state/cache identity for source frames, transforms, effects, mattes, blend modes and nested compositions before implementing GPU texture reuse.
- [ ] Make prefetch direction-aware and separate low-latency scrub scheduling from sustained playback scheduling.
- [ ] Add decode/composite/present signposts and report presentation jitter percentiles, dropped frames, cache hit rates and memory footprint.


### Cache-settings correctness audit

- [x] Route media-frame and precomposition-frame persistence through one staged-write helper. JPEG data is written to a unique temporary file and atomically promoted only if disk caching is still enabled and the write generation remains current.
- [x] Disabling persistent disk cache cancels outstanding writes without deleting previously persisted cache files; re-enabling it restores disk reuse.
- [x] Rebuild the nearest-precomposition-frame index from resident RAM frames when disk caching is disabled. Re-index disk frames lazily after re-enabling the setting.
- [x] Add refresh-generation checks so a slow, older cache-coverage scan cannot overwrite the UI state produced by a newer settings change.
- [ ] Complete the latest iOS Simulator run and verify the disk-cache toggle and cache-coverage behavior on physical hardware.


## Effect library follow-up
- [x] Add Mirror as an independent ABI v2 package with animatable Reflection Center and Reflection Angle; parity verification remains open
- [x] Add Black & White with six color-range contribution controls and optional tint; parity verification remains open
- [x] Add Channel Mixer with 3×3 channel matrix, per-output constants and Monochrome; parity verification remains open
- [x] Add Unsharp Mask with Amount, Radius and Threshold using a bounded 5×5 Gaussian detail kernel; parity verification remains open
- [ ] Continue implementing the remaining effects from `docs/after-effects-50-effect-reference.md`

## Graph Editor parity and animation-engine implementation (2026-12-07)

- [x] Keep the existing keyframe model backward-compatible while using per-dimension incoming/outgoing temporal speed and influence values.
- [x] Expose editable incoming and outgoing velocity handles in Speed Graph mode; dragging a speed handle writes velocity directly instead of interpreting its Y coordinate as a property value.
- [ ] Add linked/split temporal handle state and AE-compatible continuous/independent handle editing.
- [ ] Add true analytic velocity evaluation and compare Value Graph and Speed Graph samples against the same Bezier segment.
- [ ] Add graph range selection, multi-keyframe move/scale, snapping, and deterministic copy/paste across properties.
- [ ] Add spatial motion-path editing for Linear, Auto Bezier, Continuous Bezier and independent Bezier tangents.
- [ ] Verify automatic keyframing, audio gain, effect parameters, time remap, split and precompose all evaluate through the same graph engine.
- [ ] Add interpolation, derivative, overshoot, boundary, serialization and undo/redo regression tests.
- [ ] Audit every cache preference and purge action against the owning cache service; test that purges preserve project files and imported media.
- [ ] Run the complete Simulator suite on the final combined branch head and inspect all CI failures before acceptance.

### Reference behavior

- After Effects Value Graph plots property values over time; Speed Graph plots the derivative. Temporal and spatial interpolation are separate. Bezier handles can be linked or split; spatial paths support Linear, Auto Bezier, Continuous Bezier and Bezier; roving changes timing between fixed temporal anchors.
- Alight Motion's easing editor applies an independent cubic Bezier progress remap to each adjacent keyframe pair. Its X axis is original interval time and Y is remapped progress; overshoot and curve copy/paste are first-class operations.
- Flow must retain both workflows: a per-interval easing editor and a property-wide Value/Speed Graph Editor. They share the same evaluator and persisted keyframe data.

### Temporal interpolation modes

- [x] Persist backward-compatible Independent, Continuous and Auto Bezier temporal modes.
- [x] Add continuous tangent linking and monotone auto-tangent generation.
- [x] Expose temporal interpolation mode selection in the Graph Editor and preserve it through keyframe/curve copy-paste.
- [ ] Verify auto tangents recalculate correctly after moving or changing keyframe values; add undo/redo and multi-selection support.

## CI concurrency correction (2026-12-07)

- [x] Disable cancel-in-progress for the Simulator test workflow. New pushes may replace a pending run, but they must not cancel a Simulator suite that is already running.
- [ ] Verify a new push queues behind an active Simulator run and both complete without cancellation.

### Alight Motion interval curve editor

- [x] Add a dedicated normalized Curve mode with original interval time on X and remapped progress on Y.
- [x] Draw the selected adjacent keyframe pair with 97 subframe samples and editable cubic Bezier handles.
- [x] Support optional overshoot display/editing and a Custom curve preset to enter handle-edit mode.
- [x] Apply presets and copy/paste to the active interval when Curve mode is selected.
- [ ] Verify preset curve sampling against Alight Motion reference curves and add UI interaction tests for handle dragging.

### Multi-keyframe editing

- [x] Add multi-select, select-all, group drag with shared frame/value offsets, copy/paste at playhead, and group deletion.
- [x] Avoid keyframe frame collisions when dragging a group and preserve per-keyframe metadata.
- [x] Refresh Auto/Continuous tangents after group moves, paste, deletion, and keyframe insertion.
- [ ] Add undo/redo coverage and interaction tests for selection/drag gestures.

### Spatial interpolation and motion paths

- [x] Support Linear, independent Bezier, Continuous Bezier and Auto Bezier spatial paths.
- [x] Preserve tangent collinearity when editing a Continuous spatial handle.
- [x] Recompute Auto/Continuous spatial tangents when neighboring position keyframes are inserted, edited, pasted, moved or deleted.
- [x] Sample motion paths at subframe precision for smooth overlays.
- [ ] Add dedicated spatial-path interaction tests for crossing, zero-length handles and 3D position tracks.

### Numeric keyframe velocity

- [x] Add incoming/outgoing speed and influence fields for the selected keyframe dimension.
- [x] Validate finite speeds and 0–100% influence before applying.
- [x] Preserve Continuous mode only when the edited incoming/outgoing values remain linked.

### Supplied Alight Motion graph references

- [x] Rework Curve mode around a square normalized plot with editable white handles.
- [x] Move easing presets into a compact right-side two-column icon grid.
- [x] Show the active cubic-bezier tuple in the footer with previous/next preset navigation.
- [x] Keep Speed Graph as a full-width velocity plot with editable incoming/outgoing handles.
- [ ] Compare the final rendered iPhone and iPad layouts against docs/References/IMG_6314.jpeg and IMG_6315.jpeg.


## Reference-driven keyframe and graph editor rework (2026-12-07)

Authoritative inputs:
- `docs/References/IMG_6314.jpeg`: After Effects Speed Graph reference.
- `docs/References/IMG_6315.jpeg`: Alight Motion normalized Curve Editor reference.
- `docs/References/Must_Follow.txt`: mandatory 1:1 reference recreation, research, Flow identity preservation, and test/audit loop.

### Required implementation sequence

- [ ] Match the Alight Motion Curve Editor composition: square normalized plot, draggable white cubic handles, right-side two-column easing preset rail, curve navigation, and numeric cubic-bezier footer. Preserve Flow typography, spacing, and accent tokens.
- [ ] Match the After Effects Speed Graph composition: full-width signed speed plot, explicit zero-velocity baseline, selected-keyframe direction handles, influence drag, playhead, zoom, and fit-to-project controls.
- [x] Fix curve overshoot editing so normalized Y handles can leave 0–1 when enabled while X remains in the valid monotonic interval; clamp Y to 0–1 when overshoot is disabled.
- [x] Make the active Curve interval follow the playhead when it lies between adjacent keys, with selected-key fallback only when the playhead is outside the animated range.
- [x] Restrict Paste Curve to actual outgoing intervals; do not mutate the terminal keyframe where no following interval exists.
- [x] Replace finite-difference preset velocity with analytic derivatives; verify preset endpoints and discontinuities.
- [x] Ensure Value Graph samples and Speed Graph derivatives describe the same evaluated segment, including preset and custom Bezier tracks.
- [x] Separate spatial path geometry from temporal progress. Keep legacy project decoding compatible and add vector-path and spatial-speed regression tests before enabling the new evaluator for existing tracks.
- [x] Add linked/split temporal handle behavior, correct per-second speed units, and numeric velocity controls with property-correct units.
- [ ] Add interaction coverage for curve overshoot, handle dragging, interval navigation, preset/copy/paste, zero baseline, linked/split handles, and multi-keyframe operations.
- [ ] Verify transform/effect/audio/time-remap consumers, split/precompose rebasing, and preview/export consistency against the shared evaluator.
- [ ] Run Simulator tests after each coherent phase; while they run, audit the engine, update docs, and inspect CI. Do not claim success until the relevant run completes.

### Current known defects from source audit

- Curve handle coordinate mapping clamps normalized Y to 0–1 even when overshoot is enabled.
- Curve interval selection prefers a selected keyframe over the playhead interval, preventing playhead-driven interval navigation.
- Paste Curve to All currently includes the terminal keyframe, although it owns no outgoing interval.
- Speed Graph range is not guaranteed to include zero, so the baseline can disappear.
- Preset velocity is approximated with finite differences rather than the analytic derivative.
- Speed values are stored per frame while the AE reference and supplied Speed Graph readout use units per second.
- Spatial tangent geometry currently overrides temporal value handles in `bezierSegment`; spatial path and temporal progress are not yet independent for Position tracks.

### Graph reference alignment and regression coverage

- [x] Make Curve Editor overshoot control reachable in Curve mode.
- [x] Keep curve-mode menu actions specific to interval editing.
- [x] Add custom Bezier overshoot regression coverage.
- [x] Add signed negative-velocity regression coverage.
- [x] Correct split/precompose TimelineLayer fixture argument order.
- [ ] Run the full simulator test suite against the latest branch head and resolve any remaining failures.


## GPU-backed composition preview surface (2026-12-08)

- [x] Add a CIImage-returning compositor path for live composition preview while retaining the existing UIImage renderer for still-frame cache/export consumers.
- [x] Publish CVPixelBuffer snapshots from CompositionPreviewFrameStore and preserve monotonic sequence-number stale-frame rejection.
- [x] Render CIImage into pooled CVPixelBuffers on a detached user-initiated task so pixel-buffer allocation/rendering is not performed on the SwiftUI main actor.
- [x] Replace the composite SwiftUI Image surface with an MTKView/UIViewRepresentable that renders CIImage-backed pixel buffers directly into the drawable.
- [x] Set MTKView preferred frame cadence from the active composition frame rate and trigger draws only when a new snapshot is published.
- [x] Include shape/text raster-cache identity in composition ID and revision so edits invalidate prior raster results.
- [x] Add signposts for CI composite, pixel-buffer publication, Metal draw completion, and rolling frame-interval variance/p95.
- [ ] Run Simulator build/tests on the final commit and resolve all compile/test failures.
- [ ] Measure sustained playback, reverse scrubbing, and static title/shape multi-layer presentation jitter on physical hardware; record mean, variance and p95. Do not mark this phase verified until measurements demonstrate low jitter.
- [ ] Profile main-thread time and verify pixel-buffer publication does not introduce a main-thread render stall.

- [x] Add decode-stage signposts at the compositor's PreviewVideoFrameDecoder call site without modifying decoder session caps, ring-buffer behavior, or decode implementation.
- [x] Split rolling jitter windows by sustained playback, backward scrubbing, and multi-layer static shape/text overlays; record both draw submission and GPU completion intervals with mean, variance, and p95.

- [x] Flush excess pooled preview pixel buffers during the existing memory-pressure and resource-release paths.

- [x] Skip UIImage still-cache materialization while a scrub gesture is active; backward/forward scrub frames stay on the CIImage-to-pooled-pixel-buffer path.

- [x] Make Preview-Patch CI runs replace superseded pending runs so an obsolete queued test run cannot block verification of the latest head.

- [x] Remove the stale UIImage-backed effect-panel comparison preview and its frame-store observation, preserving the requested compact parameter-only effect panel.
- [x] Keep the isolated-source label/border tied to the explicit isolated-source mode rather than a frame-store update, avoiding a SwiftUI observation dependency.

- [x] Sample CADisplayLink refresh timestamps only after each new frame's GPU command buffer completes, separately from draw-submission and GPU-completion intervals.

- [x] Set the playback CADisplayLink preferred range from the composition's actual frame rate (1–120 fps) instead of clamping the playback scheduler to 24–60 fps; device capability still determines the achievable physical refresh.

- [x] Wrap the IOSurface-backed CVPixelBuffer in an explicit unchecked-Sendable transfer type across the detached CI render task, eliminating Swift 6 concurrency warnings without changing the stored snapshot type.
- [ ] Capture physical-device presentation jitter for sustained playback, reverse scrubbing, and a static multi-layer title/shape composition; report variance and p95 before declaring preview performance complete.
- [ ] Resolve the two unrelated existing TimelineGraphEngineTests failures after confirming their source and tests are unchanged by this preview work.


## Full timeline redesign (2026-12-08)

The prior incremental timeline UI is now a foundation only. Rebuild around a single shared playhead and viewport geometry, then implement layer switches, persistent solo/shy state, keyframe navigation/interpolation, graph view integration, and live transform controls. Preserve non-conflicting compact/expanded/full-screen modes, dark theme tokens, and the bottom contextual dock in `docs/design.md`.

### Phase 0: stabilize and establish shared time/geometry
- [x] Diagnose CI exit 65: simulator compilation succeeds; two graph evaluator assertions fail in `testSpatialBezierPathAndTemporalProgressAreIndependent`.
- [x] Decouple temporal progress from spatial path tangent magnitude in the shared spatial evaluator.
- [x] Add backwards-compatible persisted per-layer solo and shy flags.
- [x] Add serialization regression coverage for solo/shy and legacy layer decoding.
- [ ] Run Simulator workflow on this commit and confirm all tests pass.
- [ ] Establish one immutable per-frame timeline viewport (frame, FPS, zoom, lane width, content offset) shared by ruler, lanes, cache strip and graph time axis.
- [ ] Route scrub input through the existing interactive PreviewVideoFrameDecoder session/ring-buffer path; coalesce drag updates and test reverse scrubbing.

### Phase 1: timeline composition and layer rows
- [ ] Replace layout with docked preview, ruler, incremental cache strip, primary/root row, visual rows and grouped audio rows.
- [ ] Implement compact type icons, truncated names, duration bars, trim handles and frame-positioned keyframe diamonds.
- [ ] Add settings-backed cache strip visibility.
- [ ] Add mobile-collapsed Video/Solo, Lock and Shy switches plus per-row/global Switches/Modes toggles.
- [ ] Implement switch-column drag painting without stealing vertical scrolling.
- [ ] Apply solo, lock, shy and visibility semantics without allowing Shy to affect rendering.

### Phase 2: keyframe navigation and interpolation
- [ ] Add exact-keyframe indicator and previous/next navigation per property in compact and dedicated transform workspaces.
- [ ] Add per-keyframe Hold interpolation and mixed-interpolation evaluator tests.
- [ ] Add Rove Across Time controls and fixed-anchor reflow regression coverage.
- [ ] Add persisted AE-style keyframe label colors.

### Phase 3: integrated graph editor
- [ ] Switch the same timeline workspace between layer-bar and graph modes.
- [ ] Default Position to Speed Graph and Opacity/effect parameters to Value Graph.
- [ ] Support simultaneous selected-property curves with labels and stable colors.
- [ ] Implement live Bezier handles using the existing speed/influence evaluator.
- [ ] Add visible snap guides for keyframe times/values, playhead, clips, markers and composition/work-area bounds.
- [ ] Add Easy Ease and graph interaction tests.

### Phase 4: transform workspace
- [ ] Replace modal Apply-based editing with continuous live mutations.
- [ ] Add on-canvas bounds, corner, rotation and anchor handles using compositor transform mapping.
- [ ] Add expanded 2D trackpad and per-property keyframe navigation.

### Verification gates
- [ ] Pixel-align ruler, lanes, cache strip and graph time axis at minimum/maximum zoom and after scrolling.
- [ ] Verify incremental cache updates without full timeline redraws.
- [ ] Verify mixed Linear/Bezier/Hold interpolation and Rove Across Time.
- [ ] Verify Position defaults to Speed Graph and Opacity defaults to Value Graph.
- [ ] Run Simulator tests after each phase; physical-device checks remain distinct from Simulator checks.


## Project import, feedback, benchmark safety, and Flow effect ABI (2026-12-12)

- [x] Reduce Project-library thumbnails to 78 × 52 points.
- [x] Bound the GPU/CPU benchmark to 720p on devices with 4 GB RAM or less and 1080p on larger devices; use a 1× renderer scale.
- [x] Add a complete project-package inspection screen covering project settings, compositions, layer properties, media assets, clips, and markers.
- [x] Replace persistent successful-import status text with a top-left, swipe-dismissible, timed toast.
- [x] Add success/error sound and haptic feedback for project import/export and render completion/failure, with a Settings toggle. Render-queue completion feedback is emitted by the queue service so it still works when its panel is closed.
- [x] Decode imported project packages once and reuse the decoded project/media payload when the user confirms import.
- [x] Create the new Flow effect ABI v1 schema, typed parameter values, ordered render passes, Look tool chains, validation, secure ZIP extraction, resource checks, and Metal kernel compilation.
- [x] Implement ordered multi-pass Metal command encoding, pass-scale intermediate textures, temporal/layer texture slots, and RenderGraph integration. Physical-device performance and parity remain to be verified.
- [ ] Wire .floweffect package import and management UI to the new archive service.
- [ ] Migrate and compile every bundled effect through the Flow ABI v1 adapter; run the full existing effect suite and pixel-parity checks.
- [ ] Run the latest iOS simulator build and full test suite after the final ABI/runtime changes.

- [ ] Complete Flow ABI v1 custom-package import, all bundled effect migrations, LUT resource bindings, and reference-frame pixel-parity tests.

## Timeline interaction rebuild follow-up (2026-12-13)

- [x] Add live snap-target resolution as a testable timeline-engine operation; preserve existing clip/marker/playhead snapping tolerance and non-negative frame guarantees.
- [x] Show a shared vertical snap guide while moving or trimming a clip, clamp trim guides to valid source bounds, and clear them on gesture completion/cancellation.
- [x] Add regression tests for nearest candidate selection, deterministic ties, tolerance boundaries, empty candidates, and negative proposals.
- [ ] Run the full Simulator workflow and inspect the final diff before proceeding to the next timeline interaction slice.

## Source-bounded clip editing and trim safety (2026-12-14)

- [x] Implement source-bounded leading-edge trims for forward and reverse clips.
- [x] Implement source-bounded trailing-edge trims for forward and reverse clips.
- [x] Preserve forward, reverse, hold-frame, and variable-rate source mapping, including fractional source-frame phase.
- [x] Preserve source mapping across move, trim, split, duplicate, and audio scheduling.
- [x] Clamp destination starts to frame zero and use overflow-safe frame arithmetic.
- [x] Reject unprovable extension for unknown-duration forward clips while allowing only source-bounded reverse/hold extension.
- [x] Prevent trims and horizontal moves from overlapping adjacent same-layer clips unless overlap is explicitly allowed.
- [x] Recalculate layer bounds and synchronize root-project clip mirrors after split and trim operations.
- [x] Add table-driven mapping, trim-boundary, fractional-phase, overlap, and root-mirror regression tests.
- [ ] Complete the latest iOS Simulator build and full test suite on `rebranding`.

## Layer state, lock enforcement and hierarchy integrity (2026-12-14)

- [x] Persist lock state on `TimelineLayer.isLocked` and invalidate preview after changes.
- [x] Persist solo state on `TimelineLayer.isSolo`; resolve group descendants in visual and audio scheduling.
- [x] Keep temporary preview isolation separate from project solo state.
- [x] Persist layer visibility on `TimelineLayer.isVisible`; expose preview-only isolation separately.
- [x] Enforce locks in clip move, trim, reorder, delete, split, keyframe preview/commit, transform preview/commit and batch clip operations.
- [x] Reject invalid parent types, dangling references, self-parenting and hierarchy cycles.
- [x] Preserve child layer payloads and track order when structurally ungrouping.
- [x] Define and test nested-precomposition audio solo resolution, null/group descendants, adjustment input dependencies and matte dependency rendering (matte sources are fetched as compositor dependencies even though excluded from the primary layer stack).
- [ ] Verify grouping/ungrouping with audio automation and non-identity group transforms.
- [ ] Run full iOS Simulator build and test suite on `rebranding`.



## Timeline viewport implementation (2026-12-14)

- [ ] Complete shared viewport integration across ruler, clip lanes, keyframe lanes, cache strip and Graph Editor; the new viewport model and timeline panel wiring are an in-progress foundation, not a completed P1 phase.
- [ ] Verify anchor-preserving pinch zoom, follow modes, programmatic seek, frame/timecode navigation, fit-composition/selection, edge auto-scroll and responsive geometry with Simulator tests and interaction coverage.
- [ ] Run the full iOS Simulator build/test workflow and resolve all failures before checking off P1 acceptance items.
- [ ] Viewport foundation pushed in commit `9e3441d7e0338ac903773577aa06d9228024e692`; project-spec validation passed, but the iOS Simulator build/test job is still queued, so compile and regression status are not yet verified.
- [ ] iOS 17+ pinch zoom uses the gesture anchor; iOS 16 fallback currently zooms around the lane center and still needs an anchored implementation before this requirement can be marked complete.

## Timeline clips, tracks, and layer hierarchy (2026-12-14)

- [x] Keep clip-body movement separate from leading/trailing trim handles and preserve the pointer's grab offset while dragging.
- [x] Increase trim-edge and track-reorder touch targets for touch-first editing.
- [x] Preserve source-bounded extension behavior from the clip-editing engine for both trim directions and playback modes.
- [x] Display live snap guides during clip movement and trimming; include clip edges, markers, playhead, composition bounds, and absolute keyframe times under the existing snapping preferences.
- [x] Keep clip selection identity independent from the containing layer selection and clear stale clip selection after deletion.
- [x] Add stable reorder insertion feedback and reject reorders across audio/visual or parent-group boundaries.
- [x] Derive the visible track rows from composition-backed media/layer entries, render group parents as non-renderable rows, and indent descendants.
- [x] Add a distinct root composition track above ordinary media tracks.
- [x] Add per-track visibility, lock, solo, and audio mute controls backed by persistent layer state.
- [x] Make primary multi-selection deterministic using timeline order rather than Set iteration order.
- [x] Preserve the complete timeline track context while property panels are presented.
- [ ] Replace context-menu/double-tap hierarchy expansion with a dedicated, discoverable expand/collapse control.
- [ ] Add direct group-parent selection/child-selection policy tests and accessibility coverage for track controls.
- [ ] Verify drag auto-scroll and insertion previews across long tracks, nested groups, audio boundaries, and compact split-view widths.
- [ ] Run the full iOS Simulator build and test suite; fix all existing audio scheduling/export regressions before marking the timeline phase complete.


## Editor launch crash investigation (2026-12-15)

- [ ] Investigate the Swift runtime metadata/SwiftUI view-graph crash reported when opening a project/editor. The crash stack enters `GeometryReader.Child.updateValue()`, `DynamicViewList`, preference combiners and `NavigationStackCoordinator`; this is not an ordinary memory-pressure termination.
- [ ] Isolate the timeline view from the editor workspace's concrete SwiftUI type and type-erase the per-keyframe marker subtree to reduce nested generic view metadata.
- [ ] Run the full iOS Simulator build/test workflow and inspect the resulting CI logs.
- [ ] Verify opening Home, Projects, existing projects, and newly created projects on a physical iPhone; do not mark the crash fixed until the launch path is reproduced without a crash.

Implementation commits: `879c1962` (timeline marker type-erasure boundary), `0b2b93fe` (editor workspace timeline isolation). Build and runtime verification are pending.


## Editor launch crash regression window (2026-12-15)

- [x] Identify last known working manual IPA build: #128, commit `6d765b764794dc6e282dab7a06450f9f19b5cec9`.
- [x] Identify first reported crashing manual IPA build: #191, commit `a3610000171be3f1f943c4a6072f63bb861ff7d8`.
- [x] Compare the 62 commits between builds; primary changed surfaces are `TimelinePanel`, `TimelineGraphEditorPanel`, `EditorWorkspaceView`, and the shared `TimelineViewportModel` integration.
- [x] Add SwiftUI type-erasure boundaries around the timeline, graph editor, and workspace GeometryReader content to reduce recursive generic view metadata expansion.
- [ ] Verify Simulator build/tests and reproduce opening Projects and an existing project without a crash.
- [ ] Verify on the affected iPhone/iOS runtime; a successful archive alone does not prove the launch crash is fixed.


## Editor launch crash follow-up (2026-12-15)

- [x] Analyze second build #191 crash log: recursive Swift generic metadata decoding and generic requirement checking occur on the main thread during SwiftUI GeometryReader/AttributeGraph evaluation while NavigationStack prepares the editor destination. Stack-guard protection fault is the terminal symptom, not evidence of ordinary memory exhaustion.
- [x] Type-erase the complete TimelinePanel GeometryReader content subtree so its nested ScrollView/ForEach/gesture/overlay/onChange graph is not exposed as the GeometryReader child’s concrete generic type.
- [x] Add AnyView boundaries between the editor’s three accumulated sheet-modifier groups and at the editor navigation destination root, limiting the generic metadata surface during NavigationStack transitions.
- [ ] Run iOS Simulator build and full tests; inspect compiler and runtime logs.
- [ ] Verify Home, Projects, existing-project open, new-project open, and repeated editor navigation on the affected iPhone. This remains unverified until device reproduction passes.

## Editor workspace rebuild and crash-prevention rules (2026-12-15)

### Workspace implementation

- [x] Replace the large default timeline allocation with a compact-first docked preview/timeline layout.
- [x] Keep the preview above the timeline on both phone and tablet layouts; do not switch to a side-by-side timeline automatically based only on width.
- [x] Add independently selectable Compact, Expanded and Full Screen timeline modes. Compact is the default; changing modes resets the manual height override so each mode uses its intended size.
- [x] Keep preview full-screen independent from timeline full-screen.
- [x] Add explicit preview full-screen modes: Off, Landscape and Portrait. Full-screen is opt-in and requests the selected supported scene orientation; exiting restores the device's normal orientation policy.
- [x] Consolidate transform, effects, shape, text, appearance/blend, audio, speed, time-remap and graph tools under one contextual inspector surface with a shared title and close affordance.
- [x] Reduce inspector height so the timeline remains visible while editing properties.
- [x] Make inspector navigation mutually exclusive and dismiss the active keyboard when the inspector closes.
- [ ] Verify timeline resizing, mode persistence and inspector context on small iPhones, large iPhones and iPads in portrait and landscape.
- [ ] Verify orientation requests and restoration on physical iPhone and iPad hardware; Simulator layout checks do not prove device rotation behavior.
- [ ] Audit all inspector panels for explicit commit/cancel semantics, undo grouping, numeric field focus, keyboard dismissal and live-preview rollback.
- [ ] Verify transform anchor, position, scale and rotation use the same composition-space coordinate convention in numeric controls, canvas handles, keyframes and export.
- [ ] Profile state invalidation to ensure high-frequency property edits do not rebuild the full workspace or timeline.

### Editor launch crash: failure mechanism and prevention

The reported launch crash was a Swift runtime stack-recursion failure during SwiftUI view-graph construction/update, not an ordinary memory-pressure termination. The main-thread stack repeatedly entered generic metadata substitution and mangled-type decoding (SubstGenericParametersFromMetadata, TypeDecoder::decodeMangledType, swift_getTypeByMangledName, generic requirement checking), then reached SwiftUI GeometryReader.Child.updateValue, DynamicViewList, preference combiners and NavigationStackCoordinator while the editor destination was being laid out. The stack-guard protection fault was the terminal symptom of the recursive metadata/view-graph expansion.

The regression window from working manual IPA #128 to first reported crashing IPA #191 contained 62 commits. The strongest changed surfaces were the shared timeline viewport integration and the nested SwiftUI composition in TimelinePanel, TimelineGraphEditorPanel and EditorWorkspaceView. The crash logs identify the failure mechanism and affected path, but do not prove one individual property or source line was solely responsible.

The mitigation that stopped the reported crash added explicit type-erasure boundaries around the per-keyframe marker subtree, the TimelinePanel navigation boundary, the complete TimelinePanel GeometryReader child, the workspace GeometryReader result, Graph Editor presentation and accumulated workspace sheet-modifier groups. The user subsequently confirmed that the latest patch opened successfully.

Prevention requirements for future workspace changes:

- Keep deeply nested timeline/inspector content behind stable subview boundaries. Use dedicated concrete subviews where practical and type-erase at high-complexity GeometryReader, NavigationStack destination and modifier-chain boundaries when generic view types become excessively nested.
- Avoid growing one monolithic body with deeply nested conditional branches, nested ForEach/gesture/overlay trees and long chains of presentation modifiers.
- Keep GeometryReader child composition bounded; do not move the entire editor's nested generic hierarchy directly into a new GeometryReader or navigation destination without an isolation boundary.
- Do not remove the existing AnyView isolation boundaries around TimelinePanel, workspace geometry, Graph Editor and sheet groups without reproducing the original launch/navigation test and reviewing generic view-type complexity.
- Treat repeated recursive Swift generic metadata decoding during SwiftUI layout as a stack-recursion/view-graph signal. Do not misdiagnose the stack-guard fault as proof of a heap-memory leak.
- Test Home -> Projects -> existing project -> editor, new project -> editor, repeated back/open cycles, and inspector/timeline transitions on the affected device after structural SwiftUI changes.
- Keep the launch-crash regression tests and physical-device verification separate from archive success. A successful IPA build alone does not establish that the launch crash is fixed.

Crash mitigation commits: 879c1962, 0b2b93fe, 2aa1199e, c7f3cf7, 65525e1. User-reported successful opening after the final mitigation is recorded; broader device/OS and navigation stress coverage remains pending.

## Build repair (2026-12-15)

- [x] Correct the three over-escaped Swift key paths in `TimelinePanelInteractionTests.swift`.
- [x] Split audio-effect render cache identity construction into explicit components to avoid Swift type-checker complexity while preserving field order and values.
- [x] Write audio render silence padding in bounded 2,048-frame chunks until the expected output length is reached.
- [ ] Verify the latest rebranding commit with the iOS Simulator build/test workflow and a manual unsigned archive run.


## Full UI rebuild: approved reference parity

**Updated:** 2026-12-16  
**Target:** existing rebranding branch and redesign PR  
**Visual direction:** technical, compact, electric blue, adaptive mobile-first  
**Normative references:** docs/References/

- [x] Inspect and rename all 18 supplied reference images to descriptive filenames without modifying image bytes.
- [x] Add a reference README describing each screen and the annotated Move & Transform requirements.
- [x] Audit the current UI and map supplied controls to existing models and engines.
- [x] Document engine-backed controls and unavailable features in docs/UI-ENGINE-COVERAGE.md.
- [x] Compare the Graph Editor, keyframe interpolation and mobile editing model against official After Effects and Alight Motion documentation; record design implications in docs/UI-RESEARCH.md.
- [x] Replace the previous green-accent design constraint with the approved electric-blue design system.
- [x] Implement shared SwiftUI tokens and compact reusable controls.
- [x] Rebuild Home as a compact project-first mobile dashboard.
- [x] Rebuild Projects library with compact responsive cards, search, sorting and contextual actions.
- [x] Rebuild New Project as a compact aspect/resolution/frame-rate/background workflow.
- [x] Rebuild Project Settings tabs and format controls to match the references.
- [x] Rebuild the editor top bar, preview/transport layout, compact timeline chrome and bottom tool dock to match the supplied workspace.
- [x] Rebuild Shape picker with the supported shape catalog and visibly disable unsupported reference shapes.
- [x] Rebuild Elements picker; expose Null, Empty Group and Project import; mark Camera, Adjustment, Transitions, 3D Particles and Aurora unavailable.
- [x] Rebuild Vector tools; wire editable point paths and supported shape creation; mark SVG and layered PSD import unavailable.
- [x] Rebuild Move & Transform control placement to match the annotated reference; mark unsupported Z depth explicitly.
- [x] Rebuild Graph Editor with distinct Value Graph, Speed Graph and Easing Curve modes while preserving the existing graph engine.
- [x] Audit and preserve the engine-backed Effects stack; rebuild precomposition contextual actions without changing render semantics.
- [x] Rebuild Export & Share UI around supported MP4/H.264 and Flow project package flows; list unsupported formats/codecs.
- [x] Audit visible controls and disable or identify features without complete engine support.
- [ ] Add/update UI and model regression tests for changed workflows.
- [ ] XcodeGen/project validation passed; iOS Simulator build/tests are pending a macOS runner.
- [ ] Verify Home -> New Project -> Editor, Home -> Projects -> Existing Project -> Editor, export, settings, graph and transform flows on iPhone and iPad.
- [ ] Confirm physical-device behavior separately; Simulator success does not establish device performance or layout.

### Non-negotiable UI rebuild constraints

- Recreate the supplied references at device-relative scale and preserve their control placement and interaction model.
- Keep the app native SwiftUI and iOS/iPadOS 16 compatible.
- Do not rewrite project serialization, media import, timeline commands, undo/redo, compositor, Metal preview, audio engine, effect ABI or export internals merely to change presentation.
- Preserve all working behavior and project compatibility.
- Do not expose engine-less features as working controls.
- Keep changes on rebranding; do not create branches or PRs.

## Reference parity implementation pass (2026-12-16)

- [x] Rebuild the editor bottom tool dock as an inset rounded capsule with the reference's compact icon/label hierarchy and blue selected state.
- [x] Match the reference's singular "Element" dock label.
- [x] Match the reference transport's standalone blue play/pause glyph while preserving playback behavior.
- [x] Keep Move & Transform keyframe and Graph Editor actions in the left utility rail.
- [x] Move the remaining Move & Transform options menu into the right-side control surface, as required by the annotated reference.
- [ ] Complete a visual pass across all 18 reference assets at phone and tablet breakpoints.
- [ ] Verify every enabled control against its engine API and add UI/model regression coverage for the changed interactions.
- [ ] Complete iOS Simulator build and full tests for the latest reference-parity commits; current Actions runs have been cancelled/requeued and are not yet a passing verification.
- [ ] Perform physical iPhone/iPad layout and interaction qualification.

## Editor interaction and workspace follow-up (2026-12-18)

- [x] Merge the Editing and Preferences settings sections without removing their existing controls.
- [x] Move preview quality out of the transport row into a compact floating rectangle over the preview.
- [x] Balance transport side regions so the playback controls remain centered.
- [x] Keep the preview and timeline workspace geometry stable while Transform and Effects inspectors are presented; present the inspector as an overlay rather than reducing the workspace's available height.
- [x] Increase Transform and Effects inspector presentation height so their controls have usable vertical space.
- [x] Isolate timeline resize state in a dedicated split-view component; update local layout state during the gesture and commit the saved height only when the gesture ends.
- [x] Move layer ordering, clip grouping and row-index preparation outside the timeline GeometryReader closure so height-only layout updates do not rebuild those data structures.
- [x] Disable implicit layout animation during active timeline resizing.
- [x] Adopt a fixed-center mobile playhead: horizontal ruler and empty-lane drags scroll the timeline beneath it, while ruler taps bring the tapped time to the center.
- [x] Avoid cancelling the compositor and preview request pipeline on every scrub event; cancel once at gesture start and let frame changes request the latest preview.
- [x] Remove synchronous marker persistence from add, edit and paste paths so marker UI updates immediately and the existing debounced project autosave persists the change.
- [x] Widen the layer reorder handle and increase track-row touch height.
- [x] Support horizontal timing movement and vertical reordering from the layer drag handle; preserve clip-level edit commands and commit the layer movement as one timeline transaction.
- [x] Centralize lane-X-to-time conversion for ruler taps and add unit coverage for centered timeline navigation and pan direction.
- [x] Fix the Home navigation/header bar so its foreground and surface colours follow White Theme.
- [x] Run the complete Simulator test suite on the latest code commit and resolve any failures (run 50282669823 passed).
- [ ] Produce a fresh unsigned IPA archive from the latest rebranding commit.
- Simulator test run: https://github.com/IamAizen17/Flow-Video-Editor/actions/runs/50282669823
- [ ] Measure timeline resize and scrubbing responsiveness on physical iPhone hardware; Simulator timing is not a substitute for device profiling.
- [ ] Verify Transform and Effects panels remain fully usable without shifting the preview or timeline when opened, switched and dismissed.
- [ ] Verify horizontal layer movement across multiple adjacent clips, vertical reorder across groups, and locked-layer rejection.
