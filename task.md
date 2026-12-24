# Flow - Video Editor

## Product decisions

- **Platform:** iPhone and iPad.
- **Implementation language:** Swift only.
- **UI framework:** SwiftUI.
- **Appearance:** Dark and light.
- **Visual identity:** Minimal, professional, restrained.
- **Editor direction:** Alight Motion-inspired editing workflow and interaction patterns, with original Flow branding and UI.
- **P0 scope:** Complete UI foundation across the app.
- **P0 implementation strategy:** Rebuild the UI on top of the migrated FlowEditor/Core models, storage, media, rendering, audio, timeline, and FlowEffects systems. Preserve real engine behavior; use explicit unavailable states only where a capability is genuinely missing. Do not replace working services with mock implementations.
- **Architecture:** Preserve the existing modular Swift/SwiftUI app and native Apple media/Metal implementation, with explicit boundaries between presentation, models, storage, media, rendering, and effects. No Kotlin, Java, JNI, or C++ in the app implementation.

## Product principles

1. Editing is the primary product experience. The editor must be compact, precise, touch-friendly, and efficient on phone and tablet.
2. Follow proven mobile-editor workflows: layered media, timeline navigation, contextual tools, keyframes, easing, effects, masking, audio, and export.
3. Use Alight Motion as a workflow reference, not as a source of copied branding, assets, or proprietary implementation.
4. Build real navigation and interactions. Avoid static mock screens and dead controls.
5. Support iPhone and iPad from the start, with layouts that use available space appropriately.
6. Dark and light appearances must both be intentionally designed, not produced by simply inverting colors.
7. Preserve user state when navigating between editor panels and tools.
8. Keep UI state separate from persistence, media processing, and rendering implementations.

## Modular architecture requirements

The app must remain Swift-only and modular. The app target is the composition root; feature modules must not reach into one another's private implementation.

Proposed module boundaries (exact packaging can be finalized after inspecting the initial Xcode project):

- **FlowApp:** App entry point, dependency composition, root navigation, app lifecycle.
- **FlowDesignSystem:** Semantic colors, typography, spacing, icons, reusable controls, surfaces, and motion.
- **FlowModels:** Shared value types and domain models for projects, media references, layers, tracks, and timeline time.
- **FlowContracts:** Protocols and interface contracts for project storage, media library access, timeline operations, preview rendering, export, and settings.
- **FlowHome:** Home screen and its presentation state.
- **FlowProjects:** Project library, project actions, and project browsing.
- **FlowProjectCreation:** New-project setup and validation.
- **FlowEditor:** Editor workspace composition and editor-level state.
- **FlowTimeline:** Timeline ruler, playhead, tracks, layer selection, gestures, and timeline presentation.
- **FlowInspector:** Transform and property panels.
- **FlowEffects:** Effects browser and effect-configuration UI.
- **FlowAnimation:** Keyframe and easing UI, including the Graph Editor surface.
- **FlowAudio:** Audio layer and audio-property UI.
- **FlowMedia:** Media browsing and import presentation.
- **FlowExport:** Export configuration and progress presentation.
- **FlowSettings:** App settings and appearance preferences.

Rules:
- Use Swift Package Manager local packages for modules where that creates a meaningful, testable boundary; do not create a package for every trivial view.
- Keep shared domain types and contracts in low-level modules with no dependency on feature UI.
- Feature modules may depend on DesignSystem, Models, and Contracts, but must not import unrelated feature modules to access implementation details.
- FlowApp wires concrete implementations into feature entry points.
- Use protocols and dependency injection for storage, media access, preview, timeline, and export services.
- P0 mock implementations must conform to the same contracts intended for production implementations.
- Avoid global mutable state and singleton service dependencies.
- Keep UI presentation state on the UI side; do not make the future rendering engine depend on SwiftUI.
- Add unit tests for domain types and module contracts, plus UI tests for user-visible flows.

## P0 roadmap

