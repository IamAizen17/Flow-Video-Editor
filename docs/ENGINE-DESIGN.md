# Flow Editor Design

Flow is a mobile-first video and motion-graphics editor with a touch-optimized workflow and a professional compositing toolset.

## Design direction

- Interaction inspiration: Alight Motion's mobile editing workflow and contextual layer controls.
- Capability inspiration: desktop compositing and animation applications, including After Effects.
- Visual identity: original Flow styling, AMOLED dark surfaces, restrained emerald accents, and precision blue interaction indicators where useful.
- Primary design goal: expose advanced controls without turning the mobile editor into a crowded desktop interface.

## Approved interaction decisions

1. A bottom contextual dock is the primary editing navigation.
2. Tapping a timeline layer opens a contextual bottom sheet, based on the user's first supplied reference.
3. Transform offers both compact inline controls and a dedicated workspace.
4. The timeline supports compact, expanded, and full-screen modes.
5. Property sliders use a ruler/tick-mark design with a fixed center indicator, based on the user's second supplied reference.
6. Transform includes a continuous position trackpad, linked/independent scale, rotation, and anchor-point controls.

## Detailed specification

The full UI specification, interaction states, panel inventory, and acceptance criteria are maintained in [docs/design.md](docs/design.md).

## Recent UI refinements

- The home dock uses a five-slot layout with a centered create action and equal navigation targets.
- Media import is routed through a Photos / Files source menu. Replacing media asks for the same source choice; the separate Photos shortcut beside preview quality is removed.
- Composition preview quality is selected from the top-right composition control. Preview settings explain Auto, Full, Half, Quarter and Eighth in terms of preview workload and relative resolution.
- Composition zoom supports 25%, 50%, 75%, 100% and 200%, pinch adjustment, double-tap reset and a project-level lock in Preview settings.
- The camera menu is reserved for Main Camera and a future 3D Camera. The 3D entry remains unavailable until camera/render support is implemented.
- Custom width and height inputs are shown only for the Custom aspect preset.
- Preview parameter controls use a custom ruler/tick interaction instead of the default system slider.
- Appearance presets include Flow Default, White Theme, OLED-oriented Dark Theme, Eye Protection and Custom interface colours.
- The timeline uses persisted frame-based clips and markers. Ruler ticks, marker guides and every clip lane share one frame-to-pixel transform, so all tracks move together under a fixed playhead. Marker controls toggle one marker per composition frame and show a lit state when the playhead is on a marker. Each marker stores its frame index; timecode and horizontal position are derived from frame rate and timeline scale.
- Timeline clips have independent composition start frames, source in-frames, duration frames, track indices and playback rates. A layer can contain multiple segments. Frame-based move, trim, split and snapping primitives are in the engine. Imported video/audio clip durations are inspected asynchronously. Interactive clip gestures, image hold-duration controls, multi-track composition playback, decoded-frame cache prefetch and memory-pressure handling remain in progress.

## Selected-layer workflow

- Selecting a timeline layer replaces the composition dock with a compact three-row action panel.
- Row 1: Speed for video/audio, Cut From Left, Split From Center, Cut From Right, and Volume for video/audio.
- Row 2: Border & Shadow, Blending & Opacity, and Edit Shape.
- Row 3: Move & Transform, Presets, and Effects.
- The selected-layer header contains Back to Composition, a renameable layer title, Convert to 3D, Parenting, Delete, and an overflow menu.
- The overflow menu includes Motion Blur, Lock, Hide, Solo, keyframe-track visibility, Duplicate, Copy/Paste Layer, Copy/Paste Style, Bring Forward/Downward, colour Label, Precompose, Replace Media, Media Information, Extract Audio, Pull Layer to Playhead, and Layer Settings.
- Layer copy/paste duplicates the layer reference while sharing its project-owned media file. Deleting one duplicate must not remove a media file still referenced by another layer.
- Per-layer label colours are stored in the project manifest and tint each layer's timeline clip. Keyframe-track display is currently a visual placeholder until the keyframe engine exists.
- Precompose follows the After Effects model: selected layers become children of a new nested composition, and the parent composition receives one precomp layer in their place. Opening the precomp exposes the original child layers.
- Clip move/trim/split primitives exist in the engine model but are not yet exposed as timeline gestures. Speed/volume processing, true solo compositing, persistent layer switches, parenting, 3D conversion, keyframes, precomposition and audio extraction remain engine work. Markers are stored in the project manifest and toggle at the current composition frame. Their timecode and timeline position are derived rather than stored as pixel coordinates.

