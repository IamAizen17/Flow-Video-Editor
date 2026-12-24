## 2026-12-05: Proactive memory management and export coordination
- Added a shared Dispatch memory-pressure monitor for warning and critical events, with process-available-memory budgets, device-tier fallback values and foreground recovery.
- Added adjustable preview-frame, decoded-frame and Metal texture-pool budgets with explicit LRU trimming and cache occupancy accounting.
- Preserved the existing full memory-warning teardown and added a lighter warning path that reduces preview quality without clearing all resources.
- Added Settings cache occupancy diagnostics plus separate preview-memory and all-cache purge actions.
- Coordinated live editor and export cache budgets; export resources are also registered with the shared pressure monitor and restored on every exit path.
- Fixed Metal texture-pool acquire accounting and made full preview-cache purge wait for cancelled disk writes.
- Added regression coverage for memory budgets, cache trimming, Metal pool reuse and export lease restoration.
- GitHub Actions iOS Simulator build and test passed 178 tests with 0 failures on commit f9779636.

## 2026-12-06: Audio effect execution and timeline regression hardening
- Connected ordered Parametric EQ, Reverb and Delay Audio Unit chains to the shared audio mixer used by preview and export.
- Added signal-level EQ verification, effect-cache identity coverage, and preview/export integration tests.
- Added fractional-frame Bezier gain evaluation, reusable curve evaluators, adaptive ramp accuracy checks and a Newton-first time solver.
- Corrected offline PCM frame counts for source/output sample-rate conversion and invalidated stale renderer cache entries.
- Added source-boundary, non-monotonic remap, split and precomposition regression coverage, including audio settings preservation.

# Version history

## 2026-12-05: Timeline interaction and render workflow
- Added layer-info-column swipe range selection with additive selection and focused selection-model coverage.
- Split clip right-hand segments onto a dedicated layer above the source, with independent media identity and bounded project-snapshot undo/redo.
- Added frame-boundary trim snapping, cache residency counts and a Canvas-based time ruler with zoom-aware tick spacing.
- Added render storage/output-size estimates, elapsed/remaining timing, audio-stage progress and a persistent sequential render queue with recovery of interrupted jobs.
- Added RenderPerformance signposts for per-frame composition rendering and encoder append costs.
- Removed unfinished UI controls that had no active engine implementation.
- Added encoded MP4 and preferred-track-transform orientation regression fixtures. Simulator verification is pending.

## 2026-12-05: NV12 preview decoding and proxy pipeline
- Added a bounded NV12 bi-planar AVAssetReader decoder with two reusable sequential reader sessions and AVAssetImageGenerator fallback.
- Prevented incomplete visual-source renders from publishing transparent or partial frames, retaining the last valid composite during decode failures.
- Added optional 540p disk-backed proxies for 1080p-or-higher or >=20 Mbps video, per-clip proxy indicators, a Preview settings toggle and original-source-only export selection.
- Added regression tests for proxy eligibility, settings migration, proxy selection/fallback and original export paths. Simulator verification is pending.

## 2026-12-05: Proxy pipeline hardening
- Added proxy eligibility fallback using measured file size and duration when track bitrate metadata is unavailable.
- Verify an existing proxy is playable before reusing it; remove incomplete or corrupt files and regenerate.
- Removed the deprecated export-preset compatibility check and boxed the export session for safe cancellation callbacks.
- Versioned the media-frame cache namespace so pre-NV12 cached source frames cannot be reused.
- Strip proxy-cache metadata from project package import/export because proxy files are local derived data, not project media.

## 2026-12-05
- Corrected collapsed-timeline composition sizing, compacted layer metadata, moved layer reordering to a dedicated right-side row control, centered ruler labels on their tick coordinates and added frame subdivision ticks at high zoom.
- Replaced unavailable Shapes and Preview tab symbols with iOS-compatible SF Symbols.
- Updated the render-request coordinator regression test for concurrent request lifetimes and explicit global cancellation. Simulator verification is pending.

## 2026-12-05
- Added bounded multi-layer composition preview scheduling with a fixed two-request ceiling and latest-pending-frame replacement; retained AVAssetImageGenerator/CIImage rendering as the compatibility fallback.
- Added independent render-request token tracking so two concurrent preview frames do not cancel one another.
- Added pump concurrency/drop regression tests. Simulator verification is pending.

