# Timeline and Editor Workspace Design

## Workspace hierarchy

1. Header: back navigation, editable project name, project settings, export.
2. Composition preview: aspect-correct canvas with optional camera-frame and thirds-grid overlays.
3. Transport and composition controls: undo/redo, preview quality, previous/next beat marker, play/pause with hold-to-loop, beat marker, layer actions, and composition view options.
4. Timeline: time ruler, layer labels, media clip rows and selection state.
5. Editing dock: Shape, Media, Audio, Text, Elements and More. More opens a compact secondary tool panel.

On wide layouts, the composition and timeline share the available horizontal space. On compact layouts, the composition, transport, timeline and editing dock stack vertically.

## Project settings panel

The panel is presented as a half-height sheet with expansion to large height. It has four tabs:

- Format: aspect ratio, custom dimensions, resolution, frame rate, composition duration and background.
- Preview: preview quality, composition motion blur, shutter angle, shutter phase, center exposure, samples per frame and adaptive limits.
- Editing: clip snapping, keyframe-on-all-layers, magnetic timeline and empty-gap removal.
- Import: After Effects FFX and Flow Preset entry points.

Project format, preview and editing preferences are serialized in the project manifest. Older manifests decode with defaults for these new settings.

## Timeline engine requirements

The editor uses explicit frame-based composition, layer, clip and marker models. The scheduler resolves simultaneous visible layers, clip gaps, source-in, playback rate and nested composition frame-rate conversion. Layer ordering is deterministic and shared by the preview compositor and export. Frame-snapped clip drag/trim/split, layer reorder and in-session project-snapshot undo/redo are connected. Advanced ripple editing and undo-history persistence across app relaunch remain incomplete.

The composition preview uses an asynchronous frame-cache publication path. Exact and nearest cached frames are decoded off the main actor, and nearest-frame selection uses a per-composition sorted frame index. Render and cache intervals are signposted for Instruments. The compositor assembles transforms, opacity, shadows, mattes and blend modes in a CIImage graph, then materializes one final CGImage. Package effects are batched per layer into one Metal command buffer.

Composition duration must be computed from the maximum clip end time, while retaining an optional user-defined minimum duration. It must never shrink below the end of existing content.

## Functional boundaries

Current connected behavior includes composition-level frame scheduling, nested precomposition, transforms, opacity, matte workflows, supported blend modes, shape/text rendering, per-layer effects, preview-quality scaling, Auto quality adaptation, source-frame tolerance selection, synchronized multi-track audio scheduling, Value/Speed/Easing graph editing and composition export. Motion blur, advanced ripple behavior, persistent undo history, full SVG/PSD interchange and physical-device performance qualification remain incomplete.

Preview uses BGRA8Unorm for Metal package textures; final/export uses RGBA16Float. The low-memory path retains conservative CIContext caching, cache count/byte limits and texture-pool budgets for devices with 4 GB RAM or less. These settings include iPhone X-class devices.


## Playback, cache and layer interaction requirements

- The composition playback clock is authoritative and must run with no selected layer or no AVPlayer. AVPlayer is a source-media helper, not a prerequisite for composition playback.
- On each requested playback frame, display an exact cached frame when available. On a cache miss, render that frame asynchronously and publish only if it still matches the active composition identity and requested frame. Coalesce requests so slow renders cannot build an unbounded queue.
- Maintain a bounded pre-render window around the playhead. Use the exact adaptive preview dimensions in cache identity, otherwise Auto-quality frames can be written under a different key from the display/cache-coverage lookup.
- Memory cache insertion must not depend on a successful disk write. Disk persistence is an asynchronous secondary tier and may be skipped for transient playback frames.
- The cache strip represents real frame coverage: green for resident memory frames and blue for disk-only frames. It must use the same composition revision and output variant as the preview.
- The visible timeline extent is at least the maximum of the composition duration, every layer end frame and every clip end frame.
- Clip start positions are frame-zero bounded during both drag feedback and commit. Snapping remains frame-based.
- Layer rows are ordered top-to-bottom by descending track index, matching the compositor's bottom-to-top ascending render order. A dedicated move grip and vertical drag on a clip body both reorder the layer; horizontal drag continues to move the clip in time.


## Frame freshness and layer-grip behavior

The preview accepts a completed frame only while it remains within the compositor's bounded freshness budget (frame-rate divided by 15, with a one-frame minimum). This prevents a render that completes just after the next display tick from being discarded indefinitely. The visible clip-end movement grip uses a high-priority vertical drag gesture, while the clip body continues to support horizontal time movement and vertical layer reordering.


## 2026-12-05 timeline issue pass

The ruler, marker and keyframe artwork must use center-anchored positions derived from the same frame-to-x mapping. Horizontal clip-body dragging moves a segment in time; edge handles trim the source/destination range; the independent right-side handle reorders the layer. Layer-info-column range selection must remain distinct from vertical scrolling and the reorder handle. A split at the playhead creates a right-side layer above the source while preserving the original segment and undo snapshot.

## Graph Editor and layer time remapping

The Graph Editor is available from selected-layer actions. It plots the selected property and dimension in frame/value coordinates. Keyframe diamonds move in both time and value; separate incoming and outgoing control handles edit per-dimension temporal speed and influence. Handle influence is stored as a normalized fraction of the interval (0...1), while speed is value units per frame.

Time Remapping is a layer-level property, not an effect. The panel enables/disables a source-frame curve, adds a keyframe at the playhead, and opens the same Graph Editor. Supported source interpolation modes are Nearest Frame and Frame Blend. Optical flow is explicitly out of scope for this phase.


## Alight Motion-aligned playback and ruler presentation (2026-12-24)

- During composition playback, the playhead is stationary at the center of the timeline content lane. The viewport follows the authoritative playback frame so ruler labels, major/minor ticks, clips, markers, keyframes and cache coverage scroll together beneath the playhead.
- Playback start explicitly restores centered-follow mode, including after the user manually pans or zooms while paused. Pausing preserves the current viewport; a subsequent manual pan can disable follow until playback is started again.
- The compact workspace allocates 40% of the measured workspace height to the timeline by default, bounded by the preview's minimum usable height and the timeline's minimum row height. The measured area excludes the active bottom dock because the dock is part of the vertical layout, not an overlay hiding timeline rows. At the 700-point layout test size this reduces preview-region height by more than 30% against the previous 19% timeline allocation. The preview canvas uses minimal vertical inset, preserves composition aspect ratio, remains centred and clips zoom overflow to its own region.
- The ruler uses labeled major ticks, intermediate subdivisions and fine ticks with density derived from points-per-second. Marker pins remain frame-aligned and use their own color without changing the authoritative time mapping.
- Transport controls are icon-first and unboxed. Undo/redo, frame stepping and marker/view actions retain accessible labels and their existing command behavior.


## Playback zoom and follow-mode ownership (2026-12-24)

During playback, timeline pinch zoom anchors at the playhead centre and restores centred follow mode after each zoom update. Direct horizontal pan remains a scrub/navigation action that pauses playback and transfers viewport ownership to the user. This prevents a pinch gesture from silently switching playback back to a moving playhead.
