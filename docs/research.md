# Research: After Effects FFX, AEP, Parsing, and Conversion

This is the central research log for Flow's After Effects interchange work. Add sample-specific observations, format discoveries, parser behavior, conversion mappings, test results, and open questions here. Preserve evidence and distinguish observation from inference.

## 1. Research objectives

Flow aims to understand and selectively convert After Effects preset and project data into its own editable composition and effect model.

Research areas:
- FFX preset container structure and variants.
- Binary record boundaries, byte order, field types, and version differences.
- Effect/property identification and value decoding.
- Keyframe timing, values, interpolation, spatial data, and temporal metadata.
- AEP project container and internal structure.
- Relationship between presets, effects, compositions, footage, plugins, and external dependencies.
- Conversion into a stable Flow intermediate representation.
- Renderability and approximation of converted effects.
- Round-trip fidelity, unsupported-feature reporting, and compatibility testing.

## 2. Evidence rules

For every sample:
- Record the original filename, source/provenance, acquisition date, and cryptographic hash.
- Preserve the original bytes; never edit the only copy.
- Record parser version/commit and exact command or test used.
- Separate raw observations, decoded values, semantic interpretations, and hypotheses.
- Record offsets, lengths, byte order, record identifiers, and confidence when applicable.
- Keep a regression fixture for each confirmed format behavior when redistribution is permitted.
- Do not publish copyrighted presets, project files, footage, fonts, or other bundled assets.

Never generalize one sample's layout to all versions or all files without corroborating samples.

## 3. FFX: current working observations

Prior parser work in this project context identified RIFF/RIFX-style container handling and a FaFx-related form as useful areas to inspect. Big-endian handling was part of that investigation. Treat these as working observations to verify against each actual sample, not a complete public format specification.

For every FFX sample, determine:
- Whether the file begins with a recognized container signature.
- Whether declared container sizes match the actual file length.
- Whether nested chunks/records exist and how their boundaries are encoded.
- Whether byte order is big-endian, little-endian, or varies by field/container.
- Whether the file contains version or class identifiers.
- How property names/identifiers map to effect parameters.
- How static values differ from animated properties.
- How keyframe times and values are represented.
- Whether interpolation, temporal handles, spatial handles, or roving metadata are present.
- Which records are unknown, duplicated, optional, or version-specific.

Do not hard-code assumptions about record order, fixed offsets, or a single FFX variant without fixture evidence.

## 4. Keyframe and property decoding

For each animated property, preserve as much source information as possible:

- Property identity and hierarchy.
- Value type and dimensionality.
- Static/default value.
- Keyframe time and timebase.
- Keyframe value.
- Incoming/outgoing interpolation type.
- Temporal ease/handle information.
- Spatial tangents and continuity/auto-Bezier flags where present.
- Hold/discrete behavior.
- Units, coordinate space, and color space where known.
- Unknown metadata and original raw representation.

The parser should not convert an unknown value into a guessed unit or silently discard metadata. Preserve raw fields and report incomplete interpretation.

## 5. AEP project research

AEP is a project format and must be investigated independently from FFX preset parsing. Do not assume an AEP file is a RIFF container, a sequence of FFX records, or safely decodable using the preset parser.

Research questions:
- What container, compression, and version markers are present?
- Are there nested binary structures or serialized object graphs?
- How are compositions, layers, footage references, effects, and keyframes represented?
- How are plugins, expressions, fonts, color settings, and external assets referenced?
- What project data is portable versus environment-dependent?
- How do versions affect compatibility?
- Can metadata be inspected without reconstructing the complete project?
- Which structures can be converted safely, and which require a native After Effects environment?

Only claim support for structures confirmed by repeatable tests. Preserve unknown blocks and external dependency references when feasible.

## 6. Intermediate representation

Do not map source bytes directly into renderer-specific code. Define a versioned Flow intermediate representation (IR) between parsing and rendering.

Potential IR entities:
- Project and composition metadata.
- Layer hierarchy and ordering.
- Source asset references.
- Typed properties and values.
- Transform data and coordinate spaces.
- Keyframes and interpolation metadata.
- Effect instances and parameter schemas.
- Masks, shapes, text, audio, and camera data.
- External dependencies and plugin identifiers.
- Unsupported-feature diagnostics and source provenance.

The IR must represent unsupported or partially understood source data without pretending it is editable or renderable.

## 7. Conversion pipeline

Recommended logical stages:

1. **Input validation:** size limits, file signature, safe path handling, and malformed-input rejection.
2. **Container parsing:** decode byte-level structure and preserve raw records.
3. **Semantic decoding:** identify properties, effects, values, and animation metadata.
4. **Normalization:** convert known data into typed, unit-aware IR fields.
5. **Capability analysis:** classify each feature as supported, partial, approximated, unsupported, or unknown.
6. **Flow mapping:** map supported IR features to native project/effect models.
7. **Effect resolution:** resolve effect implementations and dependencies.
8. **Preview/render:** evaluate the mapped composition using Flow's renderer.
9. **Diagnostics:** report dropped, approximated, unresolved, and preserved data.
10. **Serialization:** write Flow project data with a versioned schema.

Parsing success is not conversion success. Conversion success is not rendering parity.

## 8. Effect implementation and rendering

A parsed After Effects effect does not automatically have an equivalent GLSL implementation.

