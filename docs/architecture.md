# Architecture

Flow uses a modular, feature-oriented architecture. The XcodeGen project target compiles the app sources while folder boundaries enforce responsibility boundaries; future subsystems may become local Swift packages when independent compilation and dependency isolation provide concrete value.

## Layers

- **App** composes the application and injects shared state.
- **Core/Models** contains Codable domain types with no SwiftUI dependencies.
- **Core/Storage** owns project serialization, app-managed project directories, validated media paths, and current file-copy persistence operations.
- **Core/Media** owns media import and will host inspection, metadata and thumbnail services; keep these services independent from SwiftUI.
- **Core/Rendering** owns composition and renderer contracts, independent of view code.
- **Features** owns project library, editor, timeline, effects and export presentation.
- **Tests** verifies domain invariants and service behavior.

## Data ownership
Each project has a stable UUID and a versioned JSON manifest in Application Support. Schema version 1 wraps the project model. Only the current wrapped manifest schema is accepted; unwrapped or unreadable manifests are moved into a Recovery directory without blocking other projects. Imported assets are copied into the project's managed Media directory by Core/Media/MediaImporter. Original user files are not modified. Project manifest writes are atomic.

## Rendering boundary
Views must not directly implement media decoding, frame scheduling, effect execution or export. AVPlayer is an optional selected-source decoder, not a composition-playback dependency. The composition clock and compositor drive the full preview when no layer is selected; composition rendering and export remain behind Core service contracts.

## Rendering foundation
Core/Rendering owns the shared Metal device manager, CPU/Metal Core Image contexts, render context, ordered CIImage render graph and render executor. Built-in layer effects are evaluated as ordered graph operations through this path. The Metal execution services provide shader compilation, compute-pipeline caching, reusable texture allocation and command dispatch for GPU passes.

The composition compositor now builds the layer assembly as a CIImage graph. Layer sizing, transform, opacity, shadow, matte application and blend modes remain lazy CI operations until the final composition image is materialized. Shape and text source generation, plus optional border strokes, still use UIKit rasterization; the compositor no longer creates a full-canvas CGContext image for every ordinary layer. A frame is converted to CGImage once after the composition graph is complete.

Installed .floweffect kernels execute as ordered package render-graph nodes. Consecutive package nodes in one layer stack are encoded into one Metal command buffer and use an asynchronous completion handler, rather than committing and waiting after every effect. The package ABI keeps the same shader signature, texture slots, linear-sRGB premultiplied-alpha contract, top-left pixel coordinates and fixed 32-float manifest-ordered parameter buffer. Preview rendering uses BGRA8Unorm textures; final/export rendering retains RGBA16Float. Both formats use the same shader texture contract and texture-pool bounds.

PreviewFrameCache remains main-actor-owned for its in-memory metadata and published counters. Media/precomposition JPEG decoding and disk writes run in detached utility tasks. Both media source frames and precomposition frames are published to memory before optional disk persistence; transient playback frames skip disk writes. Playback source-frame lookup is memory-only, while paused/idle lookup may recover frames from disk. Playback prefetch also skips disk pruning and disk cache reads; the cache strip reports RAM coverage during playback and refreshes disk coverage when paused. Precomposition frame indices are sorted per project/composition/revision/variant and nearest-frame lookup uses binary search. EditorWorkspaceView publishes a coalesced asynchronous frame result rather than loading a disk-backed UIImage from a SwiftUI computed property.

TimelineFrameCompositor and PreviewFrameCache emit os_signpost intervals under the PreviewPerformance log category, including a mainThread flag so Instruments can confirm executor placement. TimelineFrameCompositor is not main-actor isolated. Its async preRender/render methods execute on the generic executor; when called from a Task on MainActor, execution suspends at the async call and the compositor's synchronous work between suspension points is not run on the MainActor executor. Confirm actual thread placement and per-frame costs in Instruments on physical hardware before making performance claims.


## Render request lifecycle
Composition frame rendering uses request identities scoped to project, composition revision, frame, output dimensions and colour-space contract. Starting a newer request invalidates the previous token; decode results and rendered frames are checked before they can be returned or cached. AVAssetImageGenerator work is cancelled when a request is superseded.


## Preview cache identity
Precomposition disk and memory cache identities include project, composition, composition revision, frame, output-size variant, linear-sRGB render contract and a stable digest of built-in and package effect references/parameters. A quality, output-dimension or effect-stack change therefore cannot reuse a frame generated for another render variant. Composition revision remains the broader project-edit invalidation boundary.