## Design status

These are product and UI requirements, not claims about implemented application functionality. Each interaction must be validated against the actual app architecture and target devices before release.


## Selected-layer and preview interaction
The selected-layer tool palette is presented as a floating material panel over the editor instead of participating in the main vertical layout. Selecting a single layer filters the timeline to that layer. Multi-selection mode temporarily restores all layers for selection; when selection is complete, the timeline narrows to the selected set.

The multi-selection header uses icon-only commands for precompose, precompose with matte, precompose while excluding the top layer, parenting, deletion, and overflow actions. The bottom panel contains a translucent selection summary and a separate action surface for pull-to-playhead, spacing-preserving pull, and edge/center alignment.

Full-screen preview is a dedicated dark presentation with composition metadata, preview-quality selection, transport controls, a prominent play/pause button, and a time scrubber. A downward swipe dismisses it. Timeline expansion is spring-animated and capped at a partial workspace height.

## Matte behavior
After Effects track mattes use the matte layer's alpha or luminance channel to control the transparency of the fill layer. A matte normally applies to the layer directly beneath it; to apply one matte to a group, precompose the target layers and apply the matte to the resulting precomp. Therefore:
- **Precompose with Mask**: precompose the selected fill layers, keep the topmost selected layer outside the new composition, and link it as the precomp's matte.
- **Precompose excluding top layer**: precompose the selected layers below the topmost one, leaving the topmost layer outside as an ordinary, unlinked layer.


## Engine architecture update

Apple GPU rendering uses Metal, not OpenGL ES. OpenGL ES was deprecated on iOS 12; the renderer uses a Metal-backed Core Image context for the first effect pipeline. The first effect is a zoom-style radial blur. CPU diagnostics use the same effect renderer with Core Image's software context, so CPU and GPU measurements exercise the same input and effect path.

The composition compositor now resolves media, images, shapes, text, nested precompositions, layer transforms, keyframe evaluation, mattes and per-layer effects. Adjustment layers apply their effect stack to the composite accumulated beneath them. This is an initial composition renderer, not yet a real-time audio/video playback engine.

## Elements and text

The Elements panel exposes Null, Adjustment Layer, Empty Group, Project, Auto Caption and Camera. Project import creates a nested group in the active composition and offers media inclusion. Null, group and camera elements currently provide layer/control structures; full parenting, child-group editing and 3D camera behavior remain incomplete. Auto Caption is reserved for a future Whisper runtime.

Text layers persist font size, colour, bold/italic, alignment, letter spacing, line spacing and shadow settings. The layer settings panel exposes these controls and the composition renderer uses the stored style. Font family selection, rich text runs, glyph animation and advanced text layout remain future work.

## Vector and effect panels

Vector Drawing has its own sheet with direct point drawing, a compact trackpad input and SVG/PSD import entry points. Point-based path creation and basic SVG coordinate import are available. Full SVG command/style/group parsing and layered PSD channel decoding are not yet implemented.

Effects are stored per layer. The first effect is Radial Blur, implemented using Core Image's CIZoomBlur filter through Metal when a Metal device is available. This is a zoom-style radial blur approximation, not a custom multi-pass radial convolution shader. Adjustment layers apply their enabled effect stack to lower composited tracks.

## Project package format

.flowpjf version 1 is a custom encrypted container. It derives a 256-bit key from the export password with PBKDF2-HMAC-SHA256 (200,000 iterations), uses a random salt, and encrypts/authenticates the serialized project and optional media payload with AES-GCM. Import requires the password and authenticates the payload before project storage is changed. Media inclusion is optional; omitting media also removes media-backed layers and clips from the exported copy while leaving the source project untouched.


## Timeline behavior research and implementation

