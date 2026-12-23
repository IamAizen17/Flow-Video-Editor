# Bugs and limitations

This document reflects the current `rebranding` implementation and distinguishes connected behavior from unfinished work.

## Project storage and packages

- Project manifests use a versioned JSON wrapper and quarantine unsupported or unreadable manifests. Editing autosaves are debounced, and editor background/close paths flush pending snapshots through a utility task. Pending flushes wait for active writes and serialize newer snapshots after older writes to prevent stale-manifest overwrite.
- .flowproj file reads, package decoding/encoding, media enumeration and import copying run off the Projects UI executor with visible activity feedback. Package data is still assembled in memory by the current package format, so very large bundles can still have high peak memory usage.
- iCloud placeholders are downloaded before duplicate fingerprinting. A failed iCloud download becomes a per-file import failure instead of triggering a second five-minute download attempt.
- Background project writes preserve one rotating `.json.bak` copy. A corrupt current manifest can be restored from that backup.
- Some less frequent repository operations, including project creation, duplication, merge and media removal, still use the synchronous repository save path. These should be migrated to the background save path.
- The current `.flowproj` v1 package uses a binary property-list payload, LZFSE compression, Base64 transport encoding, a declared uncompressed size and SHA-256 corruption detection. This is reversible encoding, not encryption, authenticity or anti-tampering protection.
- The former Flow AES-GCM package reader and password-import UI have been removed. Flow packages use the current versioned LZFSE/Base64 container without password compatibility.
- Package media entries are file-backed and read one at a time during property-list encoding. The encoder and compressed package still materialize the complete payload in memory, so very large packages remain memory constrained.
- Package import validates media paths and checks that referenced media is present. Full semantic validation of every decoded composition, layer and timeline invariant remains incomplete. Frame/time conversion and clip/layer/audio end-frame calculations now saturate instead of overflowing.

## Media import and project library

- File and Photos imports use an asynchronous import path. Security-scoped access remains active during iCloud download and copying. iCloud downloads are explicitly started and reported, and import validates supported image/video/audio types, nonzero file size and available destination capacity before copying.
- Import reports per-file progress, structured failures and retry actions. Duplicate detection compares file size and a fast partial SHA-256 fingerprint; matching files prompt to reuse the existing asset or import a new copy.
- Project thumbnails are generated asynchronously from imported image/video media and cached for project cards. Video thumbnails use a representative first-frame still rather than a full proxy render. Project and preview caches are retained across app launches; the explicit Settings clear-cache action remains available.
- Import cancellation is cooperative between files and before each copy. A file copy already in progress is not interruptible through the current FileManager copy API.
- File URL access from third-party providers can expire after the picker callback. Retrying a failed Files import may therefore depend on whether the provider URL remains accessible.

## Composition, playback and rendering