For each effect, document:
- Source effect identity and version.
- Parameter schema, defaults, units, ranges, and animation support.
- Input/output assumptions.
- Color-space and alpha behavior.
- Time dependency and frame-history requirements.
- CPU/GPU implementation availability.
- Pass count, intermediate formats, precision, and memory requirements.
- Known differences from the source application.
- Test images and numerical/visual comparison method.

Keep effect metadata, evaluation, and rendering implementation separate. A multipass shader graph may be suitable for some effects, while others require temporal buffers, CPU processing, external dependencies, or cannot be reproduced faithfully.

## 9. Validation strategy

- Maintain a fixture corpus with hashes and provenance.
- Test valid files, truncated files, corrupt sizes, unknown chunks, duplicate records, and oversized inputs.
- Test endianness and version differences explicitly.
- Test static and animated values.
- Test keyframe timing, interpolation, and spatial metadata.
- Test parser determinism and resource limits.
- Test round-trip behavior for formats Flow writes itself.
- Compare converted results against known reference output where legally and technically possible.
- Record visual differences and unsupported features; do not describe approximations as exact parity.

## 10. Research log template

For each investigation, add:

### [Date] Short finding title

- **Question:**
- **Samples:** filenames and hashes.
- **Method:** tool, parser version, and exact test.
- **Observation:** directly measured facts.
- **Interpretation:** semantic meaning and confidence.
- **Alternatives:** other plausible explanations.
- **Result:** confirmed, partial, rejected, or inconclusive.
- **Regression coverage:** fixture/test identifiers.
- **Open questions:**
- **Next action:**

## 11. Open questions

- Which FFX signatures and variants are confirmed by the current sample corpus?
- Which property types and effect identifiers have stable mappings?
- Which keyframe interpolation variants have been decoded and tested?
- What is the actual AEP container structure across supported versions?
- Which AEP data can be inspected without a complete project decoder?
- What IR schema best represents partial conversion and source provenance?
- Which effects can be implemented with acceptable visual fidelity?
- What external dependencies must be reported or resolved?
- What legal and licensing constraints apply to test fixtures and compatibility work?

## 12. Support claims

Publish a compatibility statement only when backed by fixtures and tests. Use explicit categories:
- Parsed: structure was decoded.
- Interpreted: semantic meaning is understood.
- Converted: mapped into Flow's project model.
- Editable: represented by functional Flow controls.
- Renderable: Flow can produce output for the feature.
- Validated: output has been tested against a defined reference.

Do not use a single vague label such as "FFX supported" or "AEP supported" when support differs by feature or version.


## After Effects transforms and Twixtor research (2026-12-04)

### After Effects 3D layer model

Adobe's current 3D layer documentation describes a 3D layer as a 2D plane with additional Z components for Position, Anchor Point and Scale, plus Orientation, X Rotation, Y Rotation and Z Rotation. Geometry Options and Material Options are additional controls for supported shape/text layers. A 3D layer is viewed through the active camera; layers can be transformed in local, world or view axis space. Orientation is an angular destination and interpolates toward the shortest/direct orientation, while independent axis rotations preserve explicit rotation travel and can accumulate multiple turns. Preserve both representations rather than collapsing Orientation into Euler rotations. Converting back to 2D in AE discards the extra 3D values, so Flow should avoid destructive conversion and preserve dormant 3D data.

Sources: https://helpx.adobe.com/after-effects/desktop/work-with-layers/3d-layers/3d-layers.html ; https://helpx.adobe.com/after-effects/desktop/work-with-layers/layer-properties/layer-properties.html

### Twixtor Pro feature model

RE:Vision's product pages describe retiming, frame-by-frame keyframable control, frame-rate conversion, motion-blur compensation, cut/segment marking, dark-image enhancement, interlaced processing, audio remapping, foreground/background separation, and imported motion vectors. Twixtor Pro adds layered tracking using matte separation, tracking guidance/points, and separate motion sensitivity for the main/background layer. Public release notes and manuals expose control families including Display, GPU Settings, Draw Geom, 360 Video, Alt Motion Source, Mark Segments, Input Fields/Frame Rate, Motion Vectors, Image Prep, Track RGB+A, Time Remap Mode, Frame Interp, Warping, Motion Blur Compensation, Main_BG Layer Settings, FG settings, Track Points, Motion Sensitivity, Smart Blend, Alt Color Source, Input FPS is Output FPS, memory/cache controls, and Mask for BG. Exact option availability varies by plugin version and host; keep the schema versioned and host-independent.

Twixtor is a proprietary temporal motion-estimation and warping system. Flow can implement a native retiming effect with matching conceptual controls and its own optical-flow pipeline, but must not represent a basic Metal image filter as equivalent to Twixtor Pro. Motion vectors require adjacent source frames and temporal processing, so this feature belongs in the clip/time-remap pipeline rather than the ordinary single-frame spatial shader stack.

Sources: https://revisionfx.com/products/twixtor/motion/ ; https://revisionfx.com/products/twixtor/pricing/ ; https://revisionfx.com/products/twixtor/after-effects/release-notes/ ; https://revisionfx.com/products/twixtor/premiere-pro/release-notes/ ; https://manualzilla.com/doc/5703977/twixtor-users--guide

## Effect architecture research: After Effects and Alight Motion (2026-12-04)

