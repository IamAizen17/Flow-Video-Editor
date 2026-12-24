# Alight Motion reference map for the FLOW editor

**Scope:** Editor-only research and implementation mapping. This document excludes Blurrr research and does not change Flow's rendering or project engines.

**Primary research sources**
- `docs/ALIGHT-MOTION-PARITY-RESEARCH.md`
- `docs/References/README.md` and the images under `docs/References/`
- `docs/UI-ENGINE-COVERAGE.md`
- The Alight Motion research files in `IamAizen17/Motive-Video-Editor` branch `rebranding`, especially `docs/research/ALIGHT_MOTION.md` and `docs/research/ALIGHT_MOTION_UI_ATLAS.md`.

## Source inventory

| Responsibility | Flow implementation | Ownership |
|---|---|---|
| Editor navigation and workspace composition | `EditorWorkspaceView` | SwiftUI presentation state and screen composition |
| Responsive workspace geometry | `EditorWorkspaceLayoutMetrics`, `TimelineResizableWorkspace` | Available-height budget, resize bounds and dock reservation |
| Composition preview | `EditorPreviewCanvas`, `EditorPreviewCanvasMetrics`, `CompositionPreviewFrameStore` | Preview presentation, display mode and frame freshness |
| Playback clock | `CompositionPlaybackDriver`, `CompositionPlaybackClock` | Authoritative composition frame/time |
| Timeline viewport | `TimelineViewportModel`, `TimelineViewportTransform`, `TimelineCoordinateSpace` | Shared frame/time/pixel mapping |
| Timeline interactions | `TimelinePanel`, `TimelineInteractionController` | Gesture ownership and transactional viewport/clip edits |
| Track presentation | `TimelineTrackListView`, `TimelineClipLaneItemView`, `TimelineKeyframeLaneView` | Lazy row rendering and track-specific controls |
| Project mutations and history | `TimelineWorkspaceCommandService`, `TimelineProjectHistory` | Semantic edits, undo/redo and project snapshots |
| Persistence | `ProjectStore`, `ProjectRepository` | Autosave, atomic writes, recovery and project packages |
| Composition rendering | `TimelineFrameCompositor`, `RenderRequestCoordinator` | Frame scheduling, compositing and stale-request rejection |

## Reference-to-Flow implementation map

| Alight Motion workflow/reference | Flow surface | Current implementation and acceptance |
|---|---|---|
| Main editor workspace | `EditorWorkspaceView` | Header, composition preview, transport, timeline and bottom dock are separate layout regions. The dock reserves its measured height instead of covering track rows. |
| Composition preview | `EditorPreviewCanvas` | Aspect-preserving Fit, aspect-fill Fill and pixel-to-display-point 100% modes. Zoom and pan are presentation state, separate from layer transforms. Verify actual clipping and gesture feel on device. |
| Preview navigation | Preview Navigation toggle and canvas gestures | Available only with no layer selected. Pan is bounded to canvas overflow; pinch zoom is bounded. Exact current Alight Motion finger-count and gesture thresholds still require a versioned device capture. |
| Undo/Redo and transport | `EditorWorkspaceView.transport` | Icon-first unboxed Undo/Redo and frame stepping, circular Play/Pause, marker and composition-view actions. History availability comes from the active project's history. |
| Timeline ruler and playhead | `TimelinePanel`, `TimelineViewportModel` | Frame-aware tick density, major/minor ticks, color-coded markers and shared coordinate transform. Playback starts centered follow; manual pan/zoom suspends follow. |
| Layer/clip lanes | `TimelinePanel`, `TimelineTrackListView` | Frame-positioned clips, layer rows, keyframes, trim handles and lazy vertical track presentation. |
| Move & Transform | `LayerTransformPanel`, `TimelineGraphEngine` | Model-backed transform properties and keyframes. Verify exact reference panel ordering and gesture details. |
| Graph Editor | `TimelineGraphEditorPanel`, `TimelineGraphEngine` | Value, Speed and Easing modes with editable keyframes and Bezier handles. |
| Effects | `EffectPanelComponents`, `EffectPackageService`, compositor | Existing built-in and package effects are functional, but remain separate stack sections; do not imply arbitrary cross-stack ordering. |
| Shapes and text | `ShapeSettingsPanel`, `TextLayerSettingsPanel`, compositor | Model-backed supported shapes and text styling. Unsupported shape variants remain disabled. |
| Groups and parenting | `TimelineLayerHierarchy`, timeline command services | Groups, parent links and Null control layers are supported; camera rendering remains unsupported. |
| Masks and compositing | compositor matte path and layer appearance | Selected precompose matte workflows exist. General editable layer-mask authoring is not implemented. |
| Project settings and export | `ProjectSettingsPanel`, `CompositionExportService` | Supported canvas/frame-rate settings and H.264 MP4 export. Unsupported formats remain absent or disabled. |

## Evidence status

**Documented or implemented and source-audited**
- Shared timeline timebase and coordinate transform.
- Centered playback-follow with manual navigation suspension.
- Aspect-correct preview display and independent preview zoom state.
- Semantic timeline commands, project snapshot history and autosave services.
- Existing render, media, audio and export boundaries.

**Requires current Alight Motion iOS capture before claiming 1:1 parity**
- Exact toolbar icons, pixel spacing, row heights, typography and hit-target geometry.
- Exact current panel ordering, action-menu ordering, transition animation and durations.
- Exact Preview Navigation touch count, pinch/pan arbitration and reset behavior on the current app version.
- Compact/expanded/full timeline behavior and every layer-type-specific panel.
- Current iPhone and iPad landscape/portrait variants.

**Known engine/UI limitations that must remain honest**
- General mask authoring, camera rendering, full 3D editing, transitions, motion blur execution, layered PSD/AEP conversion and several reference shape variants are not complete. The authoritative list is `docs/UI-ENGINE-COVERAGE.md`.
- Built-in and package effects do not yet share one interleaved ordered stack.
- Physical-device playback, memory, export and gesture performance are not established by simulator tests alone.

## P0 visual acceptance capture set

Capture Flow on a compact iPhone, a large iPhone and iPad portrait/landscape. For each, record:
1. Empty composition.
2. One image/video layer and multiple mixed layers.
3. Selected layer and multi-selection.
4. Playback with the fixed-centre playhead.
5. Preview Fit, Fill, 100%, pinch zoom and Preview Navigation.
6. Open/close inspector while preserving timeline viewport and selected layer.
7. Compact, expanded and full-screen timeline modes.

Store uncropped screenshots and interaction recordings with device model, iOS version, app version, orientation, display zoom and text-size settings. Compare against the current Alight Motion iOS reference capture, not only against static reference images.
