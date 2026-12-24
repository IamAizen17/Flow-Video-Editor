# FLOW Editor Workspace Redesign

> **Scope:** Complete redesign and implementation of the in-composition editor workspace. This checklist does not cover the Home, Projects, or global Settings redesign except where those screens launch or configure an editing session.
>
> **Reference contract:** Alight Motion is the primary interaction and visual reference for the mobile editor. Use the captured material in `docs/References/` and the behavioural research in `docs/ALIGHT-MOTION-PARITY-RESEARCH.md`. Reproduce observable hierarchy, geometry, control placement, density, gestures, panel transitions, menus, and feedback. Keep Flow branding and Flow's own engine. Do not copy proprietary assets or code.
>
> **Platform:** iPhone and iPad, iOS/iPadOS 17 minimum.  
> **Implementation:** Swift and SwiftUI, preserving the existing native rendering, media, audio, timeline, effects, persistence, and export systems.  
> **Appearance:** Dark and light, using the Flow semantic palette.  
> **Status:** All tasks in this new workspace plan start unchecked. Existing code is not considered complete until it passes the acceptance criteria and reference review.

---

## Product and implementation contract

1. The editor is a touch-first motion graphics and video-editing workspace, not a desktop editor compressed onto a phone.
2. Match the Alight Motion editor's observable layout and interaction patterns before proposing Flow-specific variations. Do not invent a new dock, panel taxonomy, floating control system, or alternate timeline interaction.
3. The editor has stable workspace anchors: **top toolbar, composition preview, transport/time controls, timeline/layer stack, and contextual editing surface**. Contextual panels may change the available space, but must not unexpectedly move, discard, or reset the underlying editor state.
4. Preview and timeline remain the primary surfaces. Toolbars and panels must not consume more space than their reference behaviour requires.
5. Preserve the existing Flow project model, frame scheduler, Metal preview, compositor, timeline graph, audio scheduling, effects runtime, project persistence, and export pipeline. Reuse and adapt existing services; do not replace working systems with mock engines.
6. Every visible enabled control must perform a real operation. Unsupported features may appear only as clearly disabled entries with an accurate explanation and must not mutate the project.
7. Every edit must use the canonical project/timeline mutation path, remain frame-accurate, participate in undo/redo, autosave, and survive closing and reopening the project.
8. Timeline time conversion, viewport transform, snapping, playhead position, clips, markers, keyframes, cache coverage, and Graph Editor must share one authoritative coordinate model.
9. Unknown reference behaviour must be captured from the current Alight Motion iOS app before implementation. Do not fill evidence gaps with guesses.
10. Visual acceptance requires actual iPhone and iPad screenshots compared side by side with the reference. Source-code review alone is insufficient.

## Priority definitions

- **P0 - Workspace foundation:** Establish the complete editor shell, visual geometry, preview, transport, timeline surface, state ownership, responsive behaviour, and gesture architecture. The workspace must be usable end to end before deeper tools are expanded.
- **P1 - Timeline and layer editing:** Complete the core editing loop: add/select/reorder/move/trim/split layers and clips, playback-follow, snapping, multi-selection, history, and layer actions.
- **P2 - Contextual tools and animation:** Complete selected-layer property panels, transforms, effects, text/shape/audio controls, keyframes, easing, and Graph Editor integration.
- **P3 - Advanced composition and production readiness:** Complete nested/group workflows, parenting, masks and vector workflows where supported, advanced timeline operations, unsupported-feature gating, accessibility, performance, and full regression verification.

Do not move a task to a later priority merely because its UI is easier to implement. Priorities are dependency order, not estimates of effort.

---

# P0 - Editor workspace foundation

## P0.1 Reference capture and design lock

- [ ] **ED-P0-001 - Audit all existing editor references**
  - Inventory every image and document under `docs/References/`.
  - Map each reference to the screen, panel, state, device, and interaction it describes.
  - Record missing states and contradictory references.
  - **Acceptance:** A reference index exists and every P0/P1 workspace surface has a known reference or an explicitly recorded evidence gap.

- [ ] **ED-P0-002 - Capture current Alight Motion editor states**
  - Capture empty composition, one selected image/video/text/shape/audio layer, multiple layers, expanded timeline, contextual panels, and landscape/tablet states.
  - Record device model, app version, iOS version, orientation, display zoom, and text size.
  - **Acceptance:** Uncropped screenshots and interaction recordings are stored with reproducible action notes.

- [ ] **ED-P0-003 - Measure editor geometry**
  - Record top-bar height, preview bounds, preview-to-timeline split, transport placement, ruler height, layer-row height, tool/panel bounds, safe areas, and panel transitions.
  - Measure compact and expanded states on iPhone and iPad separately.
  - **Acceptance:** A device-relative geometry specification exists; implementation does not rely on arbitrary fixed screen dimensions.

- [ ] **ED-P0-004 - Lock editor visual tokens**
  - Define editor-specific surface, separator, selection, playhead, clip, keyframe, waveform, disabled, and focus tokens using the Flow palette.
  - Define compact typography, monospaced time/value typography, icon sizing, control density, and hit targets.
  - **Acceptance:** Timeline and panel components use semantic tokens and remain legible in dark and light appearance.

- [ ] **ED-P0-005 - Define visual and behavioural parity rules**
  - Document what must match exactly, what may adapt for iOS safe areas/accessibility, and what is unavailable because Flow has no corresponding engine capability.
  - **Acceptance:** No implementation decision silently changes reference hierarchy or exposes a nonexistent engine feature as functional.

## P0.2 Workspace composition and state

- [ ] **ED-P0-006 - Establish a single editor workspace composition**
  - Separate top bar, preview, transport, timeline, contextual tools, and modal/sheet presentation into focused SwiftUI components.
  - Keep the current editor entry point and project lifecycle intact.
  - **Acceptance:** The workspace is not one monolithic view, and each region can be previewed and tested independently.

- [ ] **ED-P0-007 - Define canonical editor presentation state**
  - Centralize selected composition, selected layer/clip, selected property, current frame, playback state, active tool, active panel, timeline viewport, selection set, and transient gesture state.
  - Remove duplicated state where multiple views can disagree about the same selection or time.
  - **Acceptance:** All editor surfaces render from one coherent state and state changes propagate predictably.

- [ ] **ED-P0-008 - Separate workspace state from project data**
  - Keep temporary panel visibility, tool selection, viewport zoom, and presentation mode out of serialized project data unless the existing product model explicitly persists them.
  - Keep actual edits in the existing project/timeline model and command path.
  - **Acceptance:** Closing a panel cannot mutate project content; project edits cannot be lost because a view was recreated.

- [ ] **ED-P0-009 - Preserve state across panel navigation**
  - Preserve selected layer, selected property, current frame, timeline scroll/zoom, preview zoom/pan, and active composition while opening and closing contextual tools.
  - **Acceptance:** Returning from a panel restores the exact prior editing context unless the user explicitly changed it.

- [ ] **ED-P0-010 - Implement workspace lifecycle handling**
  - Handle app backgrounding, foregrounding, scene changes, project switching, memory warnings, and workspace dismissal.
  - Cancel or invalidate stale UI tasks and asynchronous preview results safely.
  - **Acceptance:** No stale preview, lost selection, duplicated playback task, or mutation after the workspace has closed.

## P0.3 Main toolbar and workspace chrome

- [ ] **ED-P0-011 - Rebuild the editor top bar**
  - Match reference placement and hierarchy for back, project/composition title, project settings, overflow, and export/share.
  - Match compact title truncation and format metadata.
  - **Acceptance:** Controls occupy the reference positions at supported iPhone and iPad sizes and invoke real destinations/actions.