- The compositor supports image/video frame decoding, transforms, keyframe evaluation, nested precompositions, mattes, per-layer effects, text, shapes, adjustment effects and blend modes.
- Multi-track audio scheduling and AVMutableComposition/AVAudioMix playback are connected to the composition clock. Selected-source AVPlayer remains the video decode fallback; synchronized multi-track visual playback is not yet a fully real-time playback engine.
- Reverse and held-frame video mapping are supported. Reverse/hold audio and pitch-preserving time stretch are not implemented.
- Layer visibility, lock, solo and shy flags are serialized on `TimelineLayer`. The composition frame scheduler resolves visible and soloed group descendants, and the audio scheduler uses the same descendant-aware solo selection. Shy is a timeline-list filter and must not suppress rendering. Temporary source isolation remains transient; nested-precomposition solo edge cases, adjustment-layer behavior and broader group/matte semantics still require dedicated regression coverage.
- AVAssetImageGenerator instances and their access-order list are protected by a dedicated lock across lookup, cancellation and resource release. The remaining physical-device concurrency and memory-pressure validation is outstanding.
- Preview-frame and media-frame disk decoding, JPEG encoding/writes, media-frame pruning, explicit full-cache deletion and precomposition cache directory maintenance run in detached tasks. Closing an editor now clears transient memory/index state but preserves project-scoped disk frames; in-flight atomic disk writes are allowed to finish. Cache metadata and NSCache mutations remain main-actor-owned. The SwiftUI preview consumes coalesced @State image results, so its computed property does not synchronously decode or scan the disk.
- During playback the composition pump is single-flight and newest-pending-frame-wins; paused scrubbing can use up to two in-flight requests. This reduces contention between overlapping full-composition renders but does not itself guarantee 60 FPS on device.
- The compositor still rasterizes shape/text sources and optional border strokes with UIKit. Transform, opacity, shadow, matte and blend composition use CIImage operations, followed by one final CGImage materialization per frame.
- Package effects in each layer stack share one Metal command buffer and use a completion handler with an async continuation. The preview render task suspends while the GPU finishes instead of blocking its executor thread.
- AVAssetImageGenerator uses one source-frame tolerance for real-time playback/prefetch and exact zero tolerance for paused/scrubbed frames and export.
- Normal composition playback never substitutes a selected raw source when the composite is missing. The last valid composite is retained for the current render identity while a newer frame is pending; raw source display is reserved for explicit solo/isolation mode and is visibly labeled.
- Interactive layer/effect edits request the non-idle preview path. The workspace publishes a composite after pre-render completes and records requested/displayed frame, stale-frame distance and isolation state with a CompositionPreviewPublished signpost.
- The timeline uses one center-locked coordinate transform for ruler and lanes, shows in-row keyframes and trim handles, groups audio at the bottom, and displays async green-memory/blue-disk cache coverage.
- Preview proxy selection is quality-aware: Full preview always decodes original media, and reduced preview modes use the 540p proxy only when the requested preview raster fits the proxy's supported long-edge ceiling. Final render always uses original media.
- The layer-info column supports additive vertical range selection. Project snapshot undo/redo captures project edits in a 20-snapshot in-session history; history is not persisted across app relaunch.
- The time ruler uses one Canvas drawing pass for bounded visible ticks/labels. The cache strip shows memory and disk frame counts as well as colored coverage ranges.
- Render/cache signposts are present under the PreviewPerformance log category. No physical iPhone X Instruments trace or before/after latency benchmark has yet been captured.
- Auto preview quality adapts to device memory and thermal state, and now changes resolution only after sustained foreground render-cost thresholds (30 slow frames to reduce, 120 fast frames to recover). Background pre-render timing is excluded from this feedback. Sustained frame pacing and thermal behavior still require physical-device profiling.

## Audio, export and interchange

- Audio extraction creates a linked audio layer and mutes the source video's audio settings to avoid duplicate playback.
- PCM peak waveform generation and timeline display are implemented for separate audio layers. Video-layer audio does not show a waveform until extracted. Beat/transient detection and waveform zoom/detail levels remain open.
- Composition export renders H.264 MP4 frames, mixes scheduled audio through an intermediate M4A and muxes it into the final MP4. Enabled Parametric EQ, Reverb and Delay nodes execute through the shared ordered Audio Unit graph used by preview and export. Nested precomposition audio flattening, background execution while the app is suspended or terminated, and physical-device performance validation remain incomplete. The persistent render queue and completed-job history are implemented.
- The Render sheet estimates output size from configured bitrates and composition duration, checks available storage, and derives a remaining-time estimate from measured progress. Estimates are approximate; the audio mix/mux tail can vary by source complexity.
- Export frame rendering and writer append stages now emit separate RenderPerformance signposts. No physical-device Instruments profile has yet established a bottleneck or measured throughput.
- Orientation regression coverage includes an asymmetric pixel-buffer-to-MP4 round trip and a rotated source fixture comparing the NV12 decoder against AVAssetImageGenerator with preferred-track-transform enabled. A complete physical-device export from representative portrait and landscape source files is still required.
- Full-resolution export and large-project memory use have not been profiled on representative physical devices.
- `.aep` parsing is not implemented. Layered PSD parsing is not implemented. SVG import remains limited to supported point/path data.
- Auto Caption remains disabled until the Whisper runtime and caption-alignment pipeline are integrated.
- Built-in and third-party effects still use separate stack sections. A single interleaved ordered effect-instance stack, package signing/trust policy and full export parity remain open.

## Release readiness

- Physical iPhone/iPad layout, accessibility, memory, sustained playback and export validation remain outstanding.
- The manual IPA workflow produces an unsigned IPA. Apple signing and provisioning are required for TestFlight distribution.


## Effects ABI v2 and After Effects compatibility