## 2026-12-05
- Fixed both external track-matte precomposition modes and added regression coverage for explicit exclude-top-layer selection.
- Corrected asynchronous Metal pipeline cache identity and retained asynchronous GPU completion with preview BGRA8 textures.
- Added compositor/cache signposts, moved preview-cache pruning off the main actor and rejected stale cache-coverage publication.
- Serialized project-save flushes, preserved persistent preview/project-thumbnail caches on launch and hardened frame arithmetic against overflow.
- Applied transient solo/hidden state to audio preview and added scheduler regression coverage.
- Moved project-package import/export work off the Projects UI path, handled iCloud downloads before duplicate detection and added short-video thumbnail fallback.
- Last verified full Simulator run: 122 tests, 0 failures on commit 22a4d76. The combined audit commit requires a fresh Simulator run.


## 0.1.0
- Initial modular SwiftUI app foundation.
- Added project model, JSON persistence and app-owned media importing.
- Added project library and starter editing workspace.
- Added XcodeGen project specification and GitHub Actions simulator/IPA workflows.

- 2026-12-04: Added the first functional editor UI, media preview/playback, versioned project manifests, legacy migration, corrupt-manifest recovery, and isolated media importing. GitHub Actions simulator build passed with 7 tests.


## 2026-12-04: Engine expansion
- Added password-encrypted .flowpjf packages with optional media inclusion.
- Added nested project import, Elements controls, vector drawing entry points and persisted text styling.
- Added a composition compositor with adjustment-layer effects and a Metal-backed Core Image radial/zoom blur.
- Added shared CPU/GPU rendering diagnostics and bounded memory-pressure assessment.
- Fixed compile errors in timeline callback scope, optional composition IDs and precomposition cache metadata; final simulator verification is pending.


## 2026-12-04: Rendering foundation, Phase 1
- Added a shared CPU/Metal Core Image render context and ordered CIImage render graph; built-in effect rendering now uses the graph.
- Added Metal shader compilation, compute-pipeline caching, compute dispatch and a texture pool bounded by both object count and estimated allocation bytes.
- Added render graph and Metal execution tests. Simulator validation is pending; the initial CI compile error in texture-pool initialization was corrected before the latest run.


## 2026-12-04: Shader package ABI v1
- Defined a versioned Metal package-kernel signature, texture and colour contract, coordinate convention, and fixed manifest-ordered float32 parameter buffer.
- Added ABI version/signature validation and deterministic parameter packing with bounds and finite-value checks.
- Added regression tests for unsupported ABI versions, legacy signatures, parameter ordering, zero padding and invalid values.


## 2026-12-04: Package effect runtime integration
- Added a linear-sRGB, premultiplied-alpha RGBA16Float Core Image/Metal texture bridge with explicit vertical coordinate normalization.
- Added ordered package-effect render-graph nodes, cached pipeline lookup keyed by package shader digest, bounded pooled input/output textures, synchronous command failure propagation and output materialization before texture reuse.
- Added ABI parameter-capacity guard and bridge failure/format/extent regression tests, including a package-kernel graph dispatch fixture.
- Simulator verification is pending.


## 2026-12-04: Render request cancellation
- Added a thread-safe render request coordinator keyed by project, composition revision, frame, output dimensions and colour-space contract.
- Integrated supersession checks through compositor pre-render, nested precomposition and video-frame decode paths; superseded AVAssetImageGenerator requests are cancelled and stale results are not published.
- Added request identity/cancellation regression coverage. Simulator verification is pending.


## 2026-12-04: Preview cache identity
- Added resolution- and colour-contract-specific precomposition memory/disk cache variants while retaining composition revision and frame identity.
- Pruned stale output variants when retaining the active preview quality to bound disk use.
- Updated the compositor to use the same cache variant for nested and root compositions. Simulator verification is pending.


## 2026-12-04: Composition clock and frame scheduler
- Added deterministic host-time-to-frame playback clock with pause, seek, loop and end-of-composition behavior.
- Added shared active-layer ordering and clip source-frame scheduling; the compositor now uses the scheduler and returns no frame during gaps between clips.
- Added clock and scheduler regression tests. Simulator verification is pending.


## 2026-12-04: Composition package effect integration
- Added backward-compatible timeline layer references for installed effect package ID/version and parameter overrides.
- Routed layer and adjustment-layer package effects through the shared render graph, cached compiled package libraries and made missing packages or execution failures fail the frame.
- Added package-effect model migration tests. Simulator verification is pending.