### After Effects public effect SDK

The public After Effects SDK describes a host-driven plug-in contract. After Effects calls a single effect entry point with a command selector, host state, parameter definitions/current values, and an output surface. The host asks the effect to perform setup, declare parameters, render, and handle lifecycle or interaction selectors. Flow should retain this separation: the app owns effect lifecycle, parameter evaluation, scheduling, caching and output publication; an effect implementation receives a bounded render context and returns a frame result.

After Effects parameters are typed value streams, not just UI sliders. The SDK documents float sliders, angles, checkboxes, colours, popups, layer references, paths, 3D points, groups and arbitrary data. The host provides parameter values at the render time and handles parameter interpolation. Stable parameter IDs allow an effect to reorder or extend its UI without breaking existing projects. This suggests that Flow's next manifest revision should add stable parameter IDs, typed controls and keyframe-aware parameter streams. ABI v1 currently supports up to 32 scalar Float32 parameters, so it is a deliberately narrower first contract.

After Effects also makes rendering capabilities explicit. Effects can declare GPU support and multi-frame thread safety; concurrent rendering requires the effect to be safe across threads. Its Compute Cache is designed to share expensive derived data across render threads. Flow should keep package kernels stateless per frame where possible, put shared immutable resources in the renderer cache, key cached output by all render-affecting inputs, and only advertise concurrent rendering when package/runtime ownership is proven safe.

Sources:
- https://ae-plugins.docsforadobe.dev/effect-basics/entry-point/
- https://ae-plugins.docsforadobe.dev/effect-basics/command-selectors/
- https://ae-plugins.docsforadobe.dev/effect-basics/parameters/
- https://ae-plugins.docsforadobe.dev/effect-basics/PF_ParamDef/
- https://ae-plugins.docsforadobe.dev/effect-details/multi-frame-rendering-in-ae/

### Alight Motion public effect workflow

Alight Motion publicly documents a catalogue of more than one hundred effects, with individual guides accessible from the effect's own UI. Its help material documents copying either one effect or a complete effect stack between layers. The public catalogue spans spatial blur/distortion, colour correction, stylization, masks/mattes, geometry, text/path effects and temporal effects. This is evidence for a discoverable catalogue, effect-specific controls/help, and reusable effect stacks. It does not expose Alight Motion's internal shader language, plugin ABI, packaging format or renderer implementation; Flow must not claim knowledge of those internals.

Sources:
- https://support.alightmotion.com/hc/en-us/articles/10536991943569-Effects-Guide
- https://guide.alightmotion.com/effects/
- https://support.alightmotion.com/hc/en-us/articles/13725250940689-How-do-I-copy-and-paste-effects

### Flow decisions

- Keep each effect implementation isolated in its own .floweffect package with effects.json metadata and a Metal shader.
- Bundle built-in packages under FlowEffects; XcodeGen copies them into the app bundle. The app validates and installs changed versions into Application Support and compiles each package into an isolated MTLLibrary on first load.
- Keep parameter metadata, UI generation, package resolution and shader execution separate. Adding a package must not require a new Swift enum case, catalogue switch, renderer switch or custom SwiftUI control.
- Preserve stable effect IDs and package versions in projects. Parameter IDs/order must be treated as schema compatibility data; parameter reordering requires a migration or a new package version.
- Continue to use Flow's timeline frame as the render-time input. Keyframe evaluation should happen in the host before parameter packing, not inside a stateless spatial shader.
- Future manifest work: typed float/angle/toggle/colour/enum/point/vector controls, parameter grouping, keyframe capability metadata, effect preview/help metadata, stable parameter IDs, and a versioned ABI with explicit colour/alpha semantics.
- Future renderer work: one interleaved effect-instance stack, effect copy/paste for both built-in and package effects, deterministic cache identity, explicit temporal/multipass capabilities, cancellation and concurrency declarations.
- Security constraint: Metal packages are executable code. Manifest validation is not a sandbox. Before distributing third-party packages, add signing, publisher identity, trust prompts and a clear update/rollback policy.


## Effect host behavior and animation research (2026-12-04)

### After Effects SmartFX and render planning

Adobe's SmartFX contract divides an effect into a pre-render phase and a render phase. During pre-render, the effect declares the input pixel region it needs and the output extent it can produce. This allows the host to avoid processing unrelated pixels and to allocate/copy buffers using known bounds. A blur's input requirement expands beyond the requested output region by its sampling radius. Adobe's effect catalogue separately reports GPU acceleration, multi-frame rendering support and supported bit depths for each effect; these are independent capabilities, not one generic "GPU effect" flag.

Flow's ABI v1 intentionally uses fixed-size input/output textures and does not yet express region-of-interest expansion or output-bound changes. Do not silently run large-radius blur, displacement or glow effects against cropped input and claim correct edge results. ABI v2 should add declarative input expansion, output bounds, edge sampling policy and capability flags. The host must plan those bounds before dispatch, then provide only the declared input region.

Sources:
- https://ae-plugins.docsforadobe.dev/smartfx/smartfx/
- https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/effects-and-animation-presets/effect-list.html
- https://ae-plugins.docsforadobe.dev/effect-basics/parameters/
- https://ae-plugins.docsforadobe.dev/effect-details/multi-frame-rendering-in-ae/

### Alight Motion keyframes, effect stacks and performance