## Composition frame scheduling
The frame scheduler resolves visible layer order and source-frame mapping from composition frame, clip start, source-in and playback rate, and converts parent-composition time into the nested composition's own frame rate. Layers with explicit clip segments are excluded from composition assembly while the playhead is inside a gap between those segments; otherwise a missing source frame in one lane could incorrectly reject the entire composite. The playback clock maps monotonic host time to integer composition frames, with deterministic pause, seek, loop and end-boundary behavior. Playback samples the CADisplayLink target timestamp so the requested composition frame is aligned to the upcoming display deadline. Auto preview quality uses sustained foreground render-cost hysteresis (30 slow frames to reduce resolution, 120 fast frames to recover); background pre-render work does not distort the interactive quality signal. The preview pump permits two in-flight requests while paused/scrubbing, but switches to one in-flight composition render during playback and retains only the newest pending frame to avoid competing full-composition renders.


## Composition package effects
Timeline layers persist package ID, required version, enabled state and parameter overrides independently from built-in effect types. The compositor resolves installed packages, caches compiled libraries, and appends package kernels to the same ordered effect graph. A missing package/version or GPU execution failure rejects the composition frame instead of silently publishing an unprocessed or partial result. Call `reloadInstalledEffectPackages()` after package installation or removal.


## Live preview clock
The workspace uses a CADisplayLink driver to sample the monotonic composition clock at display refresh, publish integer frame changes, and schedule bounded frame-preview work. Seeking resets the clock anchor and invalidates stale render requests. A dedicated AVMutableComposition/AVAudioMix player supplies synchronized multi-track audio. The selected-source AVPlayer remains a video decode fallback; full multi-track visual playback and export remain open.


## Audio segment scheduling
Timeline layers can persist bounded volume, mute, fade-in and fade-out settings. The audio scheduler expands media-layer clips into deterministic source/destination frame segments, clamps them to composition duration, accounts for playback rate, and orders simultaneous tracks consistently. AVFoundation track loading, audio-mix construction and live playback are connected through TimelineAudioMixer and the workspace audio player.

Audio scheduling emits source/destination frame segments for visible audio-bearing media layers, including bounded gain, mute, fade and playback-rate metadata. TimelineAudioMixer converts this schedule into an AVMutableComposition and AVAudioMix synchronized to the composition clock.


## AVFoundation audio mix construction
`TimelineAudioMixer` turns the deterministic audio schedule into an `AVMutableComposition` with one destination audio track per scheduled source segment, clamps source ranges to the asset track, scales each segment to its destination playback rate, and applies gain/mute/fade automation through `AVMutableAudioMix`. The resulting `AVPlayerItem` is connected to a dedicated AVPlayer synchronized with the composition clock for play, pause, seek and loop transitions. App backgrounding and AVAudioSession interruption/route-change notifications pause playback, with conditional resume after interruptions.

Audio-mix construction is keyed by a deterministic signature of media identity, clip timing, playback rate, gain, mute, fade and transient solo/hidden selection. Solo and hidden layer changes rebuild only the audio mix; visual-only transform/effect edits do not. Nested precomposition audio remains included when the selected solo layer is the precomposition parent. AVFoundation player-item creation and audio-mix mutation are main-actor isolated; source track time ranges are loaded asynchronously.


## Effect package UI
The Effects panel loads installed packages, imports `.floweffect` folders through the document picker, displays package metadata and optional preview images, and exposes manifest-defined parameter controls. Package references persist on timeline layers and can be enabled, reordered, duplicated and removed. Built-in and package effects are still displayed in separate stack sections; interleaved ordering and export integration remain open.


## Layer audio controls
The layer action panel exposes volume (0–4×), mute, fade-in and fade-out controls. Values persist in `TimelineAudioSettings`; changing them updates the audio schedule signature and rebuilds only the AVFoundation mix, without invalidating visual frame caches.


## Modular effect catalogue
Built-in effects are directory packages stored under `FlowEffects`. XcodeGen copies this directory into the application bundle and test bundle. `EffectPackageService` discovers package folders, validates manifests and shader ABI, compares installed versions and shader digests, and installs changed packages atomically into Application Support. Metal source is compiled into an isolated `MTLLibrary` per effect when the package is loaded. The Effects panel uses the same manifest-backed catalogue for bundled and user-installed packages, including category filtering and parameter controls. Existing `TimelineEffectKind` values remain as a legacy project compatibility path while existing projects and saved effect stacks are migrated; new effects are added as `TimelinePackageEffect` references.