## 2026-12-04: Effect-stack cache invalidation
- Added deterministic effect-stack signatures to render request identities and precomposition cache variants, covering built-in effect parameters and package references/overrides.
- Made package-render context setup errors propagate through the throwing renderer API instead of being silently converted to an empty result.
- Added effect-stack request identity regression coverage. Simulator verification is pending.


## 2026-12-04: Live composition clock driver
- Added a CADisplayLink playback driver over the deterministic composition clock, including play, pause, loop, seek and end-of-composition transitions.
- Connected workspace playhead updates to frame-based preview prefetch, with cancellation on seek, player reconfiguration, backgrounding and workspace close.
- Kept selected-source AVPlayer as the current audio source; multi-track audio mixing remains open. Simulator verification is pending.


## 2026-12-04: CPU/GPU parity coverage
- Added pixel-level CPU versus Metal backend comparison for representative built-in brightness/contrast and blur effects with a six-level RGBA tolerance.
- Metal-unavailable test environments skip explicitly. Simulator verification is pending.


## 2026-12-04: Playback, cache and render hardening
- Connected the monotonic composition clock to a CADisplayLink-driven workspace playhead and frame-preview prefetch; aligned selected-source seeking with active clip source-in and playback rate.
- Added nested-composition frame-rate conversion, effect-aware render/cache identities, explicit memory-warning cleanup and CPU/Metal built-in effect parity coverage.
- Added texture round-trip pixel coverage. Simulator validation for the current batch remains in progress.


## 2026-12-04: Timeline audio scheduling foundation
- Added backward-compatible per-layer volume, mute and fade settings.
- Added deterministic audio segment scheduling with clip source-in, playback-rate conversion, composition-boundary clamping and stable track ordering.
- Added scheduling tests for source timing, hidden layers, media-kind filtering, gain and fade normalization. AVFoundation mixing remains open.


## 2026-12-04: Multi-track audio playback
- Connected scheduled timeline audio segments to AVMutableComposition and AVMutableAudioMix with source-range clamping, playback-rate scaling, gain, mute and fade automation.
- Added a dedicated mixed-audio AVPlayer synchronized to the composition clock for play, pause, seek and loop transitions.
- Added app-background, AVAudioSession interruption and audio-route removal handling. Simulator verification is pending.


## 2026-12-04: Audio playback pause lifecycle fix
- Ensured user pause and composition clock stops pause both the mixed-audio player and selected-source video player.
- Updated Phase 2 task status to reflect that synchronized multi-track audio scheduling and playback are connected; export mixdown remains open.


## 2026-12-04: Audio mix cache and observer hardening
- Added a deterministic audio schedule signature so visual-only layer edits do not rebuild or restart the AVMutableComposition audio mix.
- Added cancellation and generation guards for audio mix rebuilds and AVPlayer periodic observers.
- Fixed async AVPlayer seek usage and isolated periodic frame handling to the main actor. The corrected Simulator run is queued.


## 2026-12-04: Effect package library UI
- Added installed-package browsing and `.floweffect` folder import with security-scoped access and atomic package installation.
- Added package preview thumbnails, version/category metadata, manifest-driven parameter controls and per-layer enable/reorder/duplicate/remove actions.
- Connected package stack edits to project persistence, composition cache invalidation and the original/effected preview. Unified interleaved ordering and export support remain open.


## 2026-12-04: Layer audio controls
- Replaced the placeholder Volume action with a dedicated audio settings panel.
- Added custom controls for gain, mute, fade-in and fade-out, persisted per timeline layer and applied by the AVAudioMix builder.


## 2026-12-04: Audio mixer integration coverage
- Added an AVFoundation integration test that writes a temporary CAF audio asset, builds a timeline mix item and verifies the generated audio mix contains the expected track.


## 2026-12-04
- Added build-bundled `.floweffect` discovery, version/digest-based installation and automatic Metal compilation on package load.
- Added the manifest-driven Soft Glow package and changed the Effect Library to list bundled and installed packages with manifest-defined categories and parameters.
- Added Simulator test coverage for bundled package installation and Metal kernel compilation.

- Added persisted layer blend modes and selected-layer blend/opacity controls; composition rendering now applies the supported Core Graphics blend operations.
- Added reverse and held-frame clip source mapping, reverse-aware trim/split behavior, and nested-composition prefetch conversion in both frame-rate directions.
- Connected selected-layer hide/solo preview filtering to render-request and cache identities.

