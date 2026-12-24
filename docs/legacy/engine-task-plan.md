> **Historical document:** This archived plan predates the current FLOW platform decision. Its iOS 16 compatibility requirements are obsolete; the active minimum deployment target is iOS/iPadOS 17.0.

# Flow UI Improvement Plan

> Updated: 2026-12-23  
> Target branch: `rebranding`  
> Scope: application UI, interaction design, responsive layouts, accessibility, and visual/interaction regression coverage.  
> Active priority: build and qualify the complete user interface before resuming engine development.  
> Product direction: reproduce the approved Flow mobile editing experience using the reference material in `docs/References/` and the interaction requirements in `docs/ALIGHT-MOTION-PARITY-RESEARCH.md`.

## Mission and scope boundary

This is the active implementation plan. The previous combined UI, timeline, persistence, audio, rendering, and engine backlog has been preserved at [docs/legacy/TASK.md](docs/legacy/TASK.md).

For this phase, prioritize a coherent, polished, production-quality iPhone and iPad UI. Work from the outside inward: app navigation and project flows first, then the editor shell, timeline presentation and interaction layer, contextual panels, and visual consistency.

**Do not start new engine features or engine refactors during this UI phase.** Use existing models, services, and engine APIs where they already support the UI. If a control depends on missing engine capability, do not fake it or add a placeholder implementation: document it in `docs/UI-ENGINE-COVERAGE.md`, expose an honest unavailable state, and leave the engine work in the legacy backlog. Existing engine behavior must not be broken by UI work.

## Non-negotiable UI requirements

- [ ] Treat `docs/References/` as the visual source of truth. Inspect the actual supplied images before implementing each screen.
- [ ] Follow `docs/design.md` for Flow's technical, compact, near-black/charcoal and electric-blue visual language.
- [ ] Follow `docs/ALIGHT-MOTION-PARITY-RESEARCH.md` for Alight Motion information architecture, observable editor workflows, control hierarchy, and interaction semantics.
- [ ] Do not invent a new editor layout, oversized cards, decorative banners, floating controls, desktop-style permanent inspectors, or unrelated navigation patterns.
- [ ] Preserve the reference's hierarchy, relative geometry, spacing, density, typography, icon placement, panel order, and visible state changes. Adapt dimensions proportionally to device size rather than copying screenshot pixels.
- [ ] Build native SwiftUI components that are reusable and specific to the product. Avoid generic system controls where they materially differ from the reference.
- [ ] Every visible enabled control must perform a real UI action backed by an existing model/service/API. Disabled controls must explain why they are unavailable.
- [ ] Preserve editor state when opening, closing, and switching contextual panels. Do not reset the playhead, selection, timeline viewport, zoom, or scroll position unnecessarily.
- [ ] Support iPhone and iPad, portrait and landscape, safe areas, keyboard presentation, and iPad multitasking.
- [ ] Keep iOS 16 compatibility. Guard newer system APIs and provide compatible fallbacks.
- [ ] Maintain VoiceOver labels, Dynamic Type where practical, sufficient contrast, and usable touch targets.
- [ ] Do not change project serialization, media processing, rendering, audio DSP, effect execution, or export engines as part of this phase.
- [ ] Keep all work on `rebranding` and the existing PR. Do not create branches or PRs.

## P0 — UI audit, reference capture, and design foundation

- [ ] Audit every current user-facing screen and navigation transition against the reference inventory.
- [ ] Record current implementation screenshots for iPhone portrait, iPhone landscape, iPad portrait, and iPad landscape.
- [ ] Build a screen-to-reference matrix covering the app shell, Home, Projects, New Project, editor workspace, timeline, every contextual panel, Graph Editor, project settings, import, and export.
- [ ] For each mismatch, record reference image, current SwiftUI file, required geometry/order/state, and acceptance evidence.
- [ ] Identify duplicated styles, inconsistent spacing, typography, colors, icon sizing, corner radii, and control heights.
- [ ] Consolidate reusable UI primitives in the existing DesignSystem without changing model or engine behavior.
- [ ] Define consistent tokens for spacing, typography, icon sizes, hit areas, separators, surfaces, selection, disabled, pressed, warning, and error states.
- [ ] Verify dark/light or custom theme behavior without reducing contrast or breaking reference geometry.
- [ ] Establish a screenshot naming convention and deterministic fixture projects for repeatable visual comparisons.