- ABI v1 remains supported with its original 32-float parameter layout. ABI v2 adds typed parameter records, path-point payloads, per-instance typed-value persistence, validation limits and manifest-driven inspector controls.
- The eight bundled effect packages have been migrated to shader contract v2. Their legacy scalar definitions remain as a bridge for old project values and keyframes, and each declares compatibility with package version 1.0.0.
- The Effect Browser now uses adaptive effect cards and Adobe-aligned public category names. The inspector has typed controls for numeric values, toggles, enums, colours, points, paths and layer references.
- ABI v2 now has an executable pre-render region planner, a 208-byte render context, bounded layer/temporal texture arrays, temporal-frame resolution and caching, and recursive layer-reference resolution before the consuming kernel. The Metal executor allocates the planned output region and preserves its origin. Missing layer IDs, inactive/unavailable referenced layers, missing temporal frames and dependency cycles fail the render rather than falling back to raw input.
- Region declarations currently use manifest padding/expansion bounds. Effects with non-local sampling must declare full-frame input; parameter-dependent region rules and physical-device validation remain follow-ups.
- A layer reference resolves the referenced layer's source and its built-in/package effects before transform, matte and blend composition. It does not implicitly reference the final composited output of the entire layer stack.
- Temporal dependencies are source-stage frames resolved at composition-frame offsets and cached in a bounded memory cache. Temporal cache identity includes project/composition/revision/layer/frame/output size and the render-plan identity. The compositor cache signature also includes package shader digests and render-contract declarations.
- Extended package effects currently execute sequentially when region or auxiliary inputs are involved. Compatible command-buffer batching is a performance follow-up.
- Typed parameter keyframe evaluation is not yet complete. Existing scalar parameter keyframes continue through the legacy dictionary bridge.
- The shipped effects are not a 1:1 After Effects effect suite. Brightness & Contrast, Invert, Gaussian Blur and Radial Blur use recognizable public names, but exact parameter parity and pixel-level behavior still require effect-by-effect verification. Saturation, Soft Glow and Vignette remain Flow implementations. Hue/Saturation now exposes the public Master Hue/Saturation/Lightness and Colorize property groups, but its pixel-level parity still requires reference testing.

- Gaussian Blur now exposes Blurriness, Blur Dimensions and Repeat Edge Pixels and implements the selected axis/edge behavior. The numeric range and sampling quality still need comparison against Adobe output.
- Hue/Saturation now exposes Master Hue, Master Saturation, Master Lightness and Colorize controls. The HSL implementation is independently written and has not yet passed pixel-level parity tests.


## 2026-12-05: Effect ABI v2 verification findings

- The first full simulator run after the ABI v2 package migration found an invalid Metal half4 constructor in the Brightness & Contrast shader. The shader output now explicitly converts its RGB vector and alpha scalar to half values.
- The composition transform golden test found a coordinate-system conversion bug for combined anchor, position, non-uniform scale and rotation. The Core Image affine transform now uses the same bottom-left coordinate basis as the layer-space transform; the golden test must pass on the next run before this is considered verified.
- PreviewFrameCache's directory enumeration produced a Swift 6 concurrency warning in an async context; iteration now uses DirectoryEnumerator.nextObject().
- ProjectStore's thumbnail progress callback had a redundant await; removed.
- Gaussian Blur now models Repeat Edge Pixels=false as zero-valued out-of-bounds samples; simulator shader compilation and render regression tests are pending.
- Invert's public channel groups and Blend With Original semantics now match Adobe's documented control model; the YIQ/HLS shader transforms are independent approximations and still need pixel-reference fixtures.


## Playback and timeline defects confirmed 2026-12-05

The following defects have been addressed in the current preview/timeline regression pass; the complete Simulator workflow must pass before they are considered verified:

- The main Play button was disabled whenever no AVPlayer existed. It now follows active composition availability, while the display-link composition clock remains independent of source-player selection.
- A preview cache miss now requests an exact foreground composition render. Playback uses memory-only exact-frame lookups and does not wait for disk reads.
- Playback look-ahead is no longer disabled by the idle-cache preference. The frame window is bounded to the memory budget, and foreground cache misses preempt lower-priority prefetch.
- Media source frames and precomposition frames are published to memory before optional asynchronous disk persistence. Real-time playback uses memory-only source/nested-composition lookups, skips disk writes and disk pruning, prunes in-memory metadata to the playhead window, and refreshes disk cache-strip coverage while paused. Still-image preview no longer decodes UIImage synchronously from SwiftUI. Foreground render timing now contributes to Auto preview-quality adaptation.
- Cache identity now uses the compositor's actual adaptive preview scale for prefetch, foreground render, display and coverage lookups.
- Timeline rows can be reordered by a dedicated grip or vertical clip-body drag. The workspace reindexes layer and clip track values together while keeping audio and visual groups separate.
- Clip drag feedback and commit are clamped to frame zero. Snapping remains aligned to markers and clip edges.
- Timeline extent includes the stored composition duration and maximum layer/clip end frame.