All tasks below begin as **not started**. Update the status and evidence as work is completed. Do not mark a task complete merely because a screen exists; its acceptance criteria must pass.

### P0.1 - Design system

- [ ] **UI-001 - Flow visual identity**
  - Define the Flow wordmark treatment, app icon direction, and visual language.
  - Use original Flow branding and avoid copying Alight Motion assets.
  - Acceptance: identity is documented and applied consistently to the app shell.
- [ ] **UI-002 - Semantic color system**
  - Define semantic background, surface, elevated surface, text, separator, accent, selection, and status colors.
  - Acceptance: all components use semantic tokens and work in both appearances.
- [ ] **UI-003 - Typography**
  - Define type roles, sizes, weights, line heights, and truncation behavior.
  - Acceptance: hierarchy is consistent and Dynamic Type does not break primary layouts.
- [ ] **UI-004 - Spacing and sizing**
  - Define spacing, corner radii, control heights, hit targets, and layout constraints.
  - Acceptance: screens use shared tokens rather than arbitrary repeated values.
- [ ] **UI-005 - Icon system**
  - Establish a consistent icon set and custom editor-symbol conventions.
  - Acceptance: icons remain legible at their intended sizes and have accessible labels where needed.
- [ ] **UI-006 - Reusable component library**
  - Build shared buttons, icon buttons, cards, rows, menus, sheets, toolbars, sliders, fields, and panel primitives.
  - Acceptance: components expose consistent states and are previewable/testable independently.
- [ ] **UI-007 - Dark and light appearance**
  - Implement intentional palettes and component treatments for both appearances.
  - Acceptance: every P0 screen is reviewed in both themes.
- [ ] **UI-008 - Motion and transition guidelines**
  - Define animation duration, easing, sheet/panel transitions, and reduced-motion behavior.
  - Acceptance: transitions are consistent and do not discard feature state.

### P0.2 - App shell and navigation

- [ ] **UI-009 - Navigation architecture**
  - Establish root navigation, route ownership, deep feature entry points, and state restoration.
  - Acceptance: navigation is testable and feature views do not own global routing.
- [ ] **UI-010 - Home screen**
  - Design and implement the Home screen as the first approved screen.
  - Include Flow identity, primary create-project action, recent projects, and clear access to the project library.
  - Acceptance: polished iPhone and iPad layouts, dark and light variants, working navigation, empty and populated states.
- [ ] **UI-011 - Projects screen**
  - Implement project browsing, thumbnails, sorting/filtering entry points, and project selection.
  - Acceptance: populated, empty, loading, and failure states; project actions are reachable.
- [ ] **UI-012 - New project workflow**
  - Implement project creation with name, aspect ratio, frame rate, and background/canvas configuration.
  - Acceptance: validation, defaults, cancellation, and successful creation work.
- [ ] **UI-013 - Settings screen**
  - Implement organized settings categories, including appearance and app preferences.
  - Acceptance: settings controls update observable app state and persist through the settings contract.
- [ ] **UI-014 - Navigation transitions**
  - Implement consistent transitions between root and feature screens.
  - Acceptance: navigation does not unexpectedly reset project or editor state.
- [ ] **UI-015 - Shared screen states**
  - Implement reusable empty, loading, error, disabled, and success presentation.
  - Acceptance: all applicable screens expose understandable states and recovery actions.

### P0.3 - Editor workspace

- [ ] **UI-016 - Editor workspace composition**
  - Build the complete editor screen structure and responsive layout.
  - Acceptance: preview, timeline, tool access, and contextual panels work together without overlap.
- [ ] **UI-017 - Preview canvas**
  - Implement canvas presentation, aspect-ratio handling, fit/fill controls, and preview background.
  - Acceptance: canvas proportions remain correct across iPhone and iPad sizes.
- [ ] **UI-018 - Timeline ruler**
  - Implement time markings, frame positions, and horizontal scale presentation.
  - Acceptance: ruler labels remain readable at supported zoom levels.
