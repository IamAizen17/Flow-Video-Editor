# Testing

## Automated validation

The GitHub Actions Test Run workflow:
- Validates required repository files and the XcodeGen specification.
- Validates workflow YAML.
- Generates the Xcode project on a macOS runner.
- Builds and tests the iOS app on an available iPhone Simulator with code signing disabled.

## Current test coverage

- Project model defaults and blank-name fallback.
- Versioned project manifest writes.
- Migration from the legacy unwrapped project manifest format.
- Quarantine of unreadable manifests without blocking valid projects.
- Rejection of media paths that escape the project directory.
- Media import validation, supported-file copying, duplicate fingerprints and project-relative asset paths.
- Asynchronous media/precomposition cache reads and writes, output-variant isolation, nearest-frame lookup, transient memory-only source and composition frames, memory-only cache coverage, and preview/final Metal texture-format selection.
- Composition playback-clock operation without a selected source player.
- Timeline duration derived from composition/layer/clip ends, deterministic layer reordering with synchronized clip track indices, and frame-zero move clamping.
- Composition timeline scheduling, nested precomposition, matte and package-effect runtime behavior.

The latest successful full Simulator run executed 122 tests with zero failures on commit 22a4d76. It verified both external track-matte precomposition modes, nested audio scheduling, audio solo/hidden filtering, compositor rendering, Metal texture execution, cache variants, timeline cache-strip rendering and composition export. The current combined audit changes still require a fresh run. The eight earlier nested-audio failures were caused by a test fixture using a different UUID from its MediaAsset; that fixture was corrected. The current suite also covers preview content-mode selection and the shared center-locked timeline coordinate transform.

The compositor/cache signposts use the `PreviewPerformance` category and can be inspected in Instruments. Automated Simulator tests do not substitute for an Instruments trace on an iPhone X/A11 device.

## Manual validation still required

- iOS 17 minimum-deployment device layout and interaction review.
- Current iPhone hardware and iOS version playback review.
- iPad portrait and landscape layout review.
- Large media import and memory-pressure testing.


## Audio effects and automation regression coverage

- `TimelineAudioEffectRendererTests` exercises the shared offline AVAudioEngine effect graph and verifies that a Parametric EQ changes the rendered PCM signal, not merely that a non-empty file is produced.
- `TimelineAudioAutomationTests` checks fractional-frame Bezier evaluation and adaptive AVAudioMix ramp sampling, including non-finite curve probes and maximum ramp intervals.
- `TimelineTimeRemapRegressionTests` checks lower/upper source bounds, frame-blend behavior at the final source frame, clip visibility bounds, split keyframe rebasing and precomposition source-frame equivalence.
- Preview and export both use `TimelineAudioMixer`; preview assigns its AVMutableComposition and AVAudioMix to the synchronized audio player item, while export uses the same mixer before M4A mixdown and MP4 muxing.


## Editor workspace layout regression coverage

- `EditorWorkspaceLayoutMetricsTests` verifies the 40% timeline allocation, at least 30% preview-height reduction against the 19% baseline, compact landscape minimums, persisted-height clamping after resize, and finite geometry under invalid inputs.
- `TimelineViewportModelTests` verifies centred playback follow and that manual pan suspends follow until explicitly re-enabled.
- `TimelinePanelInteractionTests` verifies ruler-to-time mapping, frame-zero clamping and shared timeline coordinates.


## P0 workspace regression coverage

- `EditorWorkspaceLayoutMetricsTests` covers the 40% timeline allocation, the 30% preview-height reduction target, persisted-height clamping, short landscape geometry and finite layout inputs.
- `EditorPreviewCanvasMetricsTests` covers Fit/Fill/100% aspect geometry, pixel-to-point mapping, inset-aware fit size, zoom scaling, bounded pan and invalid input.
- `TimelineViewportModelTests` covers centred playback-follow and manual-pan suspension. Current simulator results and visual screenshots remain pending.


## Editor workspace UI screenshot suite

FlowEditorUITests/EditorWorkspaceScreenshotTests.swift launches a clean project and verifies that preview, transport, timeline header, timeline panel and bottom dock do not overlap. It captures empty, populated, playback and transform-inspector states in portrait and landscape. The simulator workflow runs the suite on available compact/standard iPhone, large iPhone and iPad destinations. Screenshots are retained as attachments in the uploaded FlowEditor-TestResults.xcresult artifact.


- Preview geometry also tests extreme display-scale, fit-scale and zoom inputs to ensure invalid or oversized values cannot create infinite canvas dimensions.


The UI assertions also verify that all editor regions remain inside the simulator window, the composition canvas is centred inside the preview, the playhead aligns with the ruler lane during playback, and layer selection survives opening the inspector and switching timeline modes.