## Clip source-time mapping
Timeline clips map composition frames through destination start, source start and playback-rate magnitude. Optional reverse and hold flags decode as false in legacy project files. A reversed clip treats sourceStartFrame as its first displayed source frame and subtracts the rate-scaled destination offset; mapping returns no frame if it crosses source frame zero. A held clip always samples sourceStartFrame for its destination duration. Prefetch retains the correct forward or reverse source-frame interval. Audio scheduling currently excludes reverse and held clips rather than incorrectly playing their audio forward; reverse audio and pitch/time-stretch support remain future work.


## Playback prefetch window
During playback, the workspace keeps a bounded look-ahead window sized to the memory cache budget (12 frames on devices with 4 GB RAM or less, up to 26 on higher-memory devices). It schedules the active composition independently of the idle-cache preference, and uses memory-only entries for transient playback frames. The preview checks memory for the exact playhead frame on every display-link update; a miss preempts lower-priority prefetch and requests that exact frame, then resumes look-ahead work. Nested composition prefetch maps parent-local frames into child frame rates and maps child frames back into ancestor frame rates. Seeking and project changes invalidate obsolete work. The display link requests the composition frame rate up to 60 Hz. Foreground cache-miss renders also feed their measured duration into Auto quality adaptation. Playback retention prunes in-memory frame indexes without enumerating or deleting disk files; disk pruning is deferred until paused/idle work. This prioritizes frame correctness and bounded latency, but does not guarantee sustained 60 fps; physical-device profiling is still required.


## Layer visibility, solo and opacity
The composition scheduler filters hidden layers and can restrict a preview request to one solo layer. Solo and hide states are transient workspace preview modes; their layer IDs are included in both the render-request identity and precomposition cache variant so results cannot leak between visibility states. The compositor processes active layers in deterministic stack order, applies evaluated transform opacity, and composites each layer with its declared `TimelineBlendMode`. The supported blend modes are Normal, Multiply, Screen, Overlay, Darken, Lighten, Difference and Add; broader Adobe blend-mode parity remains outside the current engine contract.


## Source-duration bounds
Media inspection persists the measured source duration on every clip referencing that asset. Existing clips retain shorter user trims; default or overlong clips are clamped to the source's available destination duration, accounting for playback rate, reverse direction and held frames. Source-frame lookup returns nil outside the measured source range. Trim-in, trim-out and split use the same source-frame mapper, and audio segments are clamped to available source frames. Slow-motion duration calculation accounts for repeated source frames rather than assuming one destination frame per source frame.


## Render-stall preview fallback
The preview resolves the exact playhead frame first. During playback it performs a memory-only lookup; a miss requests an exact foreground render and publishes only when the project, composition revision, preview variant and frame request remain current. When paused, it can recover the exact frame from the variant-specific disk cache. The last valid composited frame remains visible while a newer frame is rendering. Disk persistence is secondary and transient playback frames may remain memory-only.


## Composition export
CompositionExportService renders every output frame through TimelineFrameCompositor and writes H.264 MP4 using AVAssetWriter and a pixel-buffer adaptor. Export settings validate even dimensions, frame rate and bitrate; recommended bitrates scale by output resolution. Export rendering propagates its output scale through nested compositions and AVAssetImageGenerator, and resolution is included in nested-frame cache variants. The service reports progress, supports cancellation and removes partial files on failure. When scheduled audio segments exist, TimelineAudioMixer builds the multi-track gain/fade mix, exports an intermediate M4A and muxes it into the MP4. Audio-free compositions retain the video-only file.


The editor's Render sheet exposes Original, 480p, 720p, 1080p, 1440p and 2160p long-edge presets, 24/30/60/120 FPS plus the composition's current rate, and four bitrate quality levels. It estimates output size, displays available storage and derives remaining time from render progress. Completed MP4 files can be shared or saved through Photos add-only authorization. The sheet cancels a direct render when dismissed.