Sustained 60 fps playback is not yet a verified claim. It requires Instruments traces and real-device testing on an iPhone X/A11-class device and a newer iPhone, including effects-heavy projects and memory/thermal pressure.


## Preview regression follow-up

The first simulator pass exposed two test-only failures: the cache restoration test inspected disk before the asynchronous write finished, and the Hue/Saturation test expected 21 conditional properties although the shipped manifest defines 24. A cache-write barrier now makes disk-tier tests deterministic, and the expected property count matches the actual manifest. The latest code also extends layer end time through its final clip and uses that duration for nested preview and export.


## User issue sweep: 2026-12-05

- Preview proxy selection previously ignored requested raster size. A 960x540 proxy could be upscaled into a Full-resolution preview. Selection is now constrained to requests whose long edge is at most 960 pixels; export continues to bypass proxies.
- Marker and keyframe positions share the ruler's frame-to-x transform. Their artwork is centered on the calculated frame coordinate rather than placing its leading edge there.
- The export writer's pixel-buffer rasterization is covered by an asymmetric four-corner pixel-buffer test and an encoded-MP4 decode-back test. Simulator results are required before this boundary is considered verified; a portrait/landscape source fixture is still needed to validate preferred-track transforms end to end.
- Timeline horizontal clip-body movement and trim handles use integer frame deltas. Leading/trailing trims now snap to nearby marker/clip boundaries and clamp to at least one frame.
- Splitting a media clip now places its right segment on a new layer with its own media identity, retains the shared source file, and records an in-session undo/redo snapshot. Undo history is not yet persisted across application relaunch.
- The layer-info column now supports vertical range selection with additive selection. Gesture behavior still requires physical-device review against ScrollView movement and row taps.
- The timeline ruler draws bounded visible ticks in Canvas instead of creating a SwiftUI view per tick; the cache strip reports memory/disk frame counts.
- The Render sheet no longer claims audio muxing is in development. The persistent render queue is implemented; background rendering while the app is suspended remains unsupported.


## Engine audit additions: 2026-12-05

The following are source-level findings from the test-flight branch. They are implementation boundaries, not claims about unobserved device runtime behavior.

- **3D and camera:** TimelineTransform is 2D-only. TimelineLayerSource.camera is declared, but the compositor returns no source image for .camera, and the inspected layer/composition models contain no camera projection or optical settings. A 3D conversion affordance must not be treated as a working 3D engine.
- **Auto Caption:** The Elements panel currently contains Null, Empty Group and Project. There is no end-to-end Whisper model/runtime, transcription job, timestamp-to-caption conversion or editable caption-track path. Keep Auto Caption unavailable until all stages and cancellation are tested.
- **Effect stack:** Built-in TimelineEffect and installed TimelinePackageEffect are stored and rendered through separate paths. Unified ordering across both kinds is not complete.
- **Animation:** Core timeline interpolation supports hold, linear and simple ease-in/ease-out/ease-in-out. Cubic Bezier temporal handles, spatial tangents and a full Graph Editor remain incomplete.
- **Temporal rendering:** Motion blur, frame blending and optical-flow retiming are not equivalent to the existing per-frame spatial filters. They require frame-history/future dependencies, evaluated transform samples, bounded frame access and explicit cache identity.
- **Interchange:** SVG import currently creates a basic point/path representation. Full SVG commands/styles/groups and layered PSD decoding are not implemented.
- **Audio analysis:** Multi-track audio scheduling/mixing is connected, but beat/transient analysis and generated markers are not implemented.
- **Verification:** Simulator CI can validate compilation and deterministic model/service tests, but cannot qualify Metal performance, memory pressure, touch gesture arbitration or A/V synchronization on iPhone X/A11 and iPhone 11 hardware.


## CI verification: 2026-12-05

The test-flight branch passed its iOS Simulator build and test workflow with 165 tests and zero failures.

### Orientation regression resolution

The asymmetric CGImage -> CVPixelBuffer -> encoded MP4 fixtures established that the CGImage pixel rows are already in the required upright order for this bitmap-context path. Applying a second vertical flip inverted the quadrants, so CompositionPixelBufferConverter intentionally draws without an additional Y flip. The pixel-buffer fixture and encoded-MP4 fixture now pass. Rotated source tracks are currently routed through AVAssetImageGenerator with appliesPreferredTrackTransform enabled; this preserves correctness while native NV12/Core Image transform equivalence remains a performance follow-up.