- [ ] **ED-P0-012 - Implement toolbar contextual states**
  - Define toolbar behaviour for empty composition, selected layer, multi-selection, active panel, playback, and export.
  - Match enabled, disabled, pressed, and transient states.
  - **Acceptance:** No irrelevant action is presented as active and toolbar state always reflects the current editor context.

- [ ] **ED-P0-013 - Implement undo/redo placement and availability**
  - Match the reference location and visual states for undo and redo.
  - Connect availability to the existing project history/command system.
  - **Acceptance:** Undo/redo never operates on a stale project snapshot and disabled states are accurate.

- [ ] **ED-P0-014 - Implement project settings entry and presentation**
  - Match the compact project-settings sheet and its expansion/dismissal behaviour.
  - Preserve existing Format, Preview, Editing, and Import settings contracts.
  - **Acceptance:** Settings changes update the actual project/settings model, validate input, and do not reset workspace state.

## P0.4 Composition preview

- [ ] **ED-P0-015 - Rebuild the composition preview surface**
  - Preserve the existing Metal-backed preview and frame publication path.
  - Match composition bounds, background, framing, aspect ratio, and available workspace area.
  - **Acceptance:** Preview output remains engine-rendered and matches the composition dimensions without distortion.

- [ ] **ED-P0-016 - Implement preview fit and zoom presentation**
  - Match fit-to-screen, zoom percentage, pan/zoom mode, and recenter controls.
  - Keep preview viewport state separate from layer transforms.
  - **Acceptance:** Preview navigation never changes project content or exported pixels.

- [ ] **ED-P0-017 - Implement selection overlays**
  - Present selected-layer bounds, anchor point, transform handles, rotation affordance, snapping guides, and other reference overlays.
  - Ensure overlays are not part of the rendered composition.
  - **Acceptance:** Overlay coordinates track the actual rendered transform and remain correct across preview zoom and pan.

- [ ] **ED-P0-018 - Implement preview gesture routing**
  - Match when gestures pan/zoom the canvas versus manipulate a selected layer.
  - Support the documented two-finger pan/pinch and recenter behaviour where applicable.
  - **Acceptance:** Gesture ownership is deterministic and preview gestures cannot accidentally modify layer data.

- [ ] **ED-P0-019 - Implement preview overlays and view options**
  - Add reference-supported grid, safe-area/guide, camera-frame, and view-option controls only where the reference and engine support them.
  - **Acceptance:** Overlay toggles are presentation-only and are excluded from render/export output.

- [ ] **ED-P0-020 - Verify preview freshness and resize behaviour**
  - Preserve composition identity, requested-frame, generation, and freshness guards.
  - Verify preview resizing, orientation changes, fullscreen transitions, and quality changes.
  - **Acceptance:** A late render cannot replace a newer frame or publish into a different composition.

## P0.5 Transport and timeline shell

- [ ] **ED-P0-021 - Rebuild the transport strip**
  - Match time/frame readout, previous/next frame, play/pause, marker actions, and other reference-supported transport controls.
  - **Acceptance:** Controls use the authoritative composition playback clock and frame rate.

- [ ] **ED-P0-022 - Rebuild the timeline header and ruler**
  - Match ruler typography, tick density, major/minor marks, labels, separators, and playhead treatment.
  - **Acceptance:** Ruler positions derive from the shared frame-to-x transform and remain frame-accurate at all zoom levels.

- [ ] **ED-P0-023 - Rebuild the layer information column**
  - Match layer icon, name, thumbnail, selection, visibility, lock, audio state, and overflow placement.
  - **Acceptance:** Header rows remain aligned with their corresponding timeline lanes during scroll and resize.

- [ ] **ED-P0-024 - Rebuild timeline clip and track surfaces**
  - Match clip shape, selected/unselected states, thumbnails, waveform, keyframe glyphs, track separators, and visual/audio grouping.
  - **Acceptance:** Clip geometry represents actual model timing; no decorative or fabricated timeline data is shown.

- [ ] **ED-P0-025 - Implement timeline viewport ownership**
  - Use one viewport transform for ruler, clips, playhead, markers, keyframes, cache strip, and Graph Editor.
  - **Acceptance:** Every time-based element remains aligned after zoom, pan, resize, and panel presentation.

- [ ] **ED-P0-026 - Implement compact, expanded, and immersive workspace modes**
  - Match reference-supported timeline expansion and preview expansion behaviour.
  - Preserve viewport and selection when switching modes.
  - **Acceptance:** No mode transition creates an unexpected layout jump, clipped controls, or lost state.

- [ ] **ED-P0-027 - Establish responsive iPhone and iPad geometry**
  - Match portrait, landscape, compact, regular, and wide layouts against their respective references.
  - Use tablet space intentionally without stretching phone geometry.
  - **Acceptance:** Preview, transport, timeline, and contextual controls remain usable with no overlap or inaccessible regions.

## P0.6 Interaction architecture and foundation verification

- [ ] **ED-P0-028 - Define gesture priority and arbitration**
  - Document precedence for ruler scrub, timeline pan, pinch zoom, clip drag, trim handles, layer reorder, vertical scrolling, preview manipulation, and panel dismissal.
  - **Acceptance:** Each gesture has a single owner in ambiguous regions and conflicts are covered by tests.

- [ ] **ED-P0-029 - Add stable editor accessibility identifiers**
  - Add identifiers and labels to toolbar, transport, preview controls, ruler, track rows, clips, and panel entry points.
  - **Acceptance:** Core editor flows can be automated without relying on fragile coordinate-only taps.

- [ ] **ED-P0-030 - Build P0 visual regression fixtures**
  - Capture empty composition, populated timeline, selected layer, playback, compact/expanded timeline, and open contextual surface in both appearances.
  - **Acceptance:** Baselines exist for representative iPhone and iPad sizes and are reproducible in CI/simulator.

### P0 completion gate

- [ ] The editor shell matches the approved reference hierarchy and proportions.
- [ ] Preview and timeline remain visible and usable in the expected workspace modes.
- [ ] Toolbar, transport, selection, and panel state share one authoritative editor state.
- [ ] Preview uses the existing rendering pipeline and is protected against stale frame publication.
- [ ] All timeline time-based elements share one viewport transform.
- [ ] iPhone and iPad layouts are verified against references in portrait and landscape.
- [ ] Core navigation and panel transitions preserve the current editing context.
- [ ] No enabled control is decorative or disconnected from a real action.

---

# P1 - Timeline, playback, and layer editing

## P1.1 Timeline navigation and playback

- [ ] **ED-P1-001 - Implement frame-accurate ruler scrubbing**
  - Convert touch position to composition frame using the shared viewport transform.
  - Support continuous drag feedback and deterministic commit/cancel behaviour.
  - **Acceptance:** Scrubbing lands on the correct frame at every supported zoom and frame rate.

- [ ] **ED-P1-002 - Implement pinch-to-zoom around the gesture centroid**
  - Preserve the time under the fingers while changing scale.
  - Clamp to documented minimum/maximum zoom and retain useful precision.
  - **Acceptance:** Zoom does not jump the playhead or drift the viewport unexpectedly.

- [ ] **ED-P1-003 - Implement horizontal timeline panning**
  - Support direct touch movement, inertial settling where reference-supported, and bounds management.
  - **Acceptance:** Ruler, clips, markers, playhead, and cache strip move together.

- [ ] **ED-P1-004 - Implement playback-follow behaviour**
  - Keep the playhead visible and reproduce the reference's timeline-follow policy during playback.
  - Support pause, resume, scrubbing interruption, and end-of-composition behaviour.
  - **Acceptance:** Playback never moves the ruler independently of the authoritative playback clock.

- [ ] **ED-P1-005 - Implement frame stepping and timecode editing**
  - Support previous/next frame, frame-accurate time readout, and direct time/frame entry where shown.
  - Validate timecode against composition duration and frame rate.
  - **Acceptance:** Displayed time and selected frame cannot disagree.