RenderQueueService persists job snapshots in Application Support, executes jobs sequentially, supports queued/rendering/done/failed/cancelled states, reordering, pause-after-current, cancellation and retry, and recovers interrupted jobs by removing partial output and requeueing them. Completed output remains shareable from the queue. Rendering is not guaranteed to continue while the app is suspended or terminated.


## Animated package parameters
Each TimelinePackageEffect stores its own parameter keyframes. Manifest parameters are animatable by default and can opt out with `animatable: false`. The host evaluates the matching parameter track at the current composition frame, clamps it to the manifest range and passes the evaluated values into EffectShaderABI. Effect keyframes are also exposed through the selected layer's timeline markers. Legacy TimelineEffect entries are migrated into their matching bundled package references when the Effects panel loads, preserving their IDs, enabled state and parameter values; their old serialized form remains decodable for projects that have not opened the panel yet.


## Flow project package format v1
New .flowproj files use a versioned container with a binary property-list payload, LZFSE compression, Base64 transport encoding, declared uncompressed length and SHA-256 corruption detection. This is reversible encoding, not encryption or access control. The format is intentionally not described as protection against reverse engineering. The decoder enforces a bounded package size, validates media paths and checks that every referenced packaged media file is present. Package reads, decode, media copying, media enumeration and encode/compression run away from the Projects UI executor with visible activity state. The current v1 format still materializes the complete package payload in memory, so large bundles can have high peak memory use. The retired Flow AES-GCM package format is not supported.

## Media inspection and installed fonts
Media Information asynchronously reads file size, dimensions, display aspect ratio, nominal video frame rate, codec FourCC and estimated track bitrate from AVFoundation/ImageIO. Imported fonts are copied into app-owned Application Support storage, registered through Core Text for the current process and indexed in a persistent metadata file. Text layers persist the selected font family and PostScript name so the renderer can resolve the same installed font after app restart.

## Layer appearance and shapes
Timeline layers persist optional border and shadow styles. The compositor applies layer shadows and border strokes after source rendering and before restoring the layer transform. The shape model exposes 22 vector primitives and a dedicated shape picker; shape dimensions, fill, stroke and rounded-rectangle radius are editable. Move & Transform controls edit anchor, position, scale, rotation and opacity through the same persisted layer transform used by preview and export.

## Audio extraction and export muxing
Extract Audio exports the selected video's audio to an app-owned M4A file, creates a linked audio timeline layer with the source clip timing and playback rate, and mutes the original video's audio settings to prevent duplicate playback. Composition export renders video frames, builds the scheduled multi-track audio composition, exports its volume/fade mix to an intermediate M4A, then muxes that track into the rendered MP4. If the composition contains no usable audio segments, the video-only output is retained.


## Timeline stacking order
Layer track indices increase toward the top of the visual stack. The timeline UI lists higher indices first so newly added layers appear above older ones. The compositor intentionally processes active layers in ascending track-index order (bottom-to-top), drawing higher indices last so they visually cover lower layers. Matte-only layers are excluded from the main pass and sampled separately. Adjustment layers execute at their position in this same ordered stack.


## Adaptive preview quality
Auto preview resolution starts from a memory-aware device baseline and is capped by thermal state. The compositor records successful preview-frame render duration against the composition frame budget. A smoothed render-time estimate lowers resolution quickly when frame cost exceeds budget and raises it gradually after sustained headroom. Explicit Full/Half/Quarter/Eighth choices bypass adaptation. Preview cache variants include the chosen resolution; each prefetch batch freezes its scale so one batch cannot write mixed-size frames under one cache identity. This is a heuristic and still requires physical-device measurement.


## Nested audio flattening
Audio scheduling recursively walks nested precompositions while tracking absolute timeline time in seconds. Child frame rates are converted to the root composition timebase for destination and source positions. Parent precomposition visibility, mute, gain and fade boundaries are propagated to child media segments. A visited-composition set prevents cyclic references from recursing indefinitely.


## Audio waveform cache
Audio waveform data is generated from float32 PCM in bounded 8,192-frame chunks and reduced to a fixed peak envelope. Cache identity includes standardized file path, file size, modification time and sample count. Timeline rendering slices the envelope by each clip's source in-point and playback duration. Decoding runs at utility priority, propagates cancellation, and is paused on background; waveform data remains in the app cache for reuse.


## Layer preset persistence
Layer presets are stored as versioned Codable model records in app-owned Application Support storage. A preset captures transform, border, shadow, blend mode, built-in effect values, package-effect values, and shape/text styling when applicable. Applying a preset updates only compatible shape/text-specific properties while reusing the target layer's identity, source, clips and timeline placement. Presets are local to the app installation and are not embedded in project packages.