### Test-fixture corrections

- Proxy eligibility assertions now match the actual 960-pixel maximum proxy edge and do not expect Full quality to use a reduced-resolution proxy.
- The split-layer fixture no longer assumes a shape layer owns media clips.
- Render queue recovery creates the test's temporary root directory before writing a partial render file.
- Audio mux validation decodes PCM and verifies that a sample range covers the midpoint of the output, avoiding assumptions about compressed packet grouping.

### Remaining diagnostic

One simulator test emits an ImageIO file-open diagnostic for a precomposition frame-cache JPEG that does not yet exist. The suite passes, but the cache-miss path should be inspected to avoid unnecessary ImageIO errors and verify that concurrent cache invalidation cannot race with reads.

## Proactive memory management implementation

- Added a shared Dispatch memory-pressure source for warning and critical events. The UIKit `didReceiveMemoryWarningNotification` path remains active and still invokes the existing full workspace teardown.
- Warning events cancel speculative cache prefetch, apply reduced live budgets, trim PreviewFrameCache and DecodedFrameCache using tracked access order, reduce the Metal texture-pool ceiling and invoke the existing preview-quality pressure reduction without cancelling foreground playback. Critical events use the existing full teardown path.
- PreviewFrameCache, DecodedFrameCache and MetalTexturePool now expose tracked occupancy and accept live budget updates. Device-class limits remain their fallback values.
- Settings displays available process memory and the combined tracked preview-frame, decoded-frame and Metal-pool footprint. Manual preview purge and all-cache purge actions are available separately.
- CompositionExportService temporarily reduces the active editor's cache footprint before creating export resources, caps and registers its own frame cache/Metal pool with the shared monitor, and restores the editor's current live budgets in its defer path.
- A zero result from os_proc_available_memory() is treated as exhausted process headroom. Foreground activation refreshes budgets so warning-level reductions can recover when the app returns with sufficient headroom.
- RAM-only trimming preserves disk-cache metadata and in-flight disk-write identity. Full cache purge cancels and awaits outstanding preview-cache writes before deleting disk cache contents. Stale NSCache eviction records are pruned from LRU accounting.
- The final GitHub Actions iOS Simulator build and test passed 178 tests with 0 failures on commit f9779636. Real-device memory-pressure and peak-export profiling remain outstanding.

## 2026-12-06: animation, remapping, and audio automation validation

- The Graph Editor and time-remap UI/engine changes are implemented but require a fresh full Simulator build/test run.
- Frame Blend currently performs adjacent decoded-frame compositing in the video compositor; it is not optical flow and does not estimate motion.
- Time-remap preview prefetch retains the mapped source-frame window. Physical-device memory behavior and non-monotonic remap playback still require device validation.
- Audio gain automation is integrated into AVMutableAudioMix ramps. Signal-level gain, effect-graph and MP4 export regression tests are present; the current full Simulator run must revalidate them.
- Parametric EQ, reverb and delay are integrated through the shared AVAudioUnit effect graph for preview and offline export. Background export continuation remains unimplemented and requires physical-device lifecycle testing.


## Preview-Patch audit: 2026-12-07

The Preview-Patch branch adds bounded playback scheduling and regression coverage for overlapping visual layers. The current implementation deliberately uses one in-flight composition render during playback and allows two while paused/scrubbing. The pump replaces queued intermediate frames with the latest requested playhead frame. The playback driver samples the next CADisplayLink target timestamp; actual display cadence remains system-controlled.

The layer scheduler excludes segmented layers while the playhead is between their clips. The compositor still renders every active visual layer in deterministic track order and returns no new frame when a required visual source fails, rather than publishing an incomplete or raw-source substitute. Tests cover overlapping tracks, independent source-frame mapping, clip gaps, playback pump limits, disk-cache persistence and Auto quality hysteresis.

Project close now clears transient in-memory cache state while preserving project-scoped disk frames. Atomic writes already in progress are allowed to finish. This preserves reusable preview work across editor reopen; it does not make cache files durable user data, and iOS may evict the Caches directory.

Auto preview quality uses sustained foreground render-cost hysteresis: 30 slow samples to reduce resolution and 120 fast samples to recover. Background pre-render timing is excluded. The threshold policy is a heuristic and requires physical-device tuning.