- [ ] **UI-019 - Playhead**
  - Implement the centered playhead and timeline-follow behavior.
  - Acceptance: playhead position and timeline content remain synchronized during scrubbing and playback simulation.
- [ ] **UI-020 - Playback controls**
  - Implement play, pause, previous/next frame, and time display.
  - Acceptance: controls update the shared editor presentation state.
- [ ] **UI-021 - Layer tracks**
  - Present video, audio, image, text, shape, and group track types.
  - Acceptance: track types are visually distinguishable and support selection.
- [ ] **UI-022 - Layer selection**
  - Implement selection, multi-selection affordances where applicable, and selected-layer state.
  - Acceptance: selection drives the contextual toolbar and inspector.
- [ ] **UI-023 - Contextual toolbar**
  - Present tools based on selected layer type and editor context.
  - Acceptance: unavailable tools are not shown as active and toolbar changes preserve editor state.
- [ ] **UI-024 - Properties panels**
  - Implement inspector layout, panel navigation, and panel state preservation.
  - Acceptance: switching panels does not unexpectedly change the selected layer or timeline position.
- [ ] **UI-025 - Timeline navigation gestures**
  - Implement pinch zoom, horizontal pan, and scrubbing interactions.
  - Acceptance: gestures have defined priority and do not conflict with layer selection or surrounding scroll views.
- [ ] **UI-026 - iPhone and iPad workspace adaptation**
  - Adapt preview, timeline, inspector, and tool access to available screen space.
  - Acceptance: no clipped controls or unusable panels at supported size classes and orientations.

### P0.4 - Editing interfaces

- [ ] **UI-027 - Layer actions and tools**
  - Implement add, duplicate, delete, reorder, hide, lock, and contextual layer actions.
  - Acceptance: actions update the editor's mock document state and provide undo-friendly feedback.
- [ ] **UI-028 - Transform panel**
  - Implement position, scale, rotation, anchor, and related value controls.
  - Acceptance: values are editable, validated, and reflected in selected-layer presentation state.
- [ ] **UI-029 - Keyframe interface**
  - Implement keyframe indicators, selection, navigation, and add/remove affordances.
  - Acceptance: keyframe UI is synchronized with the selected property and timeline time.
- [ ] **UI-030 - Easing and Graph Editor**
  - Implement easing presets and a Graph Editor interface.
  - Acceptance: selected keyframe/property context is visible and graph interactions are testable with mock data.
- [ ] **UI-031 - Effects browser**
  - Implement effect categories, search, effect selection, and effect configuration entry points.
  - Acceptance: filtering and selection work; effects are clearly represented as UI state until engine integration.
- [ ] **UI-032 - Audio interface**
  - Implement audio tracks, waveform presentation, volume, and audio-property controls.
  - Acceptance: audio controls work against mock state and display unavailable states clearly.
- [ ] **UI-033 - Text editor**
  - Implement text entry, font selection, alignment, fill, stroke, and typography controls.
  - Acceptance: edits update the selected text layer's mock model.
- [ ] **UI-034 - Shape editor**
  - Implement shape selection, fill, stroke, border, and shadow controls.
  - Acceptance: controls adapt to the selected shape and update mock properties.
- [ ] **UI-035 - Masking interface**
  - Implement mask type selection and mask property controls.
  - Acceptance: mask state and selected-layer context are represented accurately.
- [ ] **UI-036 - Color adjustment interface**
  - Implement color adjustment controls and a consistent adjustment-panel layout.
  - Acceptance: values are editable and represented in mock state without claiming real rendering.

### P0.5 - Supporting workflows

- [ ] **UI-037 - Media browser**
  - Implement media browsing, source selection, thumbnails, and permission states.
  - Acceptance: browsing UI handles empty libraries, denied permissions, and available media.
- [ ] **UI-038 - Import workflow**
  - Implement import selection, progress, cancellation, and failure presentation.
  - Acceptance: all states are reachable through the media-service contract.
- [ ] **UI-039 - Export configuration**
  - Implement format, resolution, frame rate, and quality controls.
  - Acceptance: invalid or unsupported combinations are prevented or explained.