## Project thumbnail generation
Home and Projects cards request a thumbnail from the first image/video asset in a project. Image thumbnails are orientation-corrected and downsampled through ImageIO; video thumbnails use AVAssetImageGenerator with preferred track transform. JPEG thumbnails are cached under Caches using asset identity, path, file size and modification time. Generation runs at utility priority and returns a small data payload to the UI. Video thumbnail generation falls back to time zero when the preferred sample time is outside a short clip.


## Media import and project persistence

The media importer runs file inspection, iCloud download coordination, partial-content fingerprinting and file copies on utility tasks. It holds security-scoped access for the duration of the download/copy operation. Import validation checks supported image/video/audio types, nonzero file size and available volume capacity. The project store reports per-file progress, failures, duplicate candidates and explicit reuse/import-as-new decisions. Existing path-safety checks and the `Media/` path contract remain unchanged.

Project edit saves are coalesced with a short idle delay. Backgrounding and editor close request a flush of pending snapshots. The asynchronous repository write path performs JSON encoding and atomic file replacement away from the main actor, retaining a single `.json.bak` copy. Some infrequent store operations still use the synchronous compatibility save path and should be migrated.

Package media sources are file-backed. The property-list encoder loads each media entry as it encodes it rather than retaining a separate Data buffer for every source file. The final encoded payload and compressed package remain aggregate Data values because package v2's payload and compression contract are unchanged.

## Timeline coordinate space and preview display

TimelinePanel measures its available width once and creates a TimelineCoordinateSpace containing lane width, points-per-second and the current playhead time. Ruler ticks, markers, cache coverage, clip lanes, keyframe diamonds and the fixed center playhead use that same transform. The playhead is center-locked while timeline content moves beneath it. Clip dragging and leading/trailing trim handles convert gesture deltas into integer composition frames before calling the workspace mutation boundary.

Track presentation orders visual layers by descending track index and groups audio layers beneath them. A dedicated grip outside the selection button and vertical clip-body drag reorder within the visual or audio group; the workspace reindexes layers and their clip records together so compositor order remains consistent. Media-layer rows resolve assets through one ID-indexed lookup rather than scanning the media array for every layer. Horizontal clip movement remains frame-snapped. Each row renders frame-scaled clip bars and keyframes at their composition-frame positions. The cache strip consumes compact cache ranges from PreviewFrameCache; green/blue indicate memory/disk residency respectively.

EditorPreviewCanvas follows an explicit display policy: a valid composite always wins; a raw video source is permitted only while a selected layer is deliberately soloed/isolated; still-image layers wait for the asynchronously rendered composite rather than decoding a full-resolution UIImage synchronously in SwiftUI; otherwise an active composition with no ready composite displays a rendering state. The workspace retains the last valid composite for the current composition/revision/effect/quality identity while a newer frame is loading. A CompositionPreviewPublished signpost records requested frame, displayed frame, staleness and isolation state for Instruments correlation. This instrumentation does not substitute for physical-device trace validation.


## Effect package ABI and UI

Effect packages remain independently compiled Metal modules. Shader contract v1 continues to use the legacy 32-float scalar buffer and remains supported for installed packages and saved project instances. Shader contract v2 uses a 16-byte header, 32-byte typed parameter records and a separate path-point buffer. The manifest defines typed numeric, discrete, colour, point, path and layer-reference parameters; group and button entries are presentation metadata. Timeline package instances persist typed values separately from the legacy scalar dictionary.

All eight shipped .floweffect packages now declare shader contract v2. Their legacy scalar parameter definitions remain in the manifest as a migration bridge for existing project instances and keyframes. Each migrated package declares v1.0.0 as a compatible reference version, so old project instances continue resolving after the package ABI upgrade. The Effects browser uses an adaptive card grid, Adobe-style category labels, and manifest-driven typed controls.

The optional v2 render contract is validated at package installation. Its layer-input and temporal-frame declarations, plus input-padding/output-expansion values, are not yet consumed by the composition scheduler or Metal texture allocator. Do not advertise those as operational until render-graph dependencies, temporal frame checkout/cache identity and bounds-aware texture execution are connected and tested.