- Added persisted layer blend modes and selected-layer blend/opacity controls; composition rendering now applies the supported Core Graphics blend operations.
- Added reverse and held-frame clip source mapping, reverse-aware trim/split behavior, and nested-composition prefetch conversion in both frame-rate directions.
- Connected selected-layer hide/solo preview filtering to render-request and cache identities.

- Added measured source-duration persistence and source-bounded frame mapping, including slow-motion-aware clip duration, trim/split limits and audio segment clamping.

- Migrated all seven built-in GPU effects to bundled manifest/Metal packages. Existing TimelineEffectKind project data now resolves to package IDs on Metal; Core Image remains only as CPU compatibility fallback.

- Added a frame-by-frame H.264 MP4 composition export service with progress, cancellation, resolution-aware nested rendering and source-frame cache isolation.

- Connected the composition export sheet with resolution/frame-rate/quality selection, live progress, cancellation, MP4 sharing and Photos save.

- Added password-free .flowpjf v2 reversible encoding with LZFSE compression, Base64 container payload, SHA-256 corruption checks and legacy v1 import support.
- Connected media metadata inspection, app-owned custom font installation, text typography controls, 23 vector shapes, layer transform, border and shadow panels.
- Connected clip speed, nested precomposition, M4A audio extraction and synchronized multi-track audio muxing for composition MP4 export.
- Reduced timeline rail and row dimensions, corrected pinch zoom direction, added empty-space deselection and show-all-layers editing preference.
- Added device-aware preview cache budgets, bounded AVAssetImageGenerator instances and thermal/memory-aware Auto preview sizing.

- Corrected timeline stacking to render bottom-to-top, ensuring newly created higher-track layers appear above older layers.
- Added custom font registration at app startup and preserved original filenames for PhotosPicker imports.
- Added synchronized audio mixdown and MP4 muxing, with integration coverage for audio-bearing compositions.

- Added recursive nested-precomposition audio flattening with frame-rate conversion and inherited gain/mute/fade handling.
- Added persistent layer presets and measured render-latency/thermal-aware Auto preview quality.

- Added chunked PCM waveform extraction, disk caching, source-trim-aware timeline rendering and lifecycle cancellation.

- Replaced placeholder project cards with cached media-derived thumbnails for imported images and video.


## 2026-12-04: Media and persistence pipeline
- Added utility-task media copying with security-scoped resource lifetime, explicit iCloud download coordination, supported-type/zero-byte/storage-capacity validation and per-file progress.
- Added size plus partial-SHA256 duplicate matching with explicit reuse or import-as-new decisions and structured per-file outcomes.
- Connected cached image/video project thumbnails to project cards.
- Added coalesced project edit saves, background flush hooks, off-main manifest encoding/writes and a rotating `.json.bak` recovery copy.
- Made package media entries file-backed so each source is read during its own property-list encode operation while preserving the v2 payload schema and compression/checksum pipeline.
- Added rollback cleanup for partially copied project-merge media. Simulator verification is pending.


## 2026-12-04: Preview pipeline profiling and optimization
- Added os_signpost intervals for TimelineFrameCompositor.preRender/render and PreviewFrameCache exact/nearest precomposition lookups under the PreviewPerformance category, including a main-thread flag for Instruments executor confirmation.
- Corrected external matte precomposition: the highest-track selected layer remains in the parent composition as the matte source while the lower-track fill layer is nested.
- Moved preview media/precomposition image decode, JPEG encoding/writes and cache directory maintenance off the main actor; indexed precomposition frames for binary-search nearest-frame lookup.
- Replaced the synchronous activeCompositionFrame disk lookup with coalesced asynchronous @State publication.
- Batched each layer's ordered Metal package-effect stack into one command buffer with asynchronous completion; package output remains a CIImage-backed Metal texture until the final frame materialization.
- Migrated layer transform, opacity, shadow, matte and blend assembly to a CIImage composition graph with one final CGImage creation per frame. Shape/text source generation and optional border strokes still use UIKit rasterization.
- Added real-time one-source-frame AVAssetImageGenerator tolerance and exact paused/export decoding.
- Memoized effect-stack signatures by composition ID/revision.
- Added BGRA8Unorm preview textures while retaining RGBA16Float for final/export renders and preserving low-memory pool limits.
- Simulator validation and physical iPhone X Instruments measurements are pending.

