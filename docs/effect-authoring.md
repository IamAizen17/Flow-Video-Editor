# Flow Effect Authoring Guide

This guide describes the native `.floweffect` package format, shader ABI v1, Look chains, LUT resources, and the in-app package workflow.

## 1. Package layout

An effect is a directory with the `.floweffect` extension. The directory is also the extracted form of the import ZIP archive.

```text
my-effect.floweffect/
  manifest.json
  shader.metal
  preview.png
  resources/
    identity.cube
```

- `manifest.json` and `shader.metal` are required for an effect package.
- `preview.png` is optional.
- Additional files must be declared by a manifest resource field such as `lutFile`.
- Paths must be relative, normalized, unique, and contained by the package directory.
- Do not include symlinks, parent traversal, nested archives, or undeclared resources.
- Keep one effect per package. A Look package is the only package kind that composes multiple effects.

Use `.floweffect` for all new packages. The old `.floweffect` format is accepted only by the project compatibility path for existing installations and projects.

## 2. Effect manifest

A minimal effect manifest:

```json
{
  "schemaVersion": 1,
  "shaderContractVersion": 1,
  "packageKind": "effect",
  "id": "com.example.edge-glow",
  "name": "Edge Glow",
  "category": "Color & Light",
  "version": "1.0.0",
  "description": "Adds a controllable glow around bright edges.",
  "shaderFile": "shader.metal",
  "previewFile": "preview.png",
  "passes": [
    {
      "id": "main",
      "entryPoint": "flow_main",
      "scale": 1.0
    }
  ],
  "temporal": null,
  "parameters": [
    {
      "key": "radius",
      "title": "Radius",
      "type": "float",
      "defaultValue": {
        "type": "float",
        "components": [12.0]
      },
      "minimum": 0.0,
      "maximum": 80.0,
      "step": 0.5,
      "unit": "px",
      "animatable": true,
      "interpolation": null,
      "options": null,
      "children": null,
      "collapsedByDefault": null,
      "enableToggle": null,
      "curveInterpolation": null,
      "lutFile": null,
      "group": "Glow",
      "visibleWhen": null
    }
  ],
  "lookTools": null,
  "inputPadding": 0,
  "outputExpansion": 0,
  "requiresFullFrame": false,
  "layerInputs": []
}
```

Manifest rules:

- `id` is a stable reverse-domain identifier. Do not change it after release.
- `version` changes when shader behavior or the parameter schema changes.
- `shaderContractVersion` is currently `1`.
- `packageKind` is either `effect` or `look`.
- Parameter array order is stable and contributes to shader parameter-record order.
- Parameter keys must be unique and use stable machine identifiers.
- Parameter titles are user-facing labels; they may contain spaces and punctuation.
- Numeric defaults and ranges must be finite.
- `group` is a presentation grouping label.
- `visibleWhen` references another declared parameter and contains exactly one condition: `equals` for string values or `isEnabled` for boolean values.
- `button` parameters are UI actions and do not occupy shader parameter records.
- `group` parameters may contain ordered child definitions. Leaf parameters may also use the `group` label for a flat UI group.
- The package validator isolates a malformed package; one failed package does not prevent healthy packages from loading.

## 3. Parameter types

ABI v1 defines typed parameter values rather than treating every value as a scalar float.

| Type | Value payload | Notes |
|---|---|---|
| `float` | `components: [number]` | Finite value, optional min/max/step/unit |
| `integer` | `integer: number` | Discrete numeric control |
| `boolean` | `boolean: true/false` | Toggle |
| `angle` | `components: [number]` | Angle value; unit is manifest metadata |
| `color` | `components: [r,g,b,a]` | Linear RGBA |
| `point` | `components: [x,y]` | Normalized point |
| `point3D` | `components: [x,y,z]` | Three-dimensional point |
| `enumeration` | `string` | String must match a declared option ID |
| `path` | `points` | Ordered normalized control points |
| `gradientCurve` | `points` | Curve points with declared interpolation |
| `layer` | `string` | UUID of a referenced timeline layer |
| `channelSelector` | `string` | RGBA, luminance, red, green, blue, or alpha |
| `lut` | `string` | Exact relative path declared by `lutFile` |
| `qualifier` | `components` | Color target plus tolerance/softness values |
| `group` | `children` | Recursive parameter container |
| `button` | metadata | Action-only control; no shader slot |

A parameter can set `animatable` to false when it cannot vary over time. Use `interpolation` only when the parameter's value supports interpolation.

## 4. Multi-pass shader contract

The ordered `passes` array is the render graph. The first pass receives the package input; each later pass receives the previous pass output. The original source remains available to every pass. Each pass has:

- A unique `id`.
- A compiled Metal `entryPoint`.
- A `scale` from 1/16 through 1.
- An intermediate `target` for every non-final pass.
- No `target` on the final pass.

The host allocates intermediate textures and releases them after command-buffer completion. Do not assume input/output aliasing. Bounds-check every kernel invocation before accessing a texture.

Minimal shader structure:

```metal
#include <metal_stdlib>
using namespace metal;

kernel void flow_main(
    texture2d<half, access::read> inputTexture [[texture(0)]],
    texture2d<half, access::write> outputTexture [[texture(1)]],
    constant FlowEffectParameterBufferV1 &parameters [[buffer(0)]],
    uint2 position [[thread_position_in_grid]]
) {
    if (position.x >= outputTexture.get_width() ||
        position.y >= outputTexture.get_height()) {
        return;
    }

    half4 source = inputTexture.read(position);
    outputTexture.write(source, position);
}
```

Use the ABI definitions in the package shader support header for the exact parameter-record and render-context layouts. Do not copy a legacy `flow_main` entry point into a new package.

## 5. 3D LUT resources

A LUT parameter declares both its typed default and resource path:

```json
{
  "key": "lookLUT",
  "title": "Look LUT",
  "type": "lut",
  "defaultValue": {
    "type": "lut",
    "string": "resources/identity.cube"
  },
  "lutFile": "resources/identity.cube",
  "animatable": false
}
```

Flow currently supports 3D `.cube` resources:

- `LUT_3D_SIZE` must be from 2 through 64.
- Exactly `size × size × size` RGB or RGBA entries are required.
- `DOMAIN_MIN` and `DOMAIN_MAX` are supported and must be finite, with max greater than min for each channel.
- 1D LUT files are rejected.
- Resource paths must remain inside the package.
- Up to eight LUTs can be bound per effect.

The runtime uploads each LUT as an `rgba16Float` 3D texture. LUT textures occupy texture indices 74 through 81 in manifest parameter order. Buffer index 3 contains a 16-byte header followed by eight records; each record contains `float4 domainMin` and `float4 domainMax`. The shader uses the matching LUT record to normalize input RGB before sampling the corresponding texture.

```metal
struct FlowEffectLUTRecordV1 {
    float4 domainMin;
    float4 domainMax;
};

struct FlowEffectLUTBufferV1 {
    uint count;
    uint reserved0;
    uint reserved1;
    uint reserved2;
    FlowEffectLUTRecordV1 records[8];
};
```

The LUT parameter remains in the parameter-record array as an enumeration-compatible resource identifier. This preserves the record indices of parameters declared after it.

## 6. Look packages

A Look package has no shader of its own. It declares an ordered list of effect tools:

```json
{
  "schemaVersion": 1,
  "shaderContractVersion": 1,
  "packageKind": "look",
  "id": "com.example.cinematic-look",
  "name": "Cinematic Look",
  "category": "Looks",
  "version": "1.0.0",
  "description": "A layered color treatment.",
  "shaderFile": null,
  "previewFile": "preview.png",
  "passes": [],
  "temporal": null,
  "parameters": [],
  "lookTools": [
    {
      "id": "exposure",
      "packageID": "com.flow.builtin.exposure",
      "enabled": true,
      "parameters": {
        "exposure": {
          "type": "float",
          "components": [0.25]
        }
      }
    },
    {
      "id": "contrast",
      "packageID": "com.flow.builtin.brightness-contrast",
      "enabled": true,
      "parameters": {
        "contrast": {
          "type": "float",
          "components": [12.0]
        }
      }
    }
  ]
}
```

Look rules:

- Each tool references an installed package whose `packageKind` is `effect`.
- Nested Look dependencies are rejected.
- Tool order is render order.
- Each tool owns its parameter overrides and enabled state.
- Disabled tools are skipped without changing the order of enabled tools.
- Each enabled tool is planned independently, including its temporal frames and layer inputs.
- A Look cannot install missing dependencies automatically; install the referenced effect packages first.

## 7. Import, update, and remove

Open Effects in the editor and select the native Flow package manager (cube icon).

- Import a `.floweffect` archive to install an effect or Look.
- Importing a package with an existing ID updates that package.
- Use the plus control on a package row to add it to the selected layer.
- Remove user-installed packages from the package manager.
- Bundled packages are protected from removal.
- Package changes invalidate compiled-package and Look dependency caches.

A package must compile and validate before it is installed. Failed imports report an error and do not replace the currently installed package.

## 8. Legacy compatibility

Bundled effects are already stored in native `.floweffect` format and are compiled directly from their on-disk manifest and shader. They do not pass through a runtime migration adapter.

A compatibility adapter remains for existing user-installed `.floweffect` packages and saved projects that reference those package IDs. New packages must not use the legacy extension, manifest, or shader entry-point names.

## 9. Verification

The Flow test target checks:

- Every bundled `.floweffect` package validates and compiles.
- Look tools resolve in manifest order, skip disabled tools, and preserve parameter overrides.
- `.cube` LUT parsing, domain metadata, 3D texture creation, and LUT parameter-record packing.
- Pixel parity between the previous renderer and the native Flow renderer for all 24 bundled effects. The GPU comparison allows a maximum per-channel difference of two 8-bit levels.

Run the `FlowEditor` XcodeGen scheme's unit tests on a Metal-capable iOS simulator. The pixel-parity test is skipped when Metal is unavailable.