- [ ] **UI-040 - Export progress**
  - Implement progress, cancellation, completion, and failure states.
  - Acceptance: progress UI is driven by an export-service interface, not hardcoded screen timers.
- [ ] **UI-041 - Project actions**
  - Implement rename, duplicate, delete, and project-management menus.
  - Acceptance: destructive actions require confirmation and update project-list state.
- [ ] **UI-042 - Dialogs, sheets, and popovers**
  - Standardize presentation, dismissal, focus, and accessibility behavior.
  - Acceptance: presentation is consistent and does not lose underlying feature state.
- [ ] **UI-043 - Onboarding**
  - Introduce the app and essential first-use workflows.
  - Acceptance: onboarding can be completed, skipped where appropriate, and is not repeatedly shown after completion.
- [ ] **UI-044 - Help and tutorials**
  - Provide discoverable help entry points and tutorial surfaces.
  - Acceptance: help is accessible from relevant screens and has useful initial content.

### P0.6 - Quality and verification

- [ ] **UI-045 - Visual regression baselines**
  - Capture and maintain screenshot baselines for primary screens and states.
  - Acceptance: automated comparisons cover Home, Projects, project creation, editor, and export in both appearances.
- [ ] **UI-046 - iPhone verification**
  - Verify supported iPhone dimensions, safe areas, orientation behavior, and interaction sizes.
  - Acceptance: no blocking clipping, overlap, or inaccessible controls.
- [ ] **UI-047 - iPad verification**
  - Verify iPad size classes, split layouts, orientation, and available workspace space.
  - Acceptance: layouts use tablet space intentionally and remain usable.
- [ ] **UI-048 - Interaction tests**
  - Add tests for navigation, project creation, project actions, layer selection, panel navigation, and export states.
  - Acceptance: critical user flows pass in automated tests.
- [ ] **UI-049 - Accessibility**
  - Add accessibility labels, identifiers, sufficient contrast, Dynamic Type support, and reduced-motion handling.
  - Acceptance: primary workflows are usable with VoiceOver and larger text.
- [ ] **UI-050 - Gesture conflict verification**
  - Verify timeline pan, pinch, scrub, track selection, scrolling, and panel gestures.
  - Acceptance: gesture ownership is predictable and regression-tested.
- [ ] **UI-051 - Design consistency audit**
  - Review every P0 screen for spacing, typography, iconography, control behavior, and theme consistency.
  - Acceptance: no unfinished primary screen or major visual inconsistency remains.

## P0 completion gate

P0 is complete only when all of the following are true:

- [ ] All primary screens and required supporting workflows are implemented.
- [ ] Home, Projects, Create, Settings, and Editor navigation work.
- [ ] Editor workspace is interactive with representative project and timeline data.
- [ ] Timeline gestures, layer selection, contextual tools, and panel transitions work.
- [ ] Dark and light appearances are complete across all primary screens.
- [ ] iPhone and iPad layouts pass the supported-device verification matrix.
- [ ] Accessibility and interaction tests pass.
- [ ] Visual regression baselines exist for primary screens and themes.
- [ ] Feature modules respect the documented dependency boundaries.
- [ ] Mock services implement the same protocols intended for production services.
- [ ] Project, media, timeline, preview, and export integration contracts are documented.
- [ ] No primary workflow depends on a dead button or an unimplemented placeholder.

## First design milestone: Home screen

Home is the first screen to design and implement. Do not start the full editor UI before the Home design direction is approved.

Home design requirements:
- Minimal, professional visual language with original Flow branding.
- Dark and light variants designed intentionally.
- Responsive iPhone and iPad compositions.
- Clear primary action to create a project.
- Recent projects with aspect-ratio-aware thumbnails and useful project metadata.
- Direct access to the complete Projects library.
- Compact, consistent navigation to the app's main areas.
- Populated, empty, and loading/error states.
- Clear accessibility labels and appropriate hit targets.