Alight Motion's official App Store description states that it offers 160+ effect building blocks and keyframe animation for all settings. Its Help Center documents copying either one effect or an entire effect stack between layers. Its effect guide lists more than one hundred effects with individual guides, and its performance guide warns that concurrently applying expensive effects across many layers can reduce preview performance; larger blur/radius/strength values can increase the cost. Layer visibility can be used to reduce rendering work.

These are user-facing capabilities, not evidence of Alight Motion's private shader or plug-in implementation. The public sources do not define its package format, shader language, renderer graph or plug-in ABI.

Sources:
- https://apps.apple.com/ng/app/alight-motion/id1459833443
- https://support.alightmotion.com/hc/en-us/articles/10536991943569-Effects-Guide
- https://support.alightmotion.com/hc/en-us/articles/13725250940689-How-do-I-copy-and-paste-effects
- https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves
- https://support.alightmotion.com/hc/en-us/articles/10537513451793-Performance-Guide
- https://guide.alightmotion.com/effects/

### Flow implementation decisions

- Every manifest parameter is animatable by default unless explicitly marked otherwise. Parameter animation is evaluated by the host at the requested composition frame before ABI packing.
- Each effect instance owns its own parameter keyframes and interpolation. Duplicating an effect duplicates its parameter state and keyframes without sharing mutable state.
- Effects must live in one ordered per-layer stack. Users can insert, duplicate, reorder, copy and paste any package effect without separating built-ins from imported packages.
- The render graph must declare the source region needed by each effect. Blur radius, glow spread and displacement bounds must influence upstream sampling and cache identity.
- Future manifests should describe cost-sensitive controls and runtime capabilities (Metal support, supported pixel formats/precision, temporal dependencies, deterministic behavior and safe concurrent execution). A package must not claim a capability that the runtime has not verified.
- Package UI should be generated from manifest metadata, expose per-parameter keyframe controls, and show a useful performance warning for high-cost settings rather than silently degrading quality.


## 3.1 Public effect parameter contracts and authoring requirements (2026-12-04)

### After Effects parameter model

The After Effects SDK describes parameters as time-varying streams and exposes effect-specific parameter definitions. Its public parameter types include layer references, float sliders, angles, checkboxes, colours, points, pop-ups, arbitrary data, paths, parameter groups, buttons and 3D points. The host supplies the value at the requested time and manages interpolation. There is no single global parameter list or universal set of parameter names shared by all effects. The correct compatibility target is the exact parameter definition for the individual effect being recreated, not a generic AE-wide schema.

SmartFX uses a pre-render phase to declare required input pixels and output bounds, followed by a render phase that can only access the checked-out inputs. Incorrect bounds can cause missing pixels or wasted cache/memory. Multi-Frame Rendering is independent of GPU support and requires thread-safe render behavior. Shared mutable state, static caches and unsynchronized sequence data are not safe to assume.

### Alight Motion public parameter examples

The official guide provides individual effect descriptions and property tables. The public Brightness / Contrast guide uses the exact labels **Brightness** and **Contrast** with ranges -100% to +100% and -100% to +300%, both defaulting to +0%. The Motion Blur guide exposes **Tune** (0 to 4, default 1) and toggles **Position**, **Scale**, and **Angle** (default On). Soft Glow exposes **Diffusion**, **Brightness**, **Contrast**, **Highlights**, **Color**, **Blend**, **Alpha**, and **Outer Glow**, each with its own public defaults and ranges. These are per-effect contracts, not aliases for Flow's existing Core Image parameters.

Alight Motion also exposes a large catalogue, effect-specific guides, effect copy/paste and full-stack reuse. Its official help article describes Extract Audio as a video-layer action that creates a separate audio layer; this confirms the user-facing behavior now implemented in Flow. Its font help recommends TTF import, which is supported by Flow's TTF/OTF/TTC library.

### Decisions and gaps for the next effects phase

- Match public parameter display labels, units, defaults and ranges per effect. Preserve exact capitalization, punctuation and ordering as documented for that effect.
- Do not pretend AE and Alight Motion have one shared internal plugin format. Flow packages remain its own format, while adopting the documented host behaviors that are useful.
- Split stable parameter machine keys from display labels. A future manifest version must add typed controls (float, angle, toggle, colour, point, enum, layer reference, path, group and button).
- Keep one interleaved ordered stack for built-in and imported effects. Each instance owns values and keyframes; copy/paste duplicates the complete instance.
- Evaluate parameter keyframes in the host before shader dispatch. Spatial shaders should remain deterministic and stateless.
- ABI v2 must plan input regions and output bounds before rendering, including blur/glow expansion and displacement limits.
- GPU support, temporal dependencies, deterministic output and concurrent-frame safety must be declared independently. Never infer one capability from another.
- The current seven built-in effects still have a legacy Swift enum and CPU fallback path. The next effects milestone must remove that registry and use package discovery as the single source of truth; adding a new effect must not require Swift source changes.


### Additional verified Alight Motion workflows