**Acceptance:** every in-scope screen has a documented reference, current screenshot, mismatch list, and clear implementation target. Shared components render consistently across all supported device classes.

## P1 — App shell, Home, Projects, and navigation

### Application shell
- [ ] Match the approved application navigation structure and selected/unselected states.
- [ ] Correct navigation dock geometry, iconography, labels, spacing, safe-area behavior, and keyboard behavior.
- [ ] Ensure navigation changes do not discard transient state unexpectedly.
- [ ] Match app header placement and remove elements that compete with the actual reference hierarchy.
- [ ] Standardize transitions and interactive feedback between sections.

### Home
- [ ] Match the Home reference's information hierarchy and density.
- [ ] Refine recent-project cards/list rows, thumbnail aspect ratios, metadata alignment, and overflow actions.
- [ ] Make empty, populated, loading, and error states visually consistent.
- [ ] Keep New Project and Projects entry points immediately discoverable without oversized promotional UI.
- [ ] Adapt recent projects to compact iPhone and denser iPad layouts.

### Projects library
- [ ] Match project grid/list density, thumbnail proportions, labels, metadata, selection affordances, and spacing.
- [ ] Refine search, sorting, filtering, favorites, pinned, and tags controls into one coherent compact toolbar.
- [ ] Match project context menus and multi-selection action presentation.
- [ ] Polish rename, duplicate, import, export, delete, and confirmation flows.
- [ ] Ensure empty search results and empty library states offer clear next actions.
- [ ] Preserve project selection and scroll position when returning from an editor where appropriate.

### New Project
- [ ] Match the supplied project setup reference: presentation style, dimensions, control order, spacing, preview, and action placement.
- [ ] Make aspect ratio, resolution, frame rate, background, and project naming controls compact and legible.
- [ ] Validate custom values inline and show errors at the relevant control.
- [ ] Keep Create and Cancel behavior clear and reachable above the home indicator.
- [ ] Ensure the setup sheet behaves correctly on small iPhones, landscape, and iPad.

**Acceptance:** Home, Projects, navigation, and New Project feel like one cohesive application. No clipped controls, accidental scrolling, inconsistent card sizing, or inaccessible actions.

## P2 — Main editor workspace and visual hierarchy

- [ ] Rebuild the editor chrome against `Editor-Workspace-Timeline-Preview.png` and `NewProject-EmptyComposition-Workspace.jpeg`.
- [ ] Match top bar placement and hierarchy for back, composition/project identity, settings, overflow, undo/redo, and export.
- [ ] Match preview-to-timeline allocation and preserve composition aspect ratio.
- [ ] Match preview background, selection bounds, transform overlays, empty state, and fullscreen entry/exit affordances.
- [ ] Match transport layout, time/frame readout, play/pause, frame stepping, markers, and playback state.
- [ ] Match the timeline header, ruler, layer labels, track controls, clips, waveforms, keyframe indicators, and playhead emphasis.
- [ ] Rebuild the bottom tool dock to match reference ordering, icon artwork, label treatment, spacing, selection state, and scrolling behavior.
- [ ] Match the reference's two-row or layer-specific tool arrangement where applicable; do not flatten distinct tool groups into a generic horizontal strip.
- [ ] Make contextual tool visibility depend on selection and editor state.
- [ ] Match compact, expanded, and immersive timeline states without moving or hiding essential controls unexpectedly.
- [ ] Preserve preview, timeline, and selection state while panels open and close.
- [ ] Eliminate layout jumps caused by sheets, keyboard, safe areas, and device rotation.

**Acceptance:** the empty and populated editor workspaces match the supplied references in hierarchy, proportion, density, and interaction behavior on iPhone and iPad.

## P3 — Timeline presentation and touch interaction

This phase is UI and interaction integration only. Reuse the existing timeline model and operations; do not add new engine/domain capabilities.

- [ ] Match timeline ruler scale, tick density, labels, row heights, track gutters, layer header width, clip styling, and selected states.
- [ ] Keep the playhead visually centered in the standard centered-follow mode while timeline content moves beneath it.
- [ ] Separate horizontal viewport pan, ruler scrub, clip move, edge trim, track reorder, range selection, and keyframe movement into unambiguous gestures.
- [ ] Make pinch zoom anchor to the time beneath the fingers.
- [ ] Ensure vertical scrolling does not trigger horizontal timeline navigation and vice versa.
- [ ] Improve clip and trim affordance visibility and practical touch target sizes without changing the underlying edit semantics.
- [ ] Show clear selection, drag preview, snap guide, insertion target, locked, hidden, solo, muted, and disabled states using existing state.
- [ ] Match layer hierarchy indentation, expand/collapse affordances, group rows, and visual/audio track separation.
- [ ] Match keyframe lane density, glyphs, selected states, and contextual controls.
- [ ] Keep graph and timeline viewport presentation synchronized using existing viewport state where supported.
- [ ] Keep the selected layer and surrounding timeline context visible when presenting a property panel.
- [ ] Verify gestures remain cancellable and do not leave visual state stuck after interruption or cancellation.
- [ ] Add haptic feedback only where supported and consistent with the reference interaction.