- [ ] **ED-P1-006 - Implement playhead auto-scroll and viewport bounds**
  - Scroll when the playhead reaches the reference-defined threshold.
  - Respect composition extent, content extent, and user-defined duration.
  - **Acceptance:** The timeline can reach the end of all content without clipping clips or keyframes.

- [ ] **ED-P1-007 - Implement loop and playback range controls**
  - Add loop/hold-to-loop and range behaviour only where reference-supported.
  - **Acceptance:** Loop boundaries are frame-accurate and playback state is restored after interruption.

- [ ] **ED-P1-008 - Implement markers and bookmarks**
  - Add, select, move, rename, delete, and navigate markers.
  - Match marker glyphs and ruler alignment.
  - **Acceptance:** Marker operations are undoable, persisted, and use the same frame-to-x mapping.

## P1.2 Layer and clip selection

- [ ] **ED-P1-009 - Implement layer selection and deselection**
  - Match layer-header and clip-body selection behaviour.
  - Keep selected layer, selected clip, and preview selection overlays synchronized.
  - **Acceptance:** Selection is stable during scrolling, panel changes, and playback.

- [ ] **ED-P1-010 - Implement multi-selection**
  - Match modifier/gesture selection and selection range behaviour from the reference.
  - Support mixed compatible layer selections only where operations are defined.
  - **Acceptance:** Multi-selection state is explicit and unsupported mixed operations are disabled.

- [ ] **ED-P1-011 - Implement selection focus and context transitions**
  - Match toolbar/panel changes when selecting audio, visual, text, shape, group, null, and precomposition layers.
  - **Acceptance:** Contextual actions always target the selected object IDs, not stale view indices.

- [ ] **ED-P1-012 - Implement layer reorder**
  - Support dedicated reorder grip and reference-supported drag affordances.
  - Show insertion indicator and auto-scroll while dragging.
  - Preserve stable ordering and visual/audio track-group rules.
  - **Acceptance:** Reorder is deterministic, undoable, and consistent with compositor order.

- [ ] **ED-P1-013 - Implement layer visibility, lock, solo, and mute controls**
  - Connect each control to its existing model/engine property where available.
  - Prevent locked layers from accidental direct manipulation.
  - **Acceptance:** Preview and audio output reflect state changes and project reopen preserves them.

- [ ] **ED-P1-014 - Implement layer rename and metadata editing**
  - Match inline or panel-based rename behaviour and keyboard/focus handling.
  - **Acceptance:** Names persist and timeline row layout handles long names without shifting other columns.

## P1.3 Clip manipulation

- [ ] **ED-P1-015 - Implement clip-body movement**
  - Move clips horizontally in time with frame snapping and bounded start positions.
  - Preserve source-in/source-duration semantics.
  - **Acceptance:** A clip cannot move before frame zero and preview/export use the committed timing.

- [ ] **ED-P1-016 - Implement clip trim handles**
  - Distinguish left/right trim from clip movement and layer reordering.
  - Respect source-media bounds, playback rate, and composition duration.
  - **Acceptance:** Trim changes the intended source/destination interval without unintended time movement.

- [ ] **ED-P1-017 - Implement split at playhead**
  - Split media at the current frame with correct source offsets and adjacent segment timing.
  - Preserve media references and layer relationships.
  - **Acceptance:** Split is frame-accurate and one undo restores the pre-split state.

- [ ] **ED-P1-018 - Implement duplicate, copy, and paste**
  - Support selected layers/clips and reference-supported paste placement.
  - Define identity regeneration, media reference reuse, and keyframe copy rules.
  - **Acceptance:** Duplicates are independent editable objects and do not share mutable identity.

- [ ] **ED-P1-019 - Implement delete and ripple-delete semantics**
  - Distinguish ordinary delete, gap-preserving removal, and ripple removal.
  - Match the reference's available actions and confirmation rules.
  - **Acceptance:** Every removal mode has explicit timing semantics and a single coherent undo transaction.

- [ ] **ED-P1-020 - Implement snapping engine presentation**
  - Display snap guides and targets for playhead, clip edges, markers, and other supported anchors.
  - Add configurable snap tolerance in frame/time units.
  - **Acceptance:** Snapping is deterministic, frame-based, and never changes the final target after commit.

- [ ] **ED-P1-021 - Implement magnetic timeline and gap handling**
  - Connect magnetic behaviour and empty-gap removal to project editing settings.
  - **Acceptance:** Gap behaviour matches the selected setting and is reversible.

- [ ] **ED-P1-022 - Implement clip insertion and track allocation**
  - Add imported media to the correct visual/audio track group and reuse compatible media layers where appropriate.
  - Preserve root timeline synchronization rules.
  - **Acceptance:** New clips receive stable track indices and survive save/reopen without order changes.

## P1.4 Layer actions and edit history

- [ ] **ED-P1-023 - Implement reference-matched layer action menu**
  - Recreate action order, icons, labels, grouping, and dismissal behaviour from captured references.
  - Include only supported actions as enabled.
  - **Acceptance:** Every enabled action invokes the corresponding command and has an accurate disabled reason otherwise.

- [ ] **ED-P1-024 - Implement group and ungroup entry points**
  - Match group creation, group naming, selection, and hierarchy presentation.
  - **Acceptance:** Group operations preserve layer order, child IDs, timing, and undo history.

- [ ] **ED-P1-025 - Route all timeline edits through command transactions**
  - Unify move, trim, reorder, split, duplicate, delete, group, visibility, lock, and marker mutations.
  - Avoid direct view-level mutation of project arrays.
  - **Acceptance:** Each user action has a defined transaction boundary and one predictable undo step.

- [ ] **ED-P1-026 - Complete undo/redo coverage for timeline operations**
  - Verify snapshots/deltas for compound gestures, interrupted gestures, multi-selection, and nested compositions.
  - **Acceptance:** Undo/redo restores exact timing, order, source ranges, selection-relevant identity, and persisted state.

- [ ] **ED-P1-027 - Implement timeline edit feedback**
  - Match drag previews, trim feedback, snap guides, insertion indicators, invalid-drop states, and commit/cancel feedback.
  - **Acceptance:** User can distinguish previewed gesture state from committed project state.

- [ ] **ED-P1-028 - Complete audio track presentation**
  - Match audio row styling, waveform density, mute/solo, volume indication, and selected audio states.
  - **Acceptance:** Waveforms correspond to the actual source and update/cancel safely when media changes.

- [ ] **ED-P1-029 - Verify timeline persistence and migration**
  - Test move, trim, reorder, split, duplicate, group, delete, audio ordering, and duration changes through save/reopen and legacy migration.
  - **Acceptance:** No edit is lost, duplicated, reordered, or silently rewritten after reopening.

### P1 completion gate

- [ ] Core timeline navigation and playback-follow are frame-accurate.
- [ ] Clips can be moved, trimmed, split, duplicated, reordered, and deleted with predictable semantics.
- [ ] Layer selection and multi-selection drive the correct contextual UI.
- [ ] Snapping, markers, audio waveforms, and track ordering remain aligned.
- [ ] Every timeline edit is transactional, undoable, saveable, and reopen-safe.
- [ ] Gesture conflicts are covered by automated tests and device interaction review.

---

# P2 - Contextual editing, properties, effects, and animation

## P2.1 Add-layer and contextual tool navigation

- [ ] **ED-P2-001 - Rebuild the Add (+) entry point**
  - Match the reference location, trigger, panel geometry, category navigation, and dismissal behaviour.
  - **Acceptance:** Add flow opens without displacing or resetting the current composition state.

- [ ] **ED-P2-002 - Implement Media browser integration**
  - Match source tabs, browsing hierarchy, selection, multi-import, permissions, progress, duplicate handling, and errors.
  - **Acceptance:** Imported media becomes real project assets and timeline layers through existing media services.