- The official Effects Guide describes more than one hundred effects and exposes effect-specific guides from the in-app effect browser. Flow should therefore show each plugin's description and a Guide/Documentation action, rather than relying on generic names alone.
- The official copy/paste workflow supports copying one effect or an entire ordered effect stack. Flow's implementation should duplicate parameter values, keyframes, enabled state, package version and ordering, not only the shader ID.
- The official Extract Audio action creates a separate audio layer from a selected video layer. Flow's implementation now follows this user-facing behavior, while retaining the video layer and muting its audio to avoid duplicate playback.
- The official custom-font guidance recommends TTF files. Flow supports TTF plus OTF/TTC and stores imported files in app-owned storage.
- Alight Motion's iOS performance guidance recommends matching source media to composition resolution/frame rate and limiting heavy effects such as large blur, glow and shadow values across many active layers. It notes iOS automatically manages preview resolution. Flow's Auto preview strategy should therefore be measured by frame time and thermal state, not a fixed "iPhone 11 = X fps" assumption.

Primary references:
- https://guide.alightmotion.com/effects/
- https://support.alightmotion.com/hc/en-us/articles/10536991943569-Effects-Guide
- https://support.alightmotion.com/hc/en-us/articles/13725250940689-How-do-I-copy-and-paste-effects
- https://support.alightmotion.com/hc/en-us/articles/13398462602257-How-do-I-extract-audio-from-a-video-layer
- https://support.alightmotion.com/hc/en-us/articles/10536992041617-How-do-I-import-my-own-fonts
- https://support.alightmotion.com/hc/en-us/articles/10537513451793-Performance-Guide
- https://guide.alightmotion.com/effects/brightness-contrast
- https://guide.alightmotion.com/effects/motion-blur
- https://guide.alightmotion.com/effects/soft-glow
- https://guide.alightmotion.com/effects/light-glow


## 2026-12-05: Effect property and rendering parity research

### Public effect controls

- **Radial Blur**: Adobe documents Amount, Center and Type (Spin/Zoom). Spin Amount is degrees; Zoom Amount controls blur length. Adobe's documented antialiasing is tied to layer quality (Draft/Best), not a Low/Medium/High effect parameter. Flow exposes Low/Medium/High as a deliberate quality extension with 8/16/32 radial samples.
- **Gaussian Blur**: Repeat Edge Pixels means sampling outside the layer with the nearest edge pixel; when disabled, out-of-bounds samples are zero. The shader must include those zero samples in the blur normalization instead of dropping them.
- **Invert**: Channel includes RGB/Red/Green/Blue, HLS/Hue/Lightness/Saturation, YIQ/Luminance/In Phase Chrominance/Quadrature Chrominance, and Alpha. Blend With Original is effect transparency: 0% is full effect and 100% is original only.
- **Glow**: the public controls include Glow Based On, Glow Threshold, Glow Radius, Glow Intensity, Composite Original, Glow Operation, Glow Colors, Color Looping, Color Loops, Color Phase, A & B Midpoint, Color A, Color B and Glow Dimensions. Flow currently implements the main controls and a subset of Glow Operation modes; arbitrary maps and full color-loop behavior remain open.
- **Hue/Saturation**: Channel Control includes Master and individual color ranges; Master Hue/Saturation/Lightness and Colorize Hue/Saturation/Lightness are separate property groups. The current implementation still lacks selectable per-color ranges and range graph editing.

### Observed community behavior

- Adobe Community's Hue/Saturation discussions confirm Channel Control is a stateful dropdown that changes which range's Saturation/Lightness controls are active; users also report the Channel Range graph as an editable range control. Flow should model channel selection and per-channel controls as distinct stable parameter keys, not one opaque arbitrary-data blob.
- Community examples confirm the practical distinction between Radial Blur Spin and Zoom, with Center controlling the radial origin and Amount controlling degree/length.

### References

- Adobe, Blur & Sharpen effects: https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/blur-sharpen-effects.html
- Adobe, Channel effects / Invert: https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/channel-effects.html
- Adobe, Stylize effects / Glow: https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/stylize-effects.html
- Adobe, archived After Effects reference with Hue/Saturation controls: https://helpx.adobe.com/archive/en/after-effects/cc/2015/after_effects_reference.pdf
- Adobe Community, Hue/Saturation Channel Control discussion: https://community.adobe.com/questions-534/hue-saturation-missing-functionality-314139
- Adobe Community, Hue/Saturation Channel Range interaction: https://community.adobe.com/bug-reports-528/hue-saturation-channel-range-does-not-clicable-1216415
- Adobe Community, Radial Blur Center/Amount/Spin discussion: https://community.adobe.com/questions-712/radial-blur-problem-1063532

These sources establish public-facing controls and observed workflows. They do not provide Adobe's proprietary shader implementation or pixel-exact reference output. Flow's kernels are independent implementations and must be validated against legally available reference renders before claiming render parity.

The Gaussian Blur shader now includes the weight of out-of-bounds taps while leaving their sample contribution at zero when Repeat Edge Pixels is disabled. When enabled, it clamps each sample to the nearest edge pixel. This matches Adobe's documented edge-sampling semantics.


## 12. Engine architecture research: After Effects and Alight Motion

Research is used to derive Flow-native contracts. It is not a requirement to reproduce either application's internal implementation or proprietary assets.

### 12.1 After Effects effect lifecycle and render planning

Adobe's effect SDK models parameters as time-varying streams. Public parameter types include sliders, angles, points, colours, paths and layer inputs; interpolation and parameter management are host responsibilities. Flow's typed package ABI is the correct direction, but legacy built-in effects still need migration into the same instance/parameter/evaluation model.