Validation state at this audit:
- The Simulator workflow has been enabled for pushes to Preview-Patch.
- A Simulator run is in progress; no result is claimed until all jobs complete.
- An unsigned IPA workflow has been enabled for Preview-Patch and is queued.
- No physical iPhone XS/iPhone 11 profiling has been performed in this environment. Smoothness, dropped-frame rate, thermal behavior and 60 FPS are not device-verified.
- PR #4 remains based on main as required by AGENTS.md. Its branch history includes the test-flight baseline and GitHub reports a dirty merge state; do not merge or rewrite branch history as part of this preview patch.


### CI compile failure and correction: 2026-12-07

The first Preview-Patch Simulator run completed XcodeGen successfully and reached Swift compilation, then failed with exit code 65. The compiler identified a single source diagnostic in `CompositionPreviewFramePump.swift`: a stored-property initializer referenced the covariant `Self` type. The initializer now uses the concrete enclosing type. The next full Simulator run must verify this correction and reveal any subsequent compiler or test failures.


### Layer Transform panel API mismatch: 2026-12-07

The next Simulator build exposed an existing integration mismatch: EditorWorkspaceView supplied live-preview and cancel callbacks to LayerTransformPanel, but the panel initializer did not declare or consume them. The panel now accepts both callbacks, emits transform changes for live preview, and invokes the cancel callback before dismissal so the workspace restores the original transform. The following Simulator run must validate the full project and tests.


### Final-head regression test fixture correction: 2026-12-07

The final-head Simulator run compiled the app and generated the Xcode project, then failed while compiling the newly added visual-source classification test: its TimelineLayer fixture omitted the required trackIndex argument. The test fixture now supplies trackIndex 0. This is a test-only compile fix; rerun the full Simulator suite on the new head.


### Bounded synchronization in preview pump regression test: 2026-12-07

The active-frame coalescing scenario is folded into the existing playback-concurrency test. This exercises active-frame re-request and pending-frame replacement without introducing a separate asynchronous synchronization point.


## Preview pipeline follow-up

- Auto preview quality now evaluates a 24-sample rolling render-duration window. This tolerates occasional fast frames during overload and uses a slower recovery threshold to reduce quality oscillation. The selected quality tier is still bounded by thermal state and memory-pressure limits.
- Video preview decoding now retains up to three AVAssetReader sessions on devices at or below 4 GB physical memory and four on larger devices. It can skip forward up to 75 frames in an existing reader and retains recent decoded pixel buffers under a memory cost limit for short backward scrubs. Long/random seeks and cache evictions can still require reader recreation.
- Static shape and standard text raster caches were already present and content-addressed. The uncovered text case was enabled animators with no keyframes: they were rerasterized on every frame despite producing a static result. Those outputs now use a content-addressed cache; keyframed text animation remains frame-specific.
- AVFoundation reader-session and backward-scrub behavior still needs fixture-backed automated tests and physical-device profiling. The current test workflow can compile and run XCTest on an iOS Simulator, but it cannot establish real-device presentation jitter.
- Part B (Metal-backed presentation, producer/consumer buffering, project-rate display scheduling, persistent per-layer dirty textures, direction-aware prefetch and distinct scrub/playback schedulers) remains unimplemented and requires a separate design and verification pass.


- Persistent disk-cache settings now apply consistently to media and precomposition frames. Staged writes use unique temporary files and a generation check before atomic promotion, so disabling the setting cancels writes that have not yet been committed while preserving older disk cache files.
- The nearest-precomposition-frame index previously retained disk-only frame numbers after disk caching was disabled. The index is now rebuilt from resident memory frames and disk entries are lazily re-indexed after re-enabling; cache-coverage refresh generations prevent stale asynchronous scans from overwriting newer UI state.
- A generated AVAssetWriter fixture now exercises the backward-scrub decoded-frame cache. An AVAssetWriter-based end-to-end backward-scrub fixture proved unreliable because the simulator intermittently rejected pixel-buffer appends while the writer input reported not-ready. The frame-ring data structure now has deterministic unit coverage; a stable AVAssetReader integration fixture, session-eviction tests, long-skip tests and physical-device memory/jitter verification remain outstanding.


- Routine scrub and seek cancellation previously called the decoder's full cancelAll(), destroying reader sessions and recent decoded frames on every movement. The compositor now cancels the render request without flushing decoder state; explicit memory-pressure, background and purge paths still release it. This was necessary for the new backward-frame cache to have any effect during real editor scrubbing.
- The decoded-frame cache is now an explicit LRU ring with hard frame-count and byte budgets (24 frames / 64 MiB on devices at or below 4 GB RAM; 48 frames / 128 MiB on larger devices). The transformed-image-generator cache has separate memory-aware limits.