- [ ] **ED-P2-003 - Implement Audio browser integration**
  - Match audio category navigation and Files integration.
  - Support audio import and supported video-audio extraction.
  - **Acceptance:** Imported audio creates a valid audio track with correct duration and source metadata.

- [ ] **ED-P2-004 - Implement Shapes picker**
  - Match reference grid density, iconography, labels, categories, and selection feedback.
  - Enable only model-backed shape generators.
  - **Acceptance:** Supported shapes create editable layers; unsupported shape variants remain disabled with a clear reason.

- [ ] **ED-P2-005 - Implement Text creation flow**
  - Match text entry, initial layer creation, keyboard presentation, and transition to text properties.
  - **Acceptance:** Text creation produces a real editable text layer and persists through reopen.

- [ ] **ED-P2-006 - Implement Elements and Presets navigation**
  - Match library layout, preview, categories, search, insertion, and selected-layer preset actions.
  - **Acceptance:** Project elements and presets use existing package/store contracts; unavailable content is not fabricated.

- [ ] **ED-P2-007 - Implement contextual tool availability matrix**
  - Define available actions per layer type and selection state.
  - **Acceptance:** Tools are shown, hidden, or disabled consistently with `docs/UI-ENGINE-COVERAGE.md`.

## P2.2 Move & Transform and property panels

- [ ] **ED-P2-008 - Rebuild Move & Transform panel**
  - Match Move, Rotate, Scale, and Skew mode tabs, value readouts, utility rail, trackpad/direct manipulation surface, and close/confirm actions.
  - **Acceptance:** Panel proportions and control order match the reference on iPhone and iPad.

- [ ] **ED-P2-009 - Implement transform direct manipulation**
  - Support translation, rotation, scale, skew, anchor-point editing, and Fine mode where supported.
  - **Acceptance:** Gestures update the canonical transform model and live preview without coordinate drift.

- [ ] **ED-P2-010 - Implement numeric transform entry**
  - Support coordinate/value entry, validation, keyboard focus, units, sign, precision, and reset where shown.
  - **Acceptance:** Numeric entry and gesture edits update the same underlying property and undo transaction.

- [ ] **ED-P2-011 - Implement transform keyframe controls**
  - Match add/remove keyframe, previous/next keyframe, and auto-keyframe affordances.
  - **Acceptance:** Keyframe state reflects the current frame and selected transform property.

- [ ] **ED-P2-012 - Rebuild Color & Fill panel**
  - Support model-backed fill types, color picker, opacity, gradients only where implemented, and eyedropper only where available.
  - **Acceptance:** UI never exposes a fill type that the renderer cannot evaluate.

- [ ] **ED-P2-013 - Rebuild Border & Shadow panel**
  - Match border/stroke width, color, alignment, join/cap, shadow offset, blur, spread, and opacity controls supported by the model.
  - **Acceptance:** Values update actual layer style and preview/export output consistently.

- [ ] **ED-P2-014 - Rebuild Blending & Opacity panel**
  - Match opacity, blend-mode selection, grouping, and compositing controls.
  - **Acceptance:** Unsupported blend modes are not offered and supported modes match preview/export.

- [ ] **ED-P2-015 - Implement property panel navigation**
  - Match panel entry, back navigation, tab ordering, close behaviour, and transitions.
  - Preserve selected property and timeline position across panel changes.
  - **Acceptance:** Contextual navigation is reversible and never changes the active layer unexpectedly.

## P2.3 Effects workflow

- [ ] **ED-P2-016 - Rebuild Effects browser**
  - Match effect categories, search, result density, icons/thumbnails, descriptions, and add feedback.
  - **Acceptance:** Only registered built-in or installed package effects can be added.

- [ ] **ED-P2-017 - Rebuild effect stack**
  - Match effect ordering, enable/disable, expand/collapse, duplicate, copy/paste, and removal actions.
  - **Acceptance:** Stack state is driven by the actual layer model and effect runtime.

- [ ] **ED-P2-018 - Implement effect parameter inspector**
  - Generate controls from effect parameter definitions with correct ranges, units, defaults, grouping, and keyframe support.
  - **Acceptance:** Parameter edits are validated, undoable, persisted, and visible in preview/export.

- [ ] **ED-P2-019 - Implement effect reorder and stack limitations**
  - Preserve the current separation between built-in and package effect arrays until the model supports one interleaved order.
  - **Acceptance:** UI does not imply arbitrary interleaving or reorder across unsupported stack boundaries.

- [ ] **ED-P2-020 - Implement effect copy/paste and presets**
  - Match reference copy/paste semantics and selected-layer targeting.
  - **Acceptance:** Effect copies regenerate identities safely and preserve parameter compatibility.

## P2.4 Text, shape, and audio properties

- [ ] **ED-P2-021 - Rebuild Text properties**
  - Include font family, size, weight, style, alignment, line spacing, tracking, fill, stroke, and supported text layout controls.
  - **Acceptance:** Controls map to actual text model fields and render correctly in preview/export.

- [ ] **ED-P2-022 - Implement font selection and font availability**
  - Present installed and app-supported font families with accurate previews and fallback behaviour.
  - **Acceptance:** Missing fonts do not crash project loading or silently change saved font identity.

- [ ] **ED-P2-023 - Rebuild Shape properties**
  - Match geometry, fill, stroke, border, shadow, and supported shape-specific parameters.
  - **Acceptance:** Panel contents adapt to the selected shape model and do not expose unsupported generators.

- [ ] **ED-P2-024 - Rebuild Audio properties**
  - Include volume, pan/balance where supported, fades, waveform, source information, and audio effects entry points.
  - **Acceptance:** Controls affect the actual audio mix and export path, not only the displayed values.

- [ ] **ED-P2-025 - Implement audio keyframe affordances**
  - Support keyframe entry for model-backed audio properties and navigate between keys.
  - **Acceptance:** Audio automation is frame-accurate and survives save/reopen.

## P2.5 Keyframes, easing, and Graph Editor

- [ ] **ED-P2-026 - Rebuild keyframe lane presentation**
  - Match property lanes, keyframe diamonds, selected state, current-time indicator, and keyframe navigation.
  - **Acceptance:** Keyframes align with clips and ruler through the shared viewport transform.

- [ ] **ED-P2-027 - Implement keyframe selection and editing**
  - Support add, select, multi-select, move, copy, paste, delete, and duplicate where reference-supported.
  - **Acceptance:** Multi-key edits preserve relative frame/value offsets and cannot create invalid duplicate frames on one property.

- [ ] **ED-P2-028 - Rebuild easing preset interface**
  - Match preset categories, two-column/compact presentation where shown, selection state, overshoot, and copy/paste curve actions.
  - **Acceptance:** Each adjacent keyframe interval retains its own easing curve.

- [ ] **ED-P2-029 - Rebuild Value Graph**
  - Plot property value over composition time with independent dimensions, keyframe points, Bezier handles, and frame-accurate selection.
  - **Acceptance:** Graph samples use the canonical evaluator and the shared timeline viewport.

- [ ] **ED-P2-030 - Rebuild Speed Graph**
  - Plot signed scalar velocity or spatial path-speed magnitude with zero baseline and editable incoming/outgoing speed/influence handles.
  - **Acceptance:** Speed graph represents the derivative of the same evaluated curve shown in Value Graph.

- [ ] **ED-P2-031 - Rebuild Easing Curve editor**
  - Use normalized interval time/progress with direct cubic Bezier handle editing and overshoot support.
  - **Acceptance:** Editing a curve changes the same interpolation used by preview and export.