SmartFX separates render planning from pixel execution. The pre-render stage declares required source inputs/regions and output bounds; the render stage may access only inputs checked out during pre-render. This is a useful design for Flow's future blur, glow, displacement, mask and temporal effects: each effect must declare input expansion, output bounds and temporal dependencies before execution. Flow must retain strict bounds and cancellation validation.

After Effects Multi-Frame Rendering requires render selectors and shared state to be thread-safe. Adobe specifically warns against unsynchronized global/static state and mutable per-instance data in concurrent render calls. Flow should keep effect evaluation immutable per frame, use explicit render contexts, and share only synchronized or immutable compiled resources.

### 12.2 Alight Motion feature and interaction references

Alight Motion's public product material describes keyframe animation, camera control, hierarchical parenting, advanced easing, video/image/text/graphics layers, a large effect library, masking groups, blending, chroma/luma keying and vector illustration. Its public effect catalogue demonstrates that effects are individual tools with effect-specific parameters rather than generic sliders.

Its performance guide recommends matching source media resolution/frame rate to the project, avoiding unnecessary 4K workloads, limiting expensive blur/glow/shadow stacks, and hiding layers that are not needed during editing. Flow's proxy and adaptive preview strategy should therefore remain separate from final render quality and should never substitute proxies in export.

### 12.3 Flow capability audit: confirmed implementation boundaries

The current model has a 2D TimelineTransform containing anchor X/Y, position X/Y, scale X/Y, rotation and opacity. It does not yet represent 3D position, orientation, independent axis rotations, camera projection or camera optics.

TimelineLayerSource.camera exists in the Codable layer-source enum, but the compositor's source-image switch returns no image for .camera; there is no camera model in the inspected TimelineLayer or TimelineComposition data structures. The Elements panel currently offers Null, Empty Group and Project, not a functional camera or Auto Caption tool. Camera/3D controls must not be presented as operational until a real camera/3D evaluation path is connected to preview and export.

Null and group layers are non-raster control/organization nodes. Their usefulness depends on hierarchy and inherited transform semantics, not on producing a source image. Adjustment layers already apply their effect stack to the accumulated lower-layer composite. These semantics should be retained when the render graph is generalized.

The current built-in effect enum contains seven legacy effects. Installed .floweffect packages have a separate typed-parameter path and per-layer package stack. The task ledger already identifies merging built-in and package effects into one ordered stack as unfinished. The current graph evaluator supports hold, linear and simple ease curves; cubic Bezier handles and spatial tangents are not yet represented by the core keyframe model.

Auto Caption, Whisper transcription, beat detection, editable masks, full SVG parsing, layered PSD import, temporal motion blur, frame blending and optical-flow retiming remain planned engine work. They must not be surfaced as functional controls before their complete execution paths exist.

### 12.4 Design decisions derived from the references

- Keep project/composition/layer/property/effect/renderer/render-queue concepts separate.
- Model every animatable property as a typed, frame-addressed stream with explicit interpolation and units.
- Keep effect metadata, parameter evaluation, render planning and GPU execution separate.
- Make temporal dependencies and output bounds explicit; never disguise a temporal effect as a static image filter.
- Make cache identity include every render-affecting property, source fingerprint, temporal dependency and renderer contract.
- Require thread-safe immutable render inputs, bounded resource pools, cancellation and deterministic output.
- Preserve preview/export parity; preview proxies and reduced preview resolution must never leak into final export.
- Gate UI affordances on actual engine capability and test coverage.

### 12.5 References

- Adobe After Effects SDK: Parameters — https://ae-plugins.docsforadobe.dev/effect-basics/parameters/
- Adobe After Effects SDK: PF_ParamDef — https://ae-plugins.docsforadobe.dev/effect-basics/PF_ParamDef/
- Adobe After Effects SDK: SmartFX — https://ae-plugins.docsforadobe.dev/smartfx/smartfx/
- Adobe After Effects SDK: Multi-Frame Rendering — https://ae-plugins.docsforadobe.dev/effect-details/multi-frame-rendering-in-ae/
- Adobe After Effects developer overview — https://developer.adobe.com/after-effects/
- Alight Motion feature overview — https://alightmotion.com/
- Alight Motion effects catalogue — https://guide.alightmotion.com/effects/
- Alight Motion performance guide — https://support.alightmotion.com/hc/en-us/articles/10537513451793-Performance-Guide


### 12.6 Orientation and decode validation

The 2026-12-05 asymmetric fixtures showed that CGImage rows passed to the bitmap CGContext are already in the expected upright order for the export pixel-buffer path. A second vertical flip is incorrect for this input and is intentionally absent. The test suite validates both raw CVPixelBuffer quadrant placement and the encoded MP4 frame after AVAssetReader decodes it.

For source tracks with non-identity preferredTransform, the preview decoder currently uses AVAssetImageGenerator with appliesPreferredTrackTransform enabled. This is a correctness fallback, not the final high-performance NV12 path. The next optimization is to prove the equivalent Core Image transform with the same asymmetric rotated fixture, then remove the fallback only after parity tests pass.


## 12.7 Effect library documentation and decoded FFX evidence (2026-12-05)

### Official references reviewed