**Acceptance:** timeline navigation and editing affordances are predictable, visually legible, and independently testable. No gesture accidentally scrubs, moves, trims, or reorders the wrong object.

## P4 — Contextual panels, pickers, and editing controls

Implement the presentation and navigation of panels first. Bind controls to existing model/service APIs only.

### Layer and property panels
- [ ] Match Move & Transform using the annotated reference. Keep keyframe and Graph Editor actions in the left utility rail and move remaining options/settings into the reference's right-side control area.
- [ ] Match Color & Fill.
- [ ] Match Border & Shadow.
- [ ] Match Blending & Opacity.
- [ ] Match Effects browser, effect stack, ordering, enable/disable, and parameter presentation.
- [ ] Match Text settings and typography controls.
- [ ] Match Shape settings and shape-specific controls.
- [ ] Match Audio settings and waveform/automation presentation.
- [ ] Match Speed and Time Remapping panels.
- [ ] Match media information and layer action panels.
- [ ] Match panel title bars, back/close behavior, tab order, scroll behavior, control grouping, numeric input, reset, and keyframe affordances.
- [ ] Preserve panel navigation history and the underlying editor state.
- [ ] Use consistent control rows, sliders, color pickers, toggles, segmented controls, and numeric entry fields.

### Pickers and menus
- [ ] Match Shape Picker catalog, grid geometry, categories, iconography, and insertion feedback.
- [ ] Match Elements picker layout and category navigation.
- [ ] Match Vector Drawing tool picker and supported tool states.
- [ ] Match Add menu hierarchy, ordering, grouping, and transition into each picker.
- [ ] Match layer overflow/context menu ordering and compact presentation.
- [ ] Match Copy/Paste popup and contextual action placement.
- [ ] Ensure unavailable tools are clearly disabled and never pretend to execute.

### Graph Editor
- [ ] Match Value Graph and Speed Graph as separate modes with correct labels and axes.
- [ ] Match easing curve editor as a distinct normalized interpolation view.
- [ ] Match graph toolbar, curve controls, preset rail, keyframe handles, selection, and panel transitions.
- [ ] Match curve presets and advanced easing presentation where existing data supports them.
- [ ] Keep graph selection and visible context stable when navigating between timeline and property controls.

**Acceptance:** each panel and picker matches its reference, can be entered/exited without losing editor context, and all enabled controls map to existing operations.

## P5 — Project settings, import, export, and secondary surfaces

- [ ] Match Project Settings tabs, navigation, format preview, aspect ratio, resolution, frame rate, duration, background, and available render preferences.
- [ ] Match media import source selection, Files/Photos pickers, progress, duplicate handling, and failure feedback.
- [ ] Match Flow project package import/export dialogs and project-format messaging.
- [ ] Match After Effects project import availability and unsupported-feature messaging.
- [ ] Match export format picker and video encoding settings against the supplied references.
- [ ] Match export progress, completion, cancellation, failure, retry, and share presentation using existing export service state.
- [ ] Match Settings navigation, section hierarchy, preference controls, language/theme presentation, and support/help surfaces.
- [ ] Match AI feature page presentation while clearly marking unavailable features; do not build AI engines in this phase.
- [ ] Verify all sheets, popovers, menus, alerts, and dialogs have consistent geometry and dismissal behavior.

**Acceptance:** all secondary flows use the same design system and behave correctly on compact and expanded devices without introducing engine work.

## P6 — Responsive behavior, accessibility, and polish