- [ ] **ED-P2-032 - Implement graph utility rail and mode navigation**
  - Match keyframe navigation, add/select, property/dimension selection, graph actions, and distinct Value/Speed/Easing modes.
  - **Acceptance:** The three graph modes are visibly and behaviourally distinct.

- [ ] **ED-P2-033 - Integrate Graph Editor edits with history and persistence**
  - Route graph edits through canonical timeline transactions and the existing evaluator.
  - **Acceptance:** Graph changes are live, undoable, saveable, and identical in preview and export after reopening.

### P2 completion gate

- [ ] Add-layer workflows create real model-backed layers and media assets.
- [ ] Contextual panels match the reference and edit actual project properties.
- [ ] Transform, style, text, shape, audio, and effects changes use canonical mutation APIs.
- [ ] Keyframes, Value Graph, Speed Graph, and Easing Curve share one evaluator and time coordinate system.
- [ ] Preview and export produce the same result for every supported property/effect edit.
- [ ] Unsupported panel controls remain visibly unavailable and cannot alter project state.

---

# P3 - Advanced composition, parity, and production readiness

## P3.1 Composition hierarchy and advanced layer operations

- [ ] **ED-P3-001 - Complete group hierarchy presentation**
  - Match nested row indentation, expand/collapse, group selection, child selection, and group actions.
  - **Acceptance:** Hierarchy reflects the canonical parent relationships without confusing track stacking order.

- [ ] **ED-P3-002 - Complete precomposition workflow**
  - Match precompose action, options, generated composition, parent layer, navigation into nested composition, and return navigation.
  - **Acceptance:** Timing, source identity, media references, track order, and parent offsets remain correct.

- [ ] **ED-P3-003 - Implement safe un-precompose workflow**
  - Add a targeted operation that restores nested layers, timing, media references, mattes, and history.
  - **Acceptance:** Un-precompose is lossless for supported compositions and is one undoable transaction.

- [ ] **ED-P3-004 - Complete parenting UI**
  - Match parent assignment, hierarchy display, parent picker, clear-parent action, and chained relationships.
  - **Acceptance:** Parenting follows the existing hierarchy model, rejects cycles/self-parenting, and does not derive parentage from track order.

- [ ] **ED-P3-005 - Complete Null object workflow**
  - Add, rename, transform, parent, hide/select, and remove null control layers.
  - **Acceptance:** Nulls remain non-rendering control layers and affect children only through supported transform evaluation.

- [ ] **ED-P3-006 - Complete nested composition timeline navigation**
  - Match entering/exiting nested compositions and breadcrumb/back behaviour.
  - **Acceptance:** Each composition maintains its own local frame space while parent offsets remain correct.

- [ ] **ED-P3-007 - Implement advanced layer retiming UI**
  - Provide layer speed and time-remap entry points with explicit supported interpolation choices.
  - **Acceptance:** Time Remapping remains a layer property and uses the shared graph evaluator; optical flow is not shown as available.

## P3.2 Masks, vector paths, and unavailable advanced features

- [ ] **ED-P3-008 - Define general mask data and interaction contract**
  - Specify editable mask paths, modes, inversion, feather, expansion, ordering, and target-layer relationship.
  - **Acceptance:** Contract is documented before exposing a general mask editor.

- [ ] **ED-P3-009 - Implement general mask authoring UI and engine integration**
  - Add, select, edit, reorder, enable/disable, and remove masks where the model and compositor support them.
  - **Acceptance:** Mask preview and export match; unsupported mask modes are disabled rather than simulated.

- [ ] **ED-P3-010 - Complete editable vector path workflow**
  - Support point selection, point insertion/deletion, tangent editing, close/open path, fill, stroke, and path transforms.
  - **Acceptance:** Edits update the real vector path model and render deterministically.

- [ ] **ED-P3-011 - Define brush/drawing capability boundary**
  - Distinguish existing point-defined vector paths from pressure-aware freehand brushes.
  - **Acceptance:** Brush UI remains unavailable until a stroke model, input sampling, and renderer exist.

- [ ] **ED-P3-012 - Add SVG import only after parser validation**
  - Define safe parsing, supported path/style mapping, unsupported feature reporting, and asset security.
  - **Acceptance:** Imported SVG content maps to editable Flow objects without executing embedded content.

- [ ] **ED-P3-013 - Add layered PSD import only after importer validation**
  - Define layer extraction, visibility, blend mode, alpha, ordering, color profile, and project mapping.
  - **Acceptance:** Imported PSD layer hierarchy and appearance are validated against a known fixture set.

- [ ] **ED-P3-014 - Gate Camera, Adjustment Layer, Transitions, 3D, and Motion Sculpt**
  - Keep these controls disabled with concise capability explanations until their models and renderers are complete.
  - **Acceptance:** No placeholder object is inserted and no unsupported effect is presented as working.

## P3.3 Media, export, and workspace continuity

- [ ] **ED-P3-015 - Complete replace-media workflow**
  - Match source replacement entry points, file selection, compatibility checks, and confirmation.
  - **Acceptance:** Replacement preserves layer timing, transforms, effects, keyframes, and identity where compatible.

- [ ] **ED-P3-016 - Complete media relink and missing-source presentation**
  - Present missing media state, locate/relink action, and clear recovery feedback.
  - **Acceptance:** Relinking does not silently substitute a different asset or break dependent clips.

- [ ] **ED-P3-017 - Complete export entry from the editor**
  - Match export/share entry, format/settings hierarchy, output preview, progress, cancellation, and completion.
  - **Acceptance:** Existing MP4/H.264 export is wired end to end; unsupported output formats are not advertised as available.

- [ ] **ED-P3-018 - Preserve workspace state during export**
  - Keep project editing context stable while export runs and handle backgrounding/cancellation safely.
  - **Acceptance:** Export does not mutate editor selection, viewport, or project data and reports failures accurately.

- [ ] **ED-P3-019 - Complete project settings interactions**
  - Validate format changes, preview settings, editing preferences, duration, and background changes on populated projects.
  - **Acceptance:** Changes preserve layer alignment and respect existing duration/manifest migration rules.

- [ ] **ED-P3-020 - Implement recovery and unsaved-edit feedback**
  - Surface autosave, pending operations, recoverable errors, and project restoration states without disruptive modal spam.
  - **Acceptance:** Users can identify whether edits are saved and recover safely after interruption.

## P3.4 Performance, accessibility, and visual parity

- [ ] **ED-P3-021 - Profile editor scrolling and gesture performance**
  - Profile large layer counts, long compositions, dense keyframes, waveforms, and simultaneous preview rendering.
  - **Acceptance:** No unbounded view/task growth or avoidable main-thread work is present.

- [ ] **ED-P3-022 - Optimize timeline rendering**
  - Virtualize offscreen rows, bound waveform/keyframe drawing, cache stable geometry, and avoid rebuilding unrelated panels.
  - **Acceptance:** Timeline remains responsive with representative large projects and memory use remains bounded.

- [ ] **ED-P3-023 - Optimize contextual panel presentation**
  - Avoid layout thrash and repeated expensive model evaluation while panels open, close, or switch.
  - **Acceptance:** Panel transitions remain smooth without preview stalls or state loss.

- [ ] **ED-P3-024 - Complete VoiceOver and keyboard accessibility**
  - Add semantic grouping, labels, values, adjustable actions, focus order, hardware keyboard shortcuts where supported, and accessible gesture alternatives.
  - **Acceptance:** Core editing tasks can be completed with assistive technologies where the platform permits.

- [ ] **ED-P3-025 - Complete Dynamic Type and contrast verification**
  - Verify compact labels, numeric fields, menus, sheets, selection indicators, and custom accent contrast at supported text sizes.
  - **Acceptance:** Critical controls remain readable and reachable in dark and light appearance.