Home design deliverables:
1. Screen layout and hierarchy specification.
2. Dark-mode and light-mode designs.
3. iPhone and iPad layout variants.
4. Reusable component inventory.
5. Interaction/state specification.
6. Approved screenshot references for implementation and visual regression.

## Working rules

- Inspect the existing repository and preserve all existing user work before changing files.
- Keep this task file current as implementation proceeds.
- Record evidence for completed tasks: relevant files, tests, screenshots, or build results.
- Do not mark work complete without checking its acceptance criteria.
- Implement and review one screen at a time, beginning with Home.
- Do not start production rendering or media-engine implementation until the UI contracts and P0 design direction are established.
- Do not create extra branches or pull requests unless explicitly requested.


## UI refinement batch (2026-12-24)

Implementation evidence is tracked separately from final verification. The Home banner remains blocked until the intended image asset is supplied or a new Flow-branded banner is approved.

- [x] Update the semantic palette to match the Flow icon's coral-pink central mark and deep violet-black surfaces.
- [x] Change the Home workspace heading to uppercase and refresh recent-project cards.
- [x] Replace ticking recent-project timestamps with "Just now", minute-relative labels and calendar dates.
- [x] Keep After Effects project import visible but disabled until conversion is supported.
- [x] Rename and redesign the composition creation sheet as "New Composition".
- [x] Replace persistent aspect-ratio buttons with a compact animated preview and Change menu.
- [x] Move custom background selection behind a plus button after the default swatches.
- [x] Move patch-note content into bundled JSON so releases can be updated without changing Swift code.
- [x] Correct the timeline maximum-height calculation to avoid subtracting the editor header twice.
- [ ] Add the 2400 × 1200 Home welcome banner asset and tune its compact display size.
- [ ] Reorganize Settings into fewer, clearly nested groups and review the information hierarchy.
- [ ] Run the full CI build and test workflow; inspect iPhone and iPad screenshots for layout regressions.


## Settings and app customization refinement (2026-12-24)

- [x] Add the Home banner image display code.
- [x] Document the exact banner image path and required filename.
- [x] Convert Settings categories into collapsible groups with clear Create, Customize, Edit, Export, Playback, Manage, System and About labels.
- [x] Add installed font-family selection and global inherited font sizing.
- [x] Add compact/comfortable shared spacing density.
- [x] Add Flow Pink, Violet, Blue, Orange and Mint accent presets plus a custom accent picker.
- [x] Add app-wide reduced-motion behavior and configurable task-feedback haptics.
- [ ] Migrate remaining explicitly styled SwiftUI text to shared typography tokens so custom fonts apply consistently to every screen.
- [ ] Verify font availability, contrast for custom accent colours, and layout at both compact and large text sizes on iPhone and iPad.
- [ ] Run the full CI test workflow and fix any compile or validation failures.
- [ ] Add the 2400 × 1200 `WelcomeBanner.png` image and its imageset manifest at the documented path.

## Memory profiles and developer diagnostics (2026-12-24)

- [x] Add Dynamic, Conservative, Balanced, Performance and Maximum memory cache profiles to the memory budget policy.
- [x] Persist the selected profile and apply its budgets through the existing memory-pressure participant system.
- [x] Add a Developer Options sheet opened by ten taps on the FLOW brand header.
- [x] Add live process RAM, session peak RAM, system-available memory, preview/decoded/Metal cache usage, disk cache size, memory-pressure state, memory-warning count and export peak RAM.
- [x] Add developer cache-clearing actions for preview memory and all registered disposable caches.
- [ ] Instrument raster cache resident bytes independently from Metal texture-pool bytes.
- [ ] Track active pixel-buffer count and dimensions across preview pools and decoded-frame caches.
- [ ] Track cache eviction counts from NSCache and explicit LRU trims.
- [ ] Add tests for profile selection, Dynamic tier selection, budget propagation and diagnostics accounting.
- [ ] Run iOS simulator build and test suite; verify the ten-tap gesture and cache purge behavior on device.
