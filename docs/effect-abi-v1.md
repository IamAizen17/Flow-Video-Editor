# Flow Effect Package ABI v1

This document defines the clean-break Flow effect format. It is the first Flow ABI, not a compatibility revision of the retired Flow ABI.

## Package container

The public package extension is `.floweffect`. A package is a ZIP archive containing `manifest.json`, `shader.metal`, optional `preview.png`, and any declared resource files such as 3D LUTs. Archive paths must be relative, normalized, unique, and may not contain parent traversal. The archive reader must enforce compressed and expanded byte limits before extraction. Installation is staged and atomic.

The Swift manifest model is introduced in `FlowEffectPackageABI.swift`. Its schema and shader contract versions are both 1. The manifest's ordered `passes` list is the render graph. Each pass has a unique ID, entry point, and scale in [1/16, 1]. The first pass receives the package input; later passes receive the previous pass output. Every pass also receives the immutable original source texture. Every non-final pass must declare a unique intermediate `target`; the final pass must omit `target` and writes to the requested output. Pass order is manifest order, never inferred from IDs or filenames. The host owns intermediate texture allocation and releases intermediates after command-buffer completion.

A missing `passes` field in a package manifest is normalized to one pass named `main` using the package's declared legacy entry point. This is a manifest decoding rule for one-pass packages, not support for the old Flow package extension or old shader ABI.

## Temporal access

Temporal dependencies use one `texture2d_array<half>` binding. Layer order is ascending signed frame offset; negative offsets are past frames and positive offsets are future frames. The current source is not stored in the temporal array and remains available as the original-source binding. The manifest declares the maximum requested array depth, hard-capped at 64. The host resolves and deduplicates composition frames, applies the declared order, and passes the actual populated count and offset-to-layer table in the render context. Required missing frames fail the render. The host may reject an allocation that exceeds the per-render memory budget; it must not silently drop required layers.

## Parameters

Groups are recursive containers, with ordered children, independent collapse state, and an optional enable toggle. Typed values are defined by the Flow ABI itself rather than reusing the retired ABI's parameter value enum. Action buttons are metadata-only controls and never occupy a shader parameter slot. Group enable state gates descendants without changing their values. Gradient curves use ordered normalized control points and either linear or smooth interpolation; the host evaluates them into a 1D LUT. A 3D LUT is a validated package resource and is uploaded as a 3D texture. Qualifiers carry a target color and explicit tolerance/softness values. Channel selectors are restricted to RGBA, luminance, red, green, blue, and alpha.

## Look packages

A Look manifest omits `shaderFile` and declares an empty `passes` array. A Look is an ordered list of tool instances. Each tool owns a package reference, an independent parameter-value dictionary, and an enabled flag. The manifest preserves tool order and disabled tools; the renderer skips disabled tools while connecting the previous enabled output to the next enabled input. Disabled tools are omitted from the render graph, connecting the previous enabled output directly to the next enabled input. Reordering changes render order and cache identity. The first supported tool set is Optical Diffusion, Lens Vignette, and Colorista. No other tool is considered implemented until its control model is independently researched and recorded.

## Deferred work and non-goals

Time Displacement is not represented by this discrete temporal array. Posterize Time is clip scheduling, not a shader effect. Neither belongs in this ABI.

## Implementation status

The native ABI v1 schema, archive validation, atomic installation, multi-pass Metal execution, temporal and layer bindings, and native bundled package conversion are implemented. The 24 bundled effects are stored as `.floweffect` directories and compiled directly from `manifest.json` and `shader.metal`; bundled rendering does not use the legacy migration adapter.

The Effects panel includes a native package manager for importing, updating by package ID, inspecting, and removing external `.floweffect` packages. Bundled packages are protected from removal. Imported effect and Look packages can be added to the selected layer. Look packages resolve enabled tools in manifest order, preserve per-tool parameter overrides, and expand each tool into the normal effect execution path so its temporal and layer dependencies are planned independently.

3D LUT resources use validated `.cube` files. The loader validates 3D dimensions and domain metadata, creates cached `rgba16Float` 3D textures, binds up to eight LUTs at texture indices 74 through 81, and provides domain metadata through buffer index 3. The LUT parameter retains its original parameter-record slot.

The test suite includes native package compilation checks, Look-chain ordering and override tests, LUT parser/texture/parameter-packing tests, and GPU pixel comparisons between the previous package renderer and the new Flow renderer for all 24 bundled effects. The pixel comparison allows a maximum per-channel difference of two 8-bit levels. The test is skipped when the test host has no Metal device.

The legacy adapter remains only as a compatibility route for previously installed user `.floweffect` packages and existing project references. It is not used to load or render bundled packages. New external packages must use `.floweffect`.

## ABI v1 execution context

The v1 render-context buffer preserves the established 208-byte region/dependency prefix and appends a 16-byte `float4 scaleInfo`, for a total of 224 bytes. Its components are input-pixels-per-output-pixel X/Y and output-to-source scale X/Y. Kernels that sample an input at a different pass scale use `scaleInfo.xy` when converting output thread positions into input texture coordinates. A v1 Metal context declares the original four 16-byte vectors, nine temporal-offset vectors, then `float4 scaleInfo`. Legacy v2 kernels adapted in memory continue to read the unchanged 208-byte prefix; the appended scale vector is ignored by those single-pass compatibility kernels.