- [ ] **ED-P3-026 - Complete haptic and motion feedback**
  - Match selection, snapping, keyframe, trim, reorder, and commit feedback.
  - Respect reduced-motion and haptic preferences.
  - **Acceptance:** Feedback confirms meaningful actions without becoming noisy or blocking interaction.

- [ ] **ED-P3-027 - Build the full editor screenshot matrix**
  - Cover iPhone and iPad, portrait and landscape, dark and light, empty/populated projects, selection states, timeline modes, and major panels.
  - **Acceptance:** Visual regression coverage is repeatable and differences are reviewed against the correct reference capture.

- [ ] **ED-P3-028 - Complete end-to-end editor regression suite**
  - Exercise create/open, add media, add shape/text, select, transform, keyframe, effect, move/trim/split, undo/redo, save/reopen, nested composition, and export.
  - **Acceptance:** All supported operations produce deterministic project state and matching preview/export output.

- [ ] **ED-P3-029 - Audit all visible editor controls**
  - Inspect every button, menu item, gesture affordance, disabled entry, numeric field, and panel action.
  - **Acceptance:** No dead controls, misleading labels, unexplained disabled states, or accidental project mutations remain.

- [ ] **ED-P3-030 - Final reference parity review**
  - Compare the completed workspace against the required Alight Motion captures on matching device classes.
  - Record remaining differences with screenshots, severity, and rationale.
  - **Acceptance:** All critical geometry and interaction mismatches are resolved; unavoidable platform differences are documented.

### P3 completion gate

- [ ] Supported advanced composition workflows are complete and lossless.
- [ ] Unsupported capabilities are clearly gated and never represented as functional.
- [ ] Media replacement, recovery, project settings, and export work from the editor.
- [ ] Large projects remain responsive and memory use is bounded.
- [ ] Accessibility and visual regression checks pass across supported iPhone/iPad layouts.
- [ ] End-to-end editing, persistence, undo/redo, preview, and export regressions pass.
- [ ] A final reference parity report records verified results and any explicitly accepted differences.

---

## Cross-priority engineering rules

- [ ] Keep all project mutations inside the existing domain/command/history boundary. SwiftUI views must not directly mutate serialized project arrays.
- [ ] Keep one authoritative frame/time conversion and one timeline viewport transform. Do not create separate coordinate math in clip, ruler, marker, keyframe, and graph views.
- [ ] Preserve composition identity and generation guards for every asynchronous preview, waveform, import, and export result.
- [ ] Keep preview and export evaluation deterministic and use the same property/effect semantics.
- [ ] Preserve project-format compatibility and migration behaviour documented in `docs/TIMELINE-MODEL.md`.
- [ ] Keep UI capability states synchronized with `docs/UI-ENGINE-COVERAGE.md`; update that document when an engine capability genuinely changes.
- [ ] Avoid adding a new dependency unless the existing SwiftUI, UIKit, AVFoundation, Core Animation, Core Image, Metal, or local package stack cannot meet the requirement.
- [ ] Do not create duplicate service singletons or a second project/history authority.
- [ ] Keep new editor code modular by responsibility; do not split every small view into its own package.
- [ ] Add unit tests for coordinate conversion, gesture mapping, command transactions, and model invariants; add UI tests for user-visible workflows.
- [ ] Record evidence for completed tasks: source files, test names/results, simulator screenshots, and device recordings where required.
- [ ] A task is complete only when its acceptance criteria pass. A compiling view or visible button is not completion.

## Working sequence

1. Complete P0 reference audit and workspace shell before redesigning secondary tools.
2. Finish P1 timeline and layer manipulation as one cohesive editing loop.
3. Integrate P2 contextual editing and animation against the real model and evaluator.
4. Finish P3 advanced composition, capability gating, accessibility, performance, and end-to-end verification.
5. Keep this file current. Mark tasks only after evidence exists; record blockers and engine dependencies beside the affected task.

## Authoritative supporting documents

- `docs/design.md` - Flow visual system, platform constraints, and screen-level design direction.
- `docs/ALIGHT-MOTION-PARITY-RESEARCH.md` - Reference behaviour, evidence quality, and required capture set.
- `docs/References/` - Supplied editor, timeline, panel, and export visual references.
- `docs/timeline-design.md` - Workspace hierarchy, playback/cache behaviour, timeline and Graph Editor requirements.
- `docs/TIMELINE-MODEL.md` - Timeline ownership, timing, nesting, persistence, and migration rules.
- `docs/UI-ENGINE-COVERAGE.md` - Supported engine features and unavailable capabilities.
- `docs/animation-graph-parity.md` - Graph Editor behaviour and evaluator contract.
- `docs/ENGINE-DESIGN.md` and `docs/architecture.md` - Existing engine and application architecture.

## Out of scope for this checklist

- Home, Projects, global Settings, onboarding, and app-wide navigation redesign.
- Replacing or rewriting the rendering engine, audio engine, media pipeline, project format, or export engine without a separately justified technical task.
- Implementing unsupported features solely to make a menu look complete.
- Copying Alight Motion branding, proprietary assets, source code, or private implementation details.


---

# App-level UI refinement (2026-12-24)

> Scope: Home, Projects, Settings, project-package presentation, Help & Support, patch notes and first-run onboarding. Preserve the existing editor engine and established Flow visual language.

## P0 - First-run experience and shared behavior
- [ ] **APP-P0-001 - Add three-page first-run onboarding**: welcome motion artwork, workflow introduction, theme selection, swipe/automatic/arrow navigation, and transition to Home.
- [ ] **APP-P0-002 - Persist onboarding completion** and never show onboarding again unless app data is reset.
- [ ] **APP-P0-003 - Make Reduce Interface Motion comprehensive**, including aspect previews, onboarding artwork, repeating animations and page transitions.
- [ ] **APP-P0-004 - Make density a real app-wide layout mode** with Default and Compact options; update shared geometry without shrinking touch targets.
- [ ] **APP-P0-005 - Add regression tests** for onboarding, theme selection, reduced motion, density and toast feedback.

## P1 - Home and Projects
- [ ] **APP-P1-001 - Fix welcome artwork loading** and verify it appears in the packaged app.
- [ ] **APP-P1-002 - Rebuild Home project cards** with compact thumbnails, name, dimensions, aspect ratio, stable edit time and Open Project action.
- [ ] **APP-P1-003 - Replace ticking project timestamps** with Just now, minute-relative labels and calendar dates.
- [ ] **APP-P1-004 - Add toasts** for import, duplication and deletion, including bulk deletion.
- [ ] **APP-P1-005 - Refine New Composition close control** and verify its preview respects Reduce Motion.

## P2 - Settings and support
- [ ] **APP-P2-001 - Collapse all Settings sections by default** without removing existing settings.
- [ ] **APP-P2-002 - Expose the font library** through a Files importer for TTF, OTF and TTC fonts; apply selected fonts after restart.
- [ ] **APP-P2-003 - Replace Comfortable/Compact with Default/Compact** and migrate old Comfortable preferences.
- [ ] **APP-P2-004 - Audit shared layouts** so density updates immediately across Home, Projects, Settings and editor chrome.
- [ ] **APP-P2-005 - Add practical Help guides** for creation, import, timeline, animation, export and project packages.
- [ ] **APP-P2-006 - Add an email bug-report flow** to officialtoxxictech@gmail.com with reproduction details and device/app metadata.
- [ ] **APP-P2-007 - Keep Device Information in Settings only**.

## P3 - Patch notes and project package UX
- [ ] **APP-P3-001 - Redesign Patch Notes** using collapsible Settings-style sections, closed by default.
- [ ] **APP-P3-002 - Add per-change flags** for New, Fixed, Improved, Removed and Changed.
- [ ] **APP-P3-003 - Simplify project-package information** to project name, dimensions, frame rate, duration and included-media status.
- [ ] **APP-P3-004 - Remove irrelevant implementation/security commentary** from user-facing package screens.
- [ ] **APP-P3-005 - Verify package actions and toast messages** against success and failure paths.