The Gaussian Blur package currently exposes Blurriness, Blur Dimensions and Repeat Edge Pixels. The Hue/Saturation package exposes Master Hue, Master Saturation, Master Lightness and Colorize controls. These are independently implemented shader behaviors; parity against Adobe reference renders remains a validation task.


## Bounded composition preview pump
The live composition preview uses a bounded frame pump with mode-dependent concurrency. During playback it permits one composition-frame operation in flight; while paused or scrubbing it permits up to two. In both modes it retains only the newest pending playhead frame; intermediate waiting frames are deliberately dropped. If the playhead returns to a frame that is already in flight, an obsolete pending frame is discarded rather than rendered after the active request. This is a multi-layer composition pump, not a selected-source player pump: every requested frame still runs through the full active-layer scheduler and compositor, including nested compositions, mattes, adjustment layers, effects and blending. Request identities are independently tracked so concurrent frame work does not invalidate its sibling. A seek, composition change, background transition or preview refresh cancels the pump generation and active render tokens. The playback clock samples CADisplayLink.targetTimestamp so the requested composition frame is aligned to the upcoming display deadline. The preview decoder requests NV12 bi-planar video-range pixel buffers through reusable, bounded AVAssetReader sessions and converts them through Core Image at the requested preview dimensions. AVAssetImageGenerator remains the decode fallback. Failed visual-source decodes fail the composition frame instead of publishing a transparent or partial frame, preserving the last valid preview. Optional 540p proxies are stored under each project’s Proxies directory, selected only for preview, and never used by export. Proxy state participates in composite cache identity, source-frame caches are invalidated when proxy mode changes, and project packages deliberately omit proxy cache files and metadata.

## Proactive memory management

`MemoryPressureMonitor` is the shared process-level coordinator for Dispatch memory-pressure warning/critical events and live cache budgets. It starts with the existing physical-memory device tiers, then recomputes budgets from `os_proc_available_memory()` as live readings and pressure events arrive. PreviewFrameCache and DecodedFrameCache expose tracked memory occupancy and accept updated NSCache cost limits with least-recently-used trimming; MetalTexturePool exposes pooled bytes and trims its reusable texture buckets when its live byte ceiling is reduced.

A warning cancels speculative cache prefetch, reduces the three cache budgets and invokes the existing preview-quality reduction while leaving the foreground render/playback request intact; it does not run the full teardown. Critical pressure and UIKit's existing memory-warning notification continue through the workspace's full cancellation and `releaseResources()` chain. Settings reports the tracked RAM footprint and exposes separate preview-memory and all-cache purge actions. Available-memory budgets are refreshed on warning/critical signals, foreground activation and while the Settings diagnostics panel is visible; a zero process-headroom reading is treated as exhausted memory rather than as an unavailable sample. Composition export obtains a shared memory lease, reduces the active editor's caches to a small resume footprint, bounds its own frame cache, and restores the active editor's current budget after every exit path.

## Graph animation, time remapping, and audio automation

Timeline keyframes store independent per-dimension incoming/outgoing temporal speed and influence. The evaluator reconstructs cubic Bezier handles using handleDT = influence × frameSpan and handleDV = speed × handleDT, then solves the Bezier time coordinate before evaluating the value coordinate. Legacy interpolation values remain a decode/source-compatibility adapter only; new authored curves use the four handle arrays. Hold remains a discrete segment flag.

The Graph Editor is a SwiftUI editing surface over property keyframes. It draws each dimension independently, supports dragging value diamonds, and edits incoming/outgoing temporal handles. Graph edits are persisted through the selected layer and invalidate the composition and its ancestors.

Layer time remapping is independent of effect instances. timeRemapKeyframes map layer-local output frames to source-media frame values. TimelineFrameScheduler.sourceFrameSample returns either a nearest source frame or a pair of adjacent frames plus a blend weight. The compositor uses that sample for video source decoding and frame blending. Layers without a remap retain the legacy clip playback-rate/reverse/hold mapping.

Audio gain automation is stored as optional TimelineAudioSettings.volumeKeyframes. The scheduler maps layer-local keyframes into root-composition frames, and the audio mixer combines gain automation with existing fade envelopes as AVMutableAudioMix volume ramps. Missing tracks retain the fixed-volume behavior.


## Audio effect execution contract