- Adobe SmartFX pre-render/render selectors: https://ae-plugins.docsforadobe.dev/smartfx/smartfx/
- Adobe multi-frame rendering guidance: https://ae-plugins.docsforadobe.dev/effect-details/multi-frame-rendering-in-ae/
- Adobe color correction reference (Curves, Levels, Color Balance and related controls): https://helpx.adobe.com/after-effects/desktop/adjust-colors/work-with-color-correction-effects/color-correction-effects.html
- Adobe Blur and Sharpen reference (Gaussian Blur, Directional Blur, Bilateral Blur, Radial Blur, Smart Blur, Unsharp Mask): https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/blur-sharpen-effects.html
- Adobe Distort reference (Displacement Map, Turbulent Displace and other distortion controls): https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/distort-effects.html
- Adobe Stylize reference (Cartoon, Find Edges, Mosaic and Posterize): https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/stylize-effects.html
- Adobe Time effects reference (Echo, Posterize Time and Time Displacement): https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/time-effects.html
- Adobe effect list, including multi-frame and GPU-support matrices: https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/effects-and-animation-presets/effect-list.html
- Archived After Effects effect reference for legacy controls including Tritone: https://helpx.adobe.com/archive/en/after-effects/cc/2015/after_effects_reference.pdf
- Metal Shading Language Specification: https://developer.apple.com/metal/Metal-Shading-Language-Specification.pdf

The SmartFX pre-render selector is the host model for region planning: the effect declares required input and output extents before pixel execution. Adobe's Echo and Time Displacement descriptions also confirm that time effects need source frames at other composition times, not static spatial filters.

### Parser provenance

- Parser: `ffx_parser_updated.py`
- Parser SHA-256: `11da30d0349300419aaf99084c426dcfc6c6e813e03667e460d8d78971f32766`
- The parser recognizes RIFF/RIFX-style containers and decodes effect records only where the expected record blocks exist. A parse error is retained as unsupported evidence, not guessed around.

### Decoded samples

| Sample | SHA-256 | Observed effects / parameters |
|---|---|---|
| `GE Chromatic CC.ffx` | `a05b40979bd0bdbb6c15bb2d25704a3c10f73872d67a6cf3116550fd34d245d7` | ADBE Sharpen; BCC Unsharp Mask Radius 12, Amount 6, Threshold 0 |
| `GE Quality CC.ffx` | `2213a26849fb74d4eac09a28facf3146fe5c88286a41780df852c86c5d8adcf0` | Sapphire Sharpen Amp 0.689, Edge Threshold 0.12, Small Detail Size 3; BCC Unsharp Mask Radius 11, Amount 6, Threshold 0; ADBE Hue/Saturation; S_Glow Threshold 0.5; S_Vignette Radius about 1.468 |
| `GE holly. Greenish CC.ffx` | `5e13f1b43af74dacb65dc6f6444c7095afa4ca73f6909fbbbe8581cd2ddcbcbd` | Sapphire/Boris color, sharpen, glow and vignette effects |
| `sonhei reverse real.ffx` | `7f1c96dc3d13ae1f0f7bc667e2929e5a91d99b53dfce0ac6b9aff595342d53e6` | Twixtor Pro Time Remap Mode 1, Frame Interp 3; S_BlurMoCurves Shutter Duration 1, Shutter Shift 0, Exposure Bias 0.5 |
| `SONHEI BUILDUP SHAKE.ffx` | `6406e971adc53e3d65ba7d63af1ce32fd96733e56860802c5b1ed0a9be73fc8b` | Twitch, Exposure and Sapphire Flicker controls |
| `sonhei main shake.ffx` | `52cc1fdbf0b3ffcb2e77b222c99b189e68d392cece13cbedeb80a6f3e608f7db` | Sapphire Shake and Flicker |
| `Nightstick's Aesthetic Twixtor 1.ffx` | `a027fccaef05b0882d1c45f3e63501441ddd1da8be1e774e7b37d99856a8e59e` | Twixtor Pro and transform data |
| `Nightstick's Zoom In.ffx` | `4cc479f6bea263518dc72c78438a17c01952d3c12540e935f51113e5db6c2b81` | Transform/scale data |

These values are observed in individual presets and are not universal effect defaults. Two other files did not expose the parser's expected effect-record block and remain unsupported inputs.

The decoded corpus does not contain matching effect instances for Curves, Levels, Color Balance, Tritone, Bilateral Blur, Directional Blur, Displacement Map, Turbulent/Fractal Noise, Mesh Warp, Find Edges, Mosaic, Posterize, Cartoon, Echo, Time Displacement or Posterize Time. The Adobe documentation confirms the controls and semantics, but it does not establish Flow package defaults. No manifests or guessed defaults were authored for those effects. Obtain matching decoded presets before authoring their manifests.

### ABI v2 render-plan/cache evidence

The ABI v2 render planner computes the input region and output bounds before GPU dispatch. Temporal frames are resolved and cached by project, composition, revision, layer, resolved frame, output dimensions and render-plan identity. The render-plan identity includes package identity/version, shader digest, source/input/output bounds, current frame, resolved temporal frames and layer references. The compositor effect-stack cache identity incorporates the installed package's render contract and shader digest. Missing temporal frames, missing layer IDs and dependency cycles are explicit render errors; no raw-source fallback is allowed.

## Audio effect research: After Effects and Alight Motion (2026-12-06)

### After Effects effect semantics