## P4 - Verification and polish
- [ ] **APP-P4-001 - Verify customization controls** update live views and persist after relaunch.
- [ ] **APP-P4-002 - Verify onboarding** on fresh install and upgrade paths for all three themes.
- [ ] **APP-P4-003 - Verify bug-report email** with and without a configured Mail account.
- [ ] **APP-P4-004 - Run XcodeGen, simulator build and full tests**; inspect iPhone and iPad screenshots.
- [ ] **APP-P4-005 - Review the final diff and update task statuses** only from build, test and runtime evidence.


---

# FLOW Intelligence and Apple Vision engine (2026-12-24)

> Scope: Build a standalone AI workspace with on-device Apple Vision processing, independent of the main editor. AI results are exported artifacts. Users can save supported image/video results to Photos, share/export any report, or add generated files to a FLOW project's media bin. Do not create timeline layers, keyframes, effects or editor mutations in this phase.
>
> Platform: iOS/iPadOS 17 minimum. Use the original Vision request API where required by iOS 17; newer APIs must be availability-gated. Keep Vision services independent of SwiftUI and ProjectStore.

## Architecture contract

- `Core/AI` owns Vision requests, video frame sampling/tracking, result models, export and AI history.
- `Features/AI` owns the AI workspace, source selection, tool configuration, preview, progress and result actions.
- `ProjectStore.addGeneratedMedia` copies generated artifacts into project-owned Media storage and updates the media manifest only. It must not create a timeline clip.
- `FlowAIExportService` writes durable result files and saves supported image/video files to Photos.
- `FlowAIHistoryStore` stores bounded activity metadata. It must not become the source of truth for project media.
- Never overwrite imported source media. Never claim identity recognition from face landmarks. Never claim Vision is generative AI or speech recognition.
- A tool is Available only when its end-to-end processing, output and acceptance tests pass.

## P0 - Standalone AI workspace and output foundation

- [ ] **AI-P0-001 - Replace the placeholder AI page** with FLOW Intelligence while preserving the shared app header, navigation dock, theme and responsive layout.
- [ ] **AI-P0-002 - Build the tool catalogue** grouped into Cutout & Segmentation, Motion & Tracking, Recognition, Pose & Movement, and Image Intelligence.
- [ ] **AI-P0-003 - Add dedicated tool workspaces** with source requirements, import/picker flows, settings, progress, cancellation, errors and reset.
- [ ] **AI-P0-004 - Add persistent AI activity history** with tool, source, status, timestamp and output reference; bound history size and handle corrupt history safely.
- [ ] **AI-P0-005 - Add shared result preview and export actions** for PNG, MOV and JSON outputs.
- [ ] **AI-P0-006 - Add Save to Photos** using add-only Photos authorization for compatible image/video outputs.
- [ ] **AI-P0-007 - Add Add to Project** which stores generated output in a selected project's media bin without creating a layer or timeline clip.
- [ ] **AI-P0-008 - Add Share/Export** through the iOS share sheet for every generated artifact, including analysis JSON.
- [ ] **AI-P0-009 - Add truthful tool status, VoiceOver labels and stable UI test identifiers**.
- [ ] **AI-P0-010 - Verify all AI screens with FLOW theme, font, accent, density, localization and Reduce Motion settings**.

## P1 - Still-image Apple Vision engine

- [ ] **AI-P1-001 - Establish typed Vision result models** for normalized bounds, points, faces, text, barcodes, shapes, pose, quality and confidence.
- [ ] **AI-P1-002 - Implement semantic person segmentation** with quality selection and transparent PNG output.
- [ ] **AI-P1-003 - Implement foreground instance segmentation** and transparent cutout generation for all selected instances.
- [ ] **AI-P1-004 - Implement OCR** with recognized text, confidence, language configuration and normalized text bounds.
- [ ] **AI-P1-005 - Implement image classification** with ranked labels and confidence.
- [ ] **AI-P1-006 - Implement face rectangles/landmarks and face-capture quality** without identity inference.
- [ ] **AI-P1-007 - Implement barcode and QR detection** with payload, symbology, bounds and confidence.
- [ ] **AI-P1-008 - Implement human rectangle, rectangle and document-region detection** with normalized corners and confidence.
- [ ] **AI-P1-009 - Implement contour detection and horizon estimation** with normalized outputs.
- [ ] **AI-P1-010 - Implement 2D human body, hand and animal pose** with named normalized joints and confidence.
- [ ] **AI-P1-011 - Implement 3D human body pose** with camera-relative coordinates and depth-data awareness.
- [ ] **AI-P1-012 - Implement attention/objectness saliency and image-aesthetics scoring**; provide meaningful result visualization and explain score limitations.
- [ ] **AI-P1-013 - Implement feature-print visual similarity** with distance comparison and input validation.
- [ ] **AI-P1-014 - Implement optical-flow generation** with equal-dimension validation, accuracy selection and explicit memory release.
- [ ] **AI-P1-015 - Add fixture tests** for orientation, alpha preservation, empty detections, confidence filtering, normalized coordinates and malformed inputs.

## P2 - Video analysis and tracking

- [ ] **AI-P2-001 - Build bounded AVFoundation frame sampling** with explicit timebase, preferred transform, frame-rate cap, maximum-frame cap and cancellation.
- [ ] **AI-P2-002 - Implement per-frame Vision analysis reports** with timestamps and stable frame indices.
- [ ] **AI-P2-003 - Implement manually seeded object tracking** with normalized ROI, confidence threshold, tracking-level selection and sequence reset.
- [ ] **AI-P2-004 - Implement rectangle tracking** from detected rectangle observations.
- [ ] **AI-P2-005 - Implement optical-flow sampling between equal-sized video frames** with bounded memory and output summaries.
- [ ] **AI-P2-006 - Implement transparent person-cutout video export** through AVAssetReader and HEVC-with-alpha AVAssetWriter, with capability checks, progress, cancellation and failure cleanup.
- [ ] **AI-P2-007 - Preserve source frame timing and orientation** in video outputs; document audio handling and supported output codecs.
- [ ] **AI-P2-008 - Add long-video limits and configurable sampling density** so full-resolution inference never runs on every frame by default.

## P3 - Output, persistence and reliability

- [ ] **AI-P3-001 - Verify PNG alpha, pixel dimensions, orientation and color-space behaviour** using real image fixtures.
- [ ] **AI-P3-002 - Verify transparent HEVC alpha** by reopening exported files and inspecting decoded frame alpha on supported devices.
- [ ] **AI-P3-003 - Add Photos authorization denial/revocation handling** and verify successful image and video creation.
- [ ] **AI-P3-004 - Verify project-media import** including atomic file copy, manifest save, rollback, duplicate names and project deletion.
- [ ] **AI-P3-005 - Add retry and delete controls for AI activity records**; ensure deleted history does not silently delete project or Photos assets.
- [ ] **AI-P3-006 - Add output retention and storage cleanup** for temporary inputs, orphaned AI outputs and failed jobs.
- [ ] **AI-P3-007 - Add cancellation/stale-result protection** for all tool workspaces and file imports.
- [ ] **AI-P3-008 - Add thermal, memory and battery-aware scheduling** with bounded Vision concurrency and no unbounded frame inference.
- [ ] **AI-P3-009 - Add privacy documentation** for local processing, temporary source copies, Photos permission and project media storage.
- [ ] **AI-P3-010 - Add full UI, service, persistence and export regression tests** for iPhone and iPad.

## P4 - Verification and later editor integration

