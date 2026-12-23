# Flow Effect Package Format

The first package schema is a directory-based document package with the `.floweffect` extension. It is deliberately kept independent from project manifests and timeline effect instances.

## Package contents

```text
Glow.floweffect/
  effects.json
  shader.metal
  preview.png
```

- `effects.json` is required metadata.
- `shader.metal` is the Metal Shading Language implementation.
- `preview.png` is an optional library thumbnail.
- Nested directories, symbolic links and undeclared files are rejected.

The current implementation treats `.floweffect` as a directory package, not a ZIP archive. A single-file archive transport can be added separately without changing the manifest schema.

## Manifest schema 1

```json
{
  "schemaVersion": 1,
  "shaderContractVersion": 1,
  "id": "com.toxxic.glow",
  "name": "Glow",
  "category": "Stylize",
  "version": "1.0.0",
  "description": "Soft highlight bloom.",
  "entryPoint": "flow_main",
  "shaderFile": "shader.metal",
  "previewFile": "preview.png",
  "parameters": [
    {
      "key": "intensity",
      "title": "Intensity",
      "defaultValue": 0.5,
      "minimum": 0.0,
      "maximum": 2.0,
      "step": 0.01,
      "unit": null
    }
  ]
}
```

All parameter values are finite scalar numbers. Keys are unique identifiers. The current schema supports up to 32 parameters. Parameter order in the manifest is the stable order used when constructing the shader parameter buffer.

## Shader contract ABI v1

The manifest must include `shaderContractVersion: 1`. Unsupported contract versions are rejected before shader compilation or installation.

The Metal entry point has this exact argument order and resource binding contract:

```metal
kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant float *parameters [[buffer(0)]],
    uint2 position [[thread_position_in_grid]]
)
```

- **Textures:** slot 0 is read-only input; slot 1 is write-only output. Dimensions match. Preview execution uses `.BGRA8Unorm` to reduce bandwidth; final/export execution uses `.RGBA16Float` for higher precision. In-place processing is not supported. Both formats retain the same linear-sRGB, premultiplied-alpha channel contract.
- **Pixels:** coordinates are integer pixel coordinates with the top-left pixel at (0, 0). The host dispatches the output dimensions. Every kernel must bounds-check the output coordinates before reading or writing.
- **Colour and alpha:** texture values are linear-sRGB, premultiplied-alpha RGBA values. Shaders must preserve that representation unless the effect's documented output semantics explicitly state otherwise.
- **Parameters:** buffer 0 is exactly 32 contiguous IEEE-754 float32 values. Entries follow the manifest's `parameters` order; unused entries are zero. Parameter indices are stable only within a package version. Values must be finite and within each declared range.
- **Failure behavior:** invalid ABI metadata or a mismatched function signature rejects only that package. Compilation failures are recorded as package diagnostics and do not block other packages from loading. If a render batch fails, Flow retries the stack one package at a time; a failing package instance is skipped and later packages continue. A failed kernel's partially written output is never used.

A package is not considered renderable merely because its metadata validates or its source compiles. The runtime converts Core Image frames to matching-size Metal textures using the preview or final format and normally batches each layer's package-effect stack into one command buffer. If that batch fails, it retries package instances independently so one invalid kernel cannot suppress the rest of the stack. Intermediate textures are recycled only after completion; the final output texture remains retained by its CIImage until the composition frame is materialized. Only the failed package instance is skipped; no partially written output from that instance is composited.

## Validation and limits

- Metadata: 64 KB maximum.
- Metal source: 1 MB maximum.
- Preview image: 4 MB maximum.
- Package ID: lowercase letters, digits, dots and hyphens.
- Package names: 80 characters maximum.
- Category: 48 characters maximum.
- Description: 500 characters maximum.
- Parameter count: 32 maximum.
- Only the declared files at the package root are accepted.
- The Metal entry point is fixed to `flow_main`.

Packages are compiled before installation. Installation stages a copy and swaps it into the app-managed Effects directory, restoring the previous package if the replacement move fails. Compiled Metal objects are process-memory objects and are rebuilt from source when packages are loaded in a later app session. Timeline layers persist package ID, required version, enabled state and parameter overrides. The composition renderer resolves these references against installed packages. The Effects panel discovers installed and bundled packages dynamically and generates parameter controls from the manifest.

## Build-time bundled effects

Place each built-in package under `FlowEffects/<package-name>.floweffect/`. The folder must contain `effects.json` and `shader.metal`, with optional `preview.png`. `project.yml` copies the entire `FlowEffects` directory into both the app and test bundles. At runtime, `EffectPackageService` discovers these folders, validates them, installs new or changed versions into the app-managed Effects directory, and compiles the Metal source. A package update is detected by its version and shader digest. No Swift catalogue entry or renderer switch is required to add a new package.

Metal source is compiled at runtime on first package load, not by Xcode's default `.metal` compilation phase. This keeps each package's `flow_main` entry point isolated in its own `MTLLibrary` and avoids symbol collisions between independent effects.

Manifest parameters may include `animatable: false` for values that cannot change over time. The field is optional and defaults to `true`, preserving compatibility with existing packages. Each installed effect instance stores its own parameter keyframes; the host evaluates them at the requested composition frame, clamps the value to the manifest range, and packs the result into the shader ABI buffer.