The timeline model follows the composition-centric approach used by After Effects: every composition owns its own timebase, layer stack and time graph. A timeline contains a time ruler/current-time indicator, layer duration bars, markers and property keyframes. Layer order is explicit and independent from clip timing. The app stores timing in integer composition frames rather than floating-point seconds; seconds and timecode are presentation conversions only.

Alight Motion's mobile workflow reinforces the same interaction loop: select a layer, move the playhead, edit Move & Transform properties, add keyframes, and use easing between keyframes. Its motion-blur documentation also makes clear that motion blur depends on temporal changes in position, scale and rotation. The current engine implements transform interpolation and easing, but not the final motion-blur renderer.

The implemented timeline interactions include:
- Dragging the ruler or the main track surface pans the timeline with a consistent hand-following direction.
- Dragging a clip changes its composition start frame and snaps against clip edges and markers.
- Trim In, Trim Out and Split operate at the playhead and preserve source-frame continuity.
- The selected-layer mode filters the timeline to the active layer. Multi-select mode temporarily restores the complete stack.
- Keyframe diamonds are positioned from integer frame values. Transform keyframes store position, scale, rotation and opacity with hold, linear and ease interpolation.
- Pull-to-playhead and edge/center alignment operate on selected layers while preserving split-segment spacing.

## Composition graph and rendering

EditorProject owns a root composition and a collection of nested TimelineComposition values. A precomposition replaces selected parent layers with a single nested-composition layer. Its child layer start frames and clip start frames are rebased to the nested composition's local frame zero. Opening a precomp switches the active timeline; returning to its parent restores the parent composition and corresponding playhead position.

Alpha and luminance mattes are evaluated in composition space. The matte source is transformed into a full-canvas mask before it is applied to the precomposition layer. The top matte layer is retained as the matte source rather than being drawn a second time. Excluding the top layer leaves it as an ordinary parent-composition layer and does not create a matte relationship.

Null and group layers can parent child layers. Parent transforms are evaluated at the same composition frame and inherited by children. Parenting rejects cycles. Adjustment layers process the composite already accumulated beneath them; regular layer effects are applied to the layer before it is composited. The initial effect renderer uses Core Image with a Metal-backed context when available and a software context as fallback.

The current compositor is a frame-based preview renderer. It resolves source frames with AVAssetImageGenerator, renders layer canvases, applies mattes and effects, and composites layers in track order. It is not yet a real-time multi-track AVPlayer composition or a production export pipeline. Audio mixing, precise audio/video clock synchronization, motion blur, full camera projection, and advanced effects remain open.

## Preview cache policy

The Cache Frames When Idle setting controls ahead-of-playhead rendering. When enabled, the renderer waits for a short idle interval, then prepares a bounded frame window for the active composition and its nested compositions. During playback it keeps a smaller rolling window. Decoded source frames are reused across composition frames. Disk and memory caches are keyed by project, composition revision and frame so stale precomp renders cannot be mistaken for current output.

Older frames outside the retained window are removed from the disk cache and memory cache. Changing a composition increments its revision and invalidates prior precomp renders. Cache files are disposable: they are cleared when a project editor closes, when the app backgrounds, and at next app launch. The memory cache is bounded independently from the disk frame window.

## Approved Effects panel interaction model

The Effects panel keeps a single source image pinned above both the stack and an individual effect's controls, split vertically at 50%: the left half is Original and the right half is Effect. The source is project-configurable and persisted in Project Settings:
- Current Frame uses the editor's current composited preview frame.
- Project Thumbnail loads the project's media-derived thumbnail.
- Flow Default uses the bundled generated studio still-life test image when no project image is desired.

Effect numeric controls use a custom tick ruler with a fixed center marker. Values snap to the manifest's declared step and publish to the effect instance during every drag-change event. Selection haptics fire only when the snapped step changes. Drag end is not the first point at which the preview updates.

Boolean effect parameters and effect enablement use the shared Flow toggle. Colour parameters use a hue/saturation wheel. Color Balance exposes one wheel for each tonal range: Shadows, Midtones and Highlights, with the underlying red/green/blue values kept visible. ABI v2 path parameters use a draggable curve graph with Bezier and Pencil modes, Smooth/Reset, and add/remove point actions; the built-in Curves effect provides RGB, Red, Green and Blue channels.