- [ ] **AI-P4-001 - Run XcodeGen and the complete iOS simulator test suite**; resolve all compiler warnings/errors and test failures.
- [ ] **AI-P4-002 - Run an unsigned IPA build** and verify the generated artifact.
- [ ] **AI-P4-003 - Verify real-device segmentation, HEVC alpha encoding, Photos saving and project-media persistence** across supported hardware tiers.
- [ ] **AI-P4-004 - Profile memory, thermal load, latency and battery impact** for large stills and long videos.
- [ ] **AI-P4-005 - Update `docs/UI-ENGINE-COVERAGE.md` and release notes** from verified capability status.
- [ ] **AI-P4-006 - Create a separate future plan for editor integration**: importing AI outputs as layers, mapping tracking to transforms/keyframes, smart reframe, masks, undo/redo, persistence and render parity. This task is intentionally not part of the current standalone AI phase.

## Current implementation inventory

- `Features/AI/AIWorkspaceView.swift`: FLOW Intelligence tool library, source selection, standard and advanced workspaces, history retry/deletion/cleanup and output actions.
- `Features/AI/FlowAIAdvancedWorkspaceView.swift`: optical-flow, visual-similarity, registration, tracking, trajectories, custom Core ML, lens-smudge, person-instance selection, VisionKit document scanning and live interactive text/barcode workflows.
- `Core/AI/FlowVisionAdvancedEngine.swift`: rectangle tracking, trajectory detection, translation/homography registration, custom Core ML inference, lens-smudge confidence and bounded optical-flow vectors.
- `Core/AI/FlowVisionModels.swift`: typed still/video analysis result models.
- `Core/AI/FlowVisionEngine.swift`: still-image segmentation, OCR, classification, faces, barcodes, rectangles, documents, contours, horizon, saliency, 2D/3D human pose, hand pose, animal pose, aesthetics, feature-print comparison and optical-flow generation.
- `Core/AI/FlowVisionVideoTracker.swift`: bounded manually seeded object tracking.
- `Core/AI/FlowVisionVideoCutoutExporter.swift`: transparent HEVC-with-alpha video export with first-track audio passthrough when supported.
- `Core/AI/FlowAIExportService.swift`: durable PNG/JSON output and Photos saving.
- `Core/AI/FlowAIHistoryStore.swift`: bounded persistent activity metadata, source restoration for retries, deletion and orphaned-output cleanup.
- `ProjectStore.addGeneratedMedia`: generated media-bin import without timeline mutation.
- Implementation is not considered complete until the CI and real-device acceptance gates above pass.


---

# FLOW Intelligence: Advanced Vision Implementation

Scope: expand the standalone on-device Vision workspace. Keep iOS/iPadOS 17 as the deployment baseline. Newer OS and hardware APIs must be gated at the feature boundary. Do not integrate outputs into the editor timeline in this phase.

## P0 - Engine correctness and capability gates
- [ ] AI-ADV-P0-001 Central capability registry for OS and hardware-gated Vision features.
- [ ] AI-ADV-P0-002 Runtime availability checks and iOS 17 fallbacks.
- [ ] AI-ADV-P0-003 Tests for transform serialization, motion-vector sampling, invalid ROI, and model result normalization.
- [ ] AI-ADV-P0-004 Serialize optical-flow requests, bound sampling, and release pixel buffers promptly.
- [ ] AI-ADV-P0-005 Reject unsupported custom-model file types and never execute imported code.

## P1 - Advanced Vision engine
- [ ] AI-ADV-P1-001 Rectangle tracking across sampled video frames.
- [ ] AI-ADV-P1-002 Trajectory detection with point timestamps and curve coefficients.
- [ ] AI-ADV-P1-003 Translational and homographic image registration.
- [ ] AI-ADV-P1-004 Lens-smudge detection with OS and hardware gates.
- [ ] AI-ADV-P1-005 Custom Core ML model loading for .mlmodel, .mlpackage, and .mlmodelc.
- [ ] AI-ADV-P1-006 Normalize custom-model classification, object-detection, and generic observations.
- [ ] AI-ADV-P1-007 Dedicated optical-flow workspace with bounded vector visualization and export.
- [ ] AI-ADV-P1-008 Visual-similarity workspace with two-image comparison and distance interpretation.
- [ ] AI-ADV-P1-009 Person-instance chooser with per-person preview and selected-instance export.

## P2 - Capture and document workflows
- [ ] AI-ADV-P2-001 VisionKit multi-page document scanner and PDF export.
- [ ] AI-ADV-P2-002 Interactive live text and barcode scanning with VisionKit DataScanner.
- [ ] AI-ADV-P2-003 Camera permission, availability, and simulator fallback states.
- [ ] AI-ADV-P2-004 Persist source references so history retry can restore inputs.
- [ ] AI-ADV-P2-005 Per-record deletion, bulk deletion, retry, and safe output cleanup.

## P3 - Transparent video production
- [ ] AI-ADV-P3-001 Preserve source audio in HEVC-with-alpha exports.
- [ ] AI-ADV-P3-002 Validate audio formats, timestamps, channel layouts, and writer passthrough support.
- [ ] AI-ADV-P3-003 Handle variable frame rate, rotation, cancellation, and partial-file cleanup.
- [ ] AI-ADV-P3-004 Verify alpha and audio playback on physical devices and in Photos/Files/AVPlayer.

## P4 - UI and release verification
- [ ] AI-ADV-P4-001 Add advanced tools to FLOW Intelligence navigation and categories.
- [ ] AI-ADV-P4-002 Add tool-specific progress, empty, unsupported, failure, cancellation, and completed states.
- [ ] AI-ADV-P4-003 For iOS 18-only features, block execution before iOS 18 and show: "This feature is only available on iOS 18. Update iOS to use it. (But honestly, iOS 17 is peak asf. Don't let us convince you.)"
- [ ] AI-ADV-P4-004 For iOS 26 or hardware-gated features, explain their actual requirement rather than showing the iOS 18 message.
- [ ] AI-ADV-P4-005 Add retry/deletion/cleanup controls and an explicit source/output retention policy.
- [ ] AI-ADV-P4-006 Verify on an older iOS 17 device, a current iOS 17/18 device, and an iOS 18+ device.

## Implementation evidence
The advanced engine file currently implements rectangle tracking, trajectory detection, translational/homographic registration, custom Core ML inference, lens-smudge confidence, and sampled optical-flow vectors. Keep these items unchecked until CI and device verification pass.


## 2026-12-24: Alight Motion editor workspace implementation pass

Reference scope: `ALIGHT_MOTION.md` and `ALIGHT_MOTION_UI_ATLAS.md` from the Motive `rebranding/docs` research branch only. Blurr research is excluded.

Implementation record:
- [x] Increased the default compact timeline allocation to approximately one-third of the usable workspace height, reducing the previous composition-preview allocation by approximately 30% on regular iPhone layouts.
- [x] Kept the composition preview aspect-correct and horizontally centered, with the existing timeline resize interaction retained.
- [x] Removed rectangular transport-button borders and surfaces from undo, redo and frame-step controls; changed play/pause to a circular accent control.
- [x] Restored centered-follow mode whenever playback starts and while playback frames advance, so the playhead stays at the center while ruler, clips, markers, keyframes and cache coverage move underneath it.
- [x] Redesigned ruler major/minor tick hierarchy and time labels; changed timeline markers to color-coded flag pins aligned to frame coordinates.
- [x] Added a regression test for centered playhead positioning across repeated playback frame updates.
- [ ] Run and pass the iOS Simulator Test Run workflow; review the resulting test report before closing the implementation tasks.
- [ ] Capture and compare the updated workspace on a current iPhone and iPad layout. Source changes alone do not establish visual parity.

Verification status: implementation changes are committed to `main`. Simulator CI and physical-device visual review are pending. Do not mark the P0 workspace parity tasks complete until both automated checks and the available reference review are recorded.