Adobe's official After Effects audio-effects reference identifies these Parametric EQ controls:
- Band Enabled
- Frequency (center frequency)
- Bandwidth
- Boost/Cut

The effect supports up to three bands. The official After Effects page describes these controls but does not publish numeric min/max ranges for them. Do not invent AE-specific numeric bounds in an interchange manifest.

Adobe's Reverb control names are Reverb Time, Diffusion, Decay, Brightness, Dry Out, and Wet Out. Adobe describes the semantics but does not publish numeric ranges on the referenced page.

Adobe's Delay control names are Delay Time, Delay Amount, Feedback, Dry Out, and Wet Out. The After Effects page likewise describes behavior without publishing numeric ranges.

### Alight Motion evidence

The official Alight Motion help center documents extracting audio from a video layer and an Audio Resampling setting. Its public Effects & Feature Guides index lists visual effects, but the retrieved official documentation does not establish an Alight Motion Parametric EQ, Reverb, or Delay effect chain. Do not claim those audio effects are Alight Motion parity.

### Native implementation contract

Flow will use AVAudioUnitEQ, AVAudioUnitReverb, and AVAudioUnitDelay as native DSP implementations. Their parameter limits are Apple Audio Unit implementation limits, not claimed After Effects/Alight Motion ranges:
- AVAudioUnitEQ filter frequency: 20 Hz through Nyquist (sampleRate / 2).
- AVAudioUnitEQ filter gain: -96 dB through +24 dB.
- AVAudioUnitEQ filter bandwidth: 0.05 through 5 octaves.
- AVAudioUnitDelay delayTime: 0 through 2 seconds.
- AVAudioUnitDelay wetDryMix: 0 through 100 percent.

Flow's manifest should expose the Adobe semantic names where meaningful, then clamp at the native AU boundary. Preserve source-format parameter values and distinguish native clamping from source-format compatibility. The available Adobe docs do not establish EQ/Reverb/Delay numeric ranges; a source-compatible manifest must not imply they do.

Sources:
- Adobe After Effects audio effects: https://helpx.adobe.com/after-effects/using/audio-effects.html
- Adobe current audio effects reference: https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/audio-effects.html
- Alight Motion official audio extraction: https://support.alightmotion.com/hc/en-us/articles/13398462602257-How-do-I-extract-audio-from-a-video-layer
- Alight Motion effects guides: https://support.alightmotion.com/hc/en-us/categories/10536777021713-Effects-Feature-Guides
- Apple AVAudioUnitEQ: https://developer.apple.com/documentation/avfaudio/avaudiouniteq
- Apple EQ frequency: https://developer.apple.com/documentation/avfaudio/avaudiouniteqfilterparameters/frequency
- Apple EQ gain: https://developer.apple.com/documentation/avfaudio/avaudiouniteqfilterparameters/gain
- Apple EQ bandwidth: https://developer.apple.com/documentation/avfaudio/avaudiouniteqfilterparameters/bandwidth
- Apple delay time: https://developer.apple.com/documentation/avfaudio/avaudiounitdelay/delaytime
- Apple delay wet/dry: https://developer.apple.com/documentation/avfaudio/avaudiounitdelay/wetdrymix

**Conclusion:** Use the Adobe names and control semantics as the user-facing reference, use Apple AU bounds only as runtime safety limits, and keep Alight Motion parity claims limited to documented audio extraction/resampling until further evidence exists.


## Keyframe and graph editor reference research (2026-12-07)

### After Effects Speed Graph

Adobe's official documentation confirms:
- The Value Graph plots property values; the Speed Graph plots their rate of change.
- Graph height represents speed. Raising/lowering a direction handle changes incoming/outgoing speed; horizontal movement changes influence.
- Incoming and outgoing handles can be controlled together or independently. Option/Alt-drag splits handles; joining them restores continuous behavior.
- Keyframe Velocity exposes numeric incoming/outgoing speed and influence, and Continuous locks both speeds together.
- Easy Ease sets zero speed and 33.33% influence at a keyframe.
- Roving spatial keyframes allow a handle's influence to span multiple keyframes.

Sources:
- https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/speed-between-keyframes/speed.html
- https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/animation-basics/animation-basics.html
- https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/animation-keyframes/editing-moving-copying-keyframes.html

### Alight Motion Curve Editor

Alight Motion's official help confirms:
- A curve is attached to each adjacent keyframe interval, not to the entire property track.
- X represents original project time within that interval; Y represents remapped animation progress.
- The user selects an interval by positioning the playhead between its two keyframes.
- Curves are edited by choosing presets or dragging two handles.
- Overshoot can be enabled to move handles outside the normal bounds.
- Copy Curve / Paste Curve and Paste Curve to All Keyframes apply to the selected property; other properties and layers remain unaffected.

Source:
- https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves

### Supplied visual references

- `docs/References/IMG_6314.jpeg` is the Speed Graph layout reference: full-width graph, explicit horizontal zero baseline, a red current-time indicator, selected direction handles, and compact zoom/fit/navigation controls.
- `docs/References/IMG_6315.jpeg` is the Curve Editor layout reference: square graph, normalized axes, white cubic handles, right-side two-column preset glyphs, and a bottom cubic-bezier readout with previous/next navigation.

These references describe interaction and layout behavior, not permission to copy proprietary artwork or code. Flow keeps its own theme and component styling.