- [ ] Validate iPhone 11-class compact viewport, newer iPhones, and iPad sizes.
- [ ] Validate portrait, landscape, split view, safe-area changes, and keyboard-visible layouts.
- [ ] Remove clipping, text truncation, overlapping controls, accidental nested scrolling, and layout instability.
- [ ] Ensure important touch targets are at least 44 pt where practical.
- [ ] Add VoiceOver labels, values, hints, and logical focus order to custom controls.
- [ ] Verify Dynamic Type and increased contrast do not hide essential controls.
- [ ] Verify color is not the only indicator of selection, disabled, warning, or error state.
- [ ] Standardize loading, empty, disabled, success, warning, and error states.
- [ ] Add subtle, consistent animations for panel transitions, selection, and tool state without compromising responsiveness.
- [ ] Verify reduce-motion behavior and avoid perpetual decorative animations.
- [ ] Check scroll performance and avoid unnecessary view identity resets or expensive work in SwiftUI body evaluation.

**Acceptance:** no known layout breakage across supported device classes, orientations, accessibility settings, or keyboard states.

## P7 — UI regression verification and phase exit

- [ ] Add deterministic UI fixtures for empty project, single video, image, text, shape, multiple layers, audio, nested group, selected layer, and populated timeline.
- [ ] Add screenshot tests or repeatable simulator capture scripts for the major reference screens.
- [ ] Compare Flow and reference screenshots at matching device resolution and state.
- [ ] Record visual differences and fix geometry, alignment, typography, icon, spacing, and clipping mismatches.
- [ ] Add UI interaction tests for navigation, project setup, project selection, panel open/close, tool selection, timeline gestures, and dialogs.
- [ ] Run existing model/unit tests to detect UI regressions, but do not expand engine scope.
- [ ] Run the full iOS Simulator build and test workflow.
- [ ] Run the unsigned IPA archive/package workflow after UI phase completion.
- [ ] Confirm the generated IPA artifact exists and can be downloaded before reporting success.
- [ ] Perform physical-device visual review on iPhone and iPad when hardware is available.
- [ ] Update this file with completed evidence, screenshots, and any remaining known UI deviations.

**UI phase exit criteria:** P0–P7 are complete or explicitly documented with evidence-backed exceptions. The app shell, project flows, editor workspace, timeline presentation, contextual panels, and secondary surfaces have passed simulator visual and interaction regression checks. Engine feature work resumes only after this gate is accepted.

## Implementation map

Primary SwiftUI areas to inspect and improve:

- `FlowEditor/App/AppRootView.swift`
- `FlowEditor/Features/Home/HomeView.swift`
- `FlowEditor/Features/Projects/ProjectsView.swift`
- `FlowEditor/Features/Projects/NewProjectPanel.swift`
- `FlowEditor/Features/Editor/EditorWorkspaceView.swift`
- `FlowEditor/Features/Editor/EditorPreviewCanvas.swift`
- `FlowEditor/Features/Editor/TimelinePanel.swift`
- `FlowEditor/Features/Editor/TimelineTrackListViews.swift`
- `FlowEditor/Features/Editor/TimelineClipLaneItemView.swift`
- `FlowEditor/Features/Editor/TimelineKeyframeLaneView.swift`
- `FlowEditor/Features/Editor/EditorToolDock.swift`
- `FlowEditor/Features/Editor/EditorAdvancedPanels.swift`
- `FlowEditor/Features/Editor/LayerTransformPanel.swift`
- `FlowEditor/Features/Editor/LayerAppearancePanel.swift`
- `FlowEditor/Features/Editor/ShapePickerPanel.swift`
- `FlowEditor/Features/Editor/VectorDrawingPanel.swift`
- `FlowEditor/Features/Editor/TimelineGraphEditorPanel.swift`
- `FlowEditor/Features/Settings/SettingsView.swift`
- `FlowEditor/Core/DesignSystem/`

This list is an entry point, not permission to rewrite large files indiscriminately. Inspect ownership and dependencies before changing a view; extract focused subviews when that reduces complexity and preserves behavior.

## Working rules

- Read `AGENTS.md` before implementation.
- Inspect the target view, its state owner, relevant model/service APIs, and reference image before editing.
- Keep view code focused; avoid adding more responsibilities to `EditorWorkspaceView.swift`.
- Prefer small, reusable SwiftUI components with explicit inputs and bindings.
- Keep UI state in the appropriate feature/state owner; avoid new global mutable state.
- Preserve project file compatibility, editing semantics, and existing engine behavior.
- Do not fabricate screenshots, visual comparisons, test results, or device validation.
- Update checkboxes only when implementation and verification evidence exist.
- Record blocked work with the exact missing dependency and do not silently substitute a visual mock.
- Keep the task list ordered by user-visible value and dependencies.