Audio effect packages are evaluated through one ordered AVAudioEngine graph built by `TimelineAudioEffectGraph`. The offline renderer extracts the selected source range, applies pitch-preserving time stretch when required, attaches enabled AVAudioUnit nodes in package order, and writes deterministic 48 kHz stereo PCM. `TimelineAudioMixer` is the shared integration point: synchronized preview consumes its composition/audio mix, and export consumes the same processed segments before M4A mixdown and MP4 muxing. Disabled effects are bypassed; unavailable source audio does not produce a synthetic segment.

Audio gain keyframes and fade envelopes are evaluated against composition-frame time. Offline PCM applies gain at fractional frame positions derived from the output sample clock, avoiding per-video-frame gain steps. AVMutableAudioMix uses adaptive linear ramps with bounded frame intervals and curvature error tolerance. Cache identity includes source fingerprint, clip timing/rate, gain automation, fades, mute state, frame rate and the ordered effect package payload.


## Preview raster and decode caches

- Static shape rasters are cached by a deterministic content fingerprint of the complete shape model and render dimensions. Animated trim-path operators add the layer-local frame to the key; static shapes can therefore reuse one raster across frames.
- Text rasters are cached by text, style and render dimensions. Enabled text animators are also cached when their model has no keyframes; genuinely keyframed animators include the local frame in the cache identity. The content fingerprint is the invalidation boundary: edits that change geometry, text, style or animator data produce a different key without globally discarding unrelated cache entries.
- Video decoding retains a bounded LRU pool of AVAssetReader sessions and an explicit LRU frame ring of recently decoded CVPixelBuffers with hard frame-count and byte limits. The frame-cache identity includes standardized source path, frame rate, decode dimensions and source frame. Routine seek/scrub cancellation invalidates render requests without flushing this decoder state, so short backward scrubs can reuse frames and forward playback can continue using its reader session. The LRU ring is isolated as a testable value type with a strict byte budget. Memory pressure, app backgrounding and explicit resource purges flush the decoder caches.
- Automatic preview quality uses a rolling render-duration window rather than consecutive-frame streaks. Quality reduction uses a shorter overload window; quality recovery requires a longer stable fast window to avoid oscillation.
- These are Part A improvements to the current UIImage-based request pipeline. Metal-backed presentation, producer/consumer buffering, per-layer dirty textures and direction-aware prefetch are intentionally separate Part B work and are not implied to exist yet.


## Cache-setting lifecycle

- The persistent disk-cache toggle gates both media and precomposition disk reads/writes. Both write paths share one staged-write helper: JPEG encoding and temporary-file writes happen off the main actor, and a write is promoted to its final cache path only if the disk-cache generation is still current.
- Disabling disk caching cancels outstanding staged writes but preserves previously persisted files for a later re-enable. It rebuilds the nearest-frame index from resident memory entries only; re-enabling lazily scans disk again.
- Timeline cache-coverage refreshes carry a request generation. Results from an older scan are discarded if the user changes cache settings, playback state, composition identity, or cache variant before the scan completes.


## AI and visual analysis

Core/AI owns Apple Vision request execution and typed analysis results. It must not import SwiftUI or mutate project/timeline models. Features/AI owns tool discovery, source selection, progress, result preview and user actions. The first service, FlowVisionService, performs still-image person segmentation with VNGeneratePersonSegmentationRequest and produces a transparent image through Core Image. The original source is not modified.

Video analysis must be a separate bounded pipeline using AVFoundation frame sampling, explicit timebase/orientation mapping, cancellation and cache identity. Convert Vision observations into typed normalized coordinates before integrating with timeline commands. All project edits must pass through the existing command/history/persistence path.


## FLOW Intelligence standalone processing

The AI workspace is a separate product surface from the main editor. `Features/AI` owns tool selection, source import, processing presentation, preview, history and result actions. `Core/AI` owns Vision requests, typed observations, bounded video sampling/tracking and export services. No Vision service mutates the project or timeline.

Generated media is written under app-owned AI export storage. Saving to Photos uses add-only authorization. Adding to a project uses `ProjectStore.addGeneratedMedia`, which copies the generated file into the project's Media directory and updates the manifest without creating a timeline clip. Analysis reports remain JSON artifacts.

Transparent video export reads source frames with AVFoundation, applies person segmentation per frame and writes HEVC-with-alpha MOV when the encoder supports it. The current output is silent. Main-editor layer, keyframe, mask and smart-reframe integration is explicitly deferred to a later phase.