The effect stack uses flat dark rows, hairline separators and explicit ON/OFF state. A visible Reorder/Done action activates the native drag handles for both built-in and package effects. No card shadows are used. Package discovery and rendering must isolate failures per effect: a malformed manifest, Metal compilation failure, duplicate identifier, parameter-pack failure or command-buffer failure must not prevent later healthy effects from being loaded or attempted.

Parity labels are evidence-based. Flow may preserve Adobe's exact public effect and parameter names, but must not claim pixel-exact behavior, undocumented defaults or undocumented ranges without reference captures and image-difference tests.

## Research references

- Adobe, [Composition basics and Timeline panel](https://helpx.adobe.com/after-effects/desktop/work-with-compositions/composition-settings/composition-basics.html): per-composition timelines, layer order, current-time indicator, ruler, layer bars, markers and keyframes.
- Adobe, [Precomposing, nesting and pre-rendering](https://helpx.adobe.com/after-effects/desktop/work-with-compositions/precomposing-and-nesting/precomposing-nesting-pre-rendering.html): selected layers become one nested composition layer in the parent.
- Adobe, [Editing, moving and copying keyframes](https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/animation-keyframes/editing-moving-copying-keyframes.html): keyframe values, interpolation and multi-layer keyframe operations.
- Adobe, [Layer properties](https://helpx.adobe.com/after-effects/desktop/work-with-layers/layer-properties/layer-properties.html): temporal and spatial properties, transform groups and property animation.
- Alight Motion, [Quick Start Guide](https://support.alightmotion.com/hc/en-us/articles/10536777320337-Alight-Motion-Quick-Start-Guide): add, adjust and animate workflow.
- Alight Motion, [Motion Blur](https://support.alightmotion.com/hc/en-us/articles/10537118778129-Motion-Blur): motion blur tied to position, scale, rotation and easing.
- Alight Motion, [Camera Objects Guide](https://support.alightmotion.com/hc/en-us/articles/10536993608977-Camera-Objects-Guide): camera layers, keyframed camera transforms and parenting behavior.


## Approved shared property-panel interaction model

The selected-layer property surface uses one full-bleed FlowPropertyPanel shell inside the editor's contextual property presentation. The shell has a fixed left utility rail, a central control surface, a right vertical mode rail, and a persistent top numeric readout strip. The right rail is reserved for mode navigation; the left rail is reserved for property keyframes, reset, anchor-point access, and panel utilities. These roles must not be mixed.

Numeric rulers use a fixed center indicator while tick marks move beneath it. Ruler, trackpad, colour, and graph edits update their bound state during every drag change. A drag-end callback may insert or finalize a keyframe, but preview updates must not wait for release. Paired rulers expose an explicit link state.

Transform uses Move, Rotate, Scale, and Skew modes. Move uses a continuous 2D trackpad with a Fine sensitivity mode. Scale uses linked/unlinked paired rulers. Anchor Point is accessed from the utility rail. Skew is visibly unavailable until the persistent TimelineTransform model supports it; a visual-only skew value is not permitted.

Appearance uses the capabilities that exist in the current layer model: Border, Shadow, and Blend. Blend mode and opacity share the same panel. Filter and Adjust are not separate existing Appearance modes and must not be presented as implemented without effect-model support.

Shape uses Geometry, Fill, Stroke, and Trim modes. Text uses Text, Style, and Animate modes. The Graph Editor uses the same shell with Value and Speed modes; keyframe diamonds and easing handles update the preview continuously while dragged.

The selected-layer action surface is a flat three-row grid with hairline cell dividers. It has no floating-card shadow or rounded-card treatment. Accent colour is reserved for active or toggled states.

The current colour control is the system colour picker plus HEX entry. A dedicated HSL/RGB ruler set, eyedropper, and saved palette row remain explicit design gaps rather than assumed capabilities. The property panels dock in place over the bottom tool surface. While a property panel is active, the contextual dock is hidden and the full-width panel occupies the lower editor region without system sheet chrome.