## 2026-12-05: Composition preview and timeline interaction
- Removed raw selected-layer fallback from normal composition preview; raw source is only shown in explicitly isolated/soloed mode with an isolation label and border.
- Kept the last valid composite visible while a newer frame is loading and added frame-publication signposts for requested/displayed frame correlation.
- Routed direct layer/effect edits through the interactive preview refresh path and publish the composite after pre-render.
- Rebuilt timeline coordinate mapping around one center-locked transform shared by ruler, cache strip, markers and lanes.
- Added primary visual-track styling, bottom audio grouping, duration-scaled clips, draggable trim handles, in-row keyframe diamonds and asynchronous memory/disk cache coverage.
- Added regression tests for preview display policy and ruler/lane coordinate alignment. Simulator and physical-device Instruments validation are pending.


## 2026-12-05: Effect package ABI v2 and Effects UI
- Added typed effect parameter definitions and per-instance typed-value persistence while retaining the ABI v1 scalar path.
- Added a 16-byte ABI v2 header, 32-byte typed records and a separate bounded path-point buffer, plus manifest validation for typed parameters and render-contract limits.
- Migrated all eight bundled effect shaders/manifests to ABI v2 and declared compatibility with existing v1.0.0 project references.
- Reworked the Effect Browser into an adaptive card grid and added grouped typed controls for toggles, enums, colours, points, paths, layer references and parameter reset actions.
- Added ABI v2 buffer-layout, typed-value validation, path packing, manifest validation and legacy decode regression tests. Simulator verification is pending.

- Expanded Gaussian Blur to Blurriness, Blur Dimensions and Repeat Edge Pixels, and replaced the old Hue Shift package presentation with Hue/Saturation Master and Colorize groups.


## 2026-12-05: Preview and timeline regression pass
- Prevented low-resolution preview proxies from being upscaled into higher-resolution preview output.
- Centralized center-anchor timeline positioning for ruler labels, markers and keyframe diamonds.
- Added an asymmetric four-corner export pixel-buffer orientation regression fixture.

## 2026-12-06

- Added per-dimension temporal Bezier handle data to timeline keyframes, with legacy interpolation decoding and Bezier time inversion in TimelineGraphEngine.
- Added an interactive Graph Editor panel for property curves and selected-layer graph editing.
- Added optional layer-level time-remap keyframes and Nearest Frame / Frame Blend source sampling in the compositor.
- Added optional audio gain keyframe tracks, root-timeline scheduling, AVAudioMix automation, and gain graph controls.
- Added regression tests for Bezier easing migration, time-remap sampling, and audio gain scheduling. The combined Simulator workflow is pending; implementation must not be considered verified until it passes.


## 0.2.0 (2026-12-11)
- Rebranded the transferred repository from Flow Editor to Flow Video Editor across app identity, Swift symbols, resources, documentation and CI workflows.
- Changed the bundle identifier to `com.toxxic.floweditor` and renamed XcodeGen targets/scheme and source/resource directories.
- Preserved legacy `.flowpjf` import and stable effect package ABI identifiers for compatibility. The new app icon is intentionally deferred.


## 2026-12-24: Alight Motion-aligned editor workspace pass
- Increased compact workspace timeline allocation to provide substantially more visible track area and reduce the preview's previous vertical allocation by approximately 30% on regular iPhone layouts. Preview remains centered, aspect-correct and resizable.
- Removed rectangular button chrome from undo, redo and frame-step transport controls; simplified play/pause to a circular accent control.
- Made centered timeline-follow an explicit playback invariant. Playback start and frame updates restore centered follow so the ruler, clips, markers, keyframes and cache coverage scroll beneath the stationary center playhead.
- Refined ruler major/minor tick hierarchy and time labels; redesigned timeline markers as color-coded flag pins.
- Added a repeated-frame centered-playhead regression test. iOS Simulator CI and device-level visual review are pending.


## 2026-12-24: Responsive workspace and timeline visibility correction
- Replaced the fixed outer-height subtraction with an inner workspace GeometryReader measured after the editor header and active bottom dock.
- Moved the bottom dock into the vertical layout so tool/layer controls reserve their real intrinsic height instead of covering timeline rows. Contextual inspector panels remain overlays and preserve the underlying workspace geometry.
- Added a testable vertical budget model and regression coverage for compact landscape, persisted resize clamping and the 30% preview reduction target.
- Reduced preview canvas vertical inset and clipped zoom overflow to the preview viewport. Simulator verification is pending.