## Shader contract ABI v2

ABI v2 is selected with `shaderContractVersion: 2`; ABI v1 remains supported unchanged. The v2 kernel receives input/output textures at slots 0/1, a constant `FlowEffectParameterBufferV2` at buffer 0, a device float2 path-point array at buffer 1, and the grid position.

The parameter buffer starts with a 16-byte header (magic `0x41455448`, version, record count, path-point count). Each record is 32 bytes and 16-byte aligned: FNV-1a key hash, type tag, flags, path payload offset and float4 payload. Type tags are float=1, integer=2, boolean=3, angle=4, color=5, point=6, point3D=7, enumeration=8, path=9 and layer=10. Groups and buttons are UI-only. Path values use the separate buffer.

Limits: 64 shader parameters, 256 path points per effect instance, 8 layer inputs, temporal offsets within 16 frames in either direction, and 256 pixels for input padding/output expansion. Typed values persist separately from legacy scalar values. The optional render contract is validated at installation. ABI v2 render declarations are executable through the extended render context described below.


## Package version compatibility

ABI upgrades may change a package's semantic version without breaking projects that reference an earlier package version. The optional manifest field `compatibleVersions` lists exact older package versions that the current package can safely load. The compositor and Effects inspector resolve a saved package reference when either the installed version matches exactly or the required version appears in this allowlist. Compatibility must be explicit; do not automatically accept arbitrary older versions.


## Generated control layout

For ABI v2, typed parameters are presented in manifest order. Group sections are ordered by the first parameter that declares each group; controls within a group retain their manifest order. Boolean values render as native switch toggles. Two-option enumerations render as segmented choices; enumerations with more options render as menus. Effect-instance enable/disable remains separate from parameter toggles.


## ABI v2 extended render context

ABI v2 keeps the original typed parameter records and path-point buffer. Packages that declare region, temporal or layer dependencies use the extended kernel signature:

```metal
kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    array<texture2d<half, access::read>, 8> layerTextures [[texture(2)]],
    array<texture2d<half, access::read>, 33> temporalTextures [[texture(10)]],
    constant FlowEffectRenderContextV2 *renderContext [[buffer(2)]],
    constant FlowEffectParameterBufferV2 *parameters [[buffer(0)]],
    device const float2 *pathPoints [[buffer(1)]],
    uint2 position [[thread_position_in_grid]]
)
```

The 208-byte context buffer contains `inputRegion`, `outputRegion`, `sourceExtent`, `counts`, and nine `int4` temporal-offset vectors. Texture arrays are bounded to eight layer inputs and 33 temporal slots; at most 32 non-zero temporal offsets are declared, each in the range -16...16.

### Region planning

The host runs `EffectPackageRenderPlanner` before GPU dispatch. The caller supplies requested output bounds. The manifest declares maximum `inputPadding` and `outputExpansion` in pixels. The planner expands the requested output bounds, expands those bounds by input padding, intersects the input region with the source extent, and creates a stable render-plan identity. The executor allocates an output texture sized to the planned output bounds and dispatches only that region. The output origin is preserved when the texture is converted back to Core Image.

The shader maps output-local coordinates to input-local coordinates using `outputRegion` and `inputRegion`. The manifest's padding must cover the maximum sampling radius or offset for every supported parameter value. Region requests against legacy kernels are rejected rather than silently running a full-frame dispatch.

### Temporal dependencies

`rendering.temporalFrameOffsets` declares required look-back/look-ahead offsets. Zero is invalid; offsets are sorted before binding. The host resolves each offset to a bounded composition frame, requests the source-stage frame from the compositor, and caches it by project, composition, revision, layer, resolved frame, output size and render-plan identity. The render-plan identity includes the declared offsets and resolved frame numbers, while the composition frame remains part of the outer preview-cache identity.

The temporal texture array is bound at texture index 10. Its indices correspond to the sorted offsets stored in `renderContext.temporalOffsets`. A missing provider or frame is a render error. A temporal kernel must not assume an unbound texture contains a valid frame.

### Layer references

Every `.layer` typed parameter must have exactly one matching `rendering.layerInputs` declaration. Its value is a layer UUID. The host resolves the referenced layer and renders its source plus its own built-in and package effects before dispatching the consumer. Layer dependencies are traversed in dependency order; missing IDs, unavailable layer images and cycles invalidate only the consuming effect instance. The renderer logs and skips that effect, then continues with independent effect instances. It never substitutes the consumer's input or an unprocessed fallback as if the dependency had succeeded.

Layer textures are bound at texture index 2 in manifest declaration order. The layer parameter record's `value.x` contains that texture-array slot, or -1 when an optional parameter is unset. A set reference that cannot be resolved is an error, even when the declaration is optional.

### Compatibility and cache identity

The legacy ABI v2 kernel signature remains accepted for packages with no region, temporal or layer declarations. Any non-empty render contract requires the extended signature. ABI v1 remains unchanged.

The render-plan identity includes package ID/version, shader digest, source/input/output bounds, current frame, resolved temporal frames and layer references. The compositor's effect-stack cache identity also incorporates the installed manifest render contract and shader digest. Updating a package's render contract therefore invalidates cached preview variants even when the project file itself has not changed.
