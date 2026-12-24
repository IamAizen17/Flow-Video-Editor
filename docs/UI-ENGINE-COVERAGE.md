# UI Reference to Engine Coverage

This file is the implementation contract for every control represented in docs/References. Status is based on inspection of the rebranding source tree, not on visual assumptions.

## Supported and wired

| Reference area | Existing model / engine | Status and constraints |
|---|---|---|
| Main editor workspace | EditorWorkspaceView, TimelinePanel, TimelineFrameCompositor, CompositionPreviewFrameStore, playback driver | Implemented. Preserve Metal-backed preview, timeline state, sequence guard and frame freshness checks. |
| Empty composition | EditorProject, root TimelineComposition, NewProjectPanel | Implemented. Creating a project opens an editable empty composition. |
| Project format settings | EditorProject, TimelineComposition, ProjectSettingsPanel | Implemented for aspect, dimensions, frame rate, duration and background. |
| Preview settings | EditorPreviewSettings, PreviewQualityController, proxy/cache services | Implemented for preview quality, cache and preview-only proxies. |
| Editing settings | TimelineEditingSettings, timeline command and viewport services | Implemented for current snapping and timeline preferences. |
| Shape picker | TimelineShapeKind, TimelineEditingOperations.addShape, shape compositor | Implemented for the 23 model-backed shapes. The reference's Capsule, Slice, Flower, Star 4, Star 6 and Gear entries are shown disabled because those shape generators do not exist. |
| Null | TimelineLayerSource.null, hierarchy/parenting engine | Implemented as a non-rendering control/parent layer. |
| Empty Group | TimelineLayerSource.group, group/ungroup engine | Implemented for grouping and hierarchy. |
| Presets | LayerPresetPanel, LayerPresetStore and selected-layer preset commands | Implemented for supported layer preset operations. |
| Project element | ElementsPanel, ProjectPackageService, project import workflow | Project import is supported; optional media inclusion is supported. |
| Vector path drawing | VectorDrawingPanel, TimelineEditingOperations.addVectorPath, shape compositor | Implemented for point-defined editable paths. This is not a complete SVG/PSD vector importer. |
| Move & Transform | LayerTransformPanel, TimelineTransform, TimelineGraphEngine | Implemented for position, anchor, rotation, scale, skew, keyframes and Fine trackpad interaction. |
| Value Graph | TimelineGraphEditorPanel, TimelineGraphEngine | Implemented with editable property values, keyframes and Bezier handles. |
| Speed Graph | TimelineGraphEditorPanel, TimelineGraphEngine | Implemented for temporal and spatial speed visualization and speed/influence handles. |
| Easing Curve | TimelineGraphEditorPanel, TimelineEasingPreset, TimelineGraphEngine | Implemented for normalized easing curves and presets. |
| Effects | EffectsPanel, built-in effect renderer, .floweffect package runtime | Implemented for existing built-in and package effect types. Built-in and package effects are stored in separate arrays; a single interleaved order is not currently supported. |
| Precomposition | TimelineEditingOperations.precomposeProject, nested composition scheduler and compositor | Implemented. Preserve nesting, source identity and timing. |
| Video export | CompositionExportService, RenderQueueService | MP4/H.264 only. Dimensions, frame rate and bitrate are configurable; audio is muxed when available. |
| Flow project file | ProjectPackageService, project library import/export | .flowproj package import/export is supported from project management. It is not the same operation as video export. |

## UI items with no complete engine

These must not be presented as working controls. If shown to match a reference catalog, they must be visibly disabled and explain why.

| UI item | Current source evidence | Missing implementation |
|---|---|---|
| Reference shape variants (Capsule, Slice, Flower, Star 4, Star 6, Gear) | No matching TimelineShapeKind or shape path generator exists. | Shape path definitions, fill/stroke behavior and editable model support. |
| Camera layer | TimelineLayerSource.camera exists, but source resolution returns nil for camera. | Camera model, projection, camera transform/evaluation and renderer. |
| Adjustment Layer | TimelineLayerSource.adjustment exists, but source resolution returns nil and effect-reference resolution excludes adjustment targets. | Adjustment compositing semantics, effect-stack evaluation against underlying layers, ordering and export parity. |
| Transitions | No transition layer model or dedicated transition runtime in the timeline/render engine. | Transition model, parameters, time evaluation, preview and export renderer. |
| 3D Particles | No particle layer model or particle renderer. | Particle simulation, 3D scene representation, deterministic frame evaluation and GPU renderer. |
| Aurora | No Aurora layer/effect model or renderer. | Defined effect contract and preview/export implementation. |
| Motion Sculpt | No motion-sculpt model, authoring UI contract or renderer. | Feature definition, model, interaction and rendering engine. |
| Undo Precomp action | General timeline undo exists, but no targeted un-precompose command or operation identity is exposed to the layer action panel. | Safe un-precompose operation with restoration of nested layers, timing, media references, mattes and project history. |
| General Mask authoring | Matte composition is supported for selected precompose workflows, but there is no general layer-mask authoring panel or mask object model. | Editable mask layer/path model, mask modes/feather/expansion and preview/export parity. |
| 3D editing | Current transform model and compositor are 2D; no 3D scene/camera pipeline. | 3D transforms, camera, depth ordering, lights and renderer. |
| Captions / automatic subtitles | Text layers exist, but no caption track, transcription or subtitle timing engine. | Caption model, speech-to-text/timing workflow and export integration. |
| Freehand brush drawing | Point-defined vector paths exist, but no brush/stroke engine. | Pressure-aware stroke model, brush library and raster/vector renderer. |
| SVG import | No SVG parser/import mapping in media importer. | Sanitized SVG parsing, path/style conversion and editable project mapping. |
| Layered PSD import | No PSD importer or layer extraction service. | PSD parser, layer extraction, blend/visibility mapping and project import. |
| Motion blur | EditorPreviewSettings persists motion blur, shutter and sample fields, but compositor/export renderer does not consume them. | Temporal sampling, shutter timing, motion-vector/transform sampling, performance bounds and preview/export parity. |
| HEVC / H.265 export | CompositionExportService configures AVVideoCodecType.h264. | HEVC writer configuration, device capability checks and output validation. |
| Current-frame PNG export | No dedicated still-image export action/service is connected to the export UI. | Render selected frame to image, share/save flow and color/alpha policy. |
| PNG image sequence | No sequence export service. | Bounded frame output, naming, storage management, cancellation and packaging/share flow. |
| GIF export | No GIF encoder/export service. | Frame sampling, palette/quantization, animation timing and bounded memory output. |

## Known integration limitations to keep visible

- The Graph Editor supports Value, Speed and Easing Curve modes; do not merge these into one ambiguous graph mode.
- The effect renderer supports the existing effect stack, but built-in and package effects are separate in the current layer model. The UI must preserve this limitation rather than imply arbitrary cross-stack ordering.
- Project package export exists in project management. The editor's video export service currently outputs MP4/H.264 only.
- Motion blur project settings are serialized but do not currently affect preview or export output.
- The .aep import picker is not a completed AEP converter; keep the existing limitation messaging.

## Required completion checks

- Every enabled reference control has a real action and an engine path.
- Every unsupported item above remains disabled or omitted and is listed here.
- UI and engine semantics match in preview, playback, project persistence, undo/redo and final export.
- No UI-only setting is saved as if it affects rendering when the renderer ignores it.
- Add tests for new engine integrations before enabling corresponding UI.


## FLOW Intelligence / Apple Vision

| Capability | Current implementation | Status and constraints |
|---|---|---|
| Still-image person cutout | AIWorkspaceView and FlowVisionService using VNGeneratePersonSegmentationRequest | Implemented as a non-destructive photo workflow; transparent result can be shared. Video segmentation and timeline insertion are not implemented. |
| Object/face tracking, Smart Reframe, OCR, pose and image intelligence | Capability catalogue only | Planned. Do not present these as working tools until the analysis service, editing integration and tests exist. |

The AI workspace is a first implementation slice, not a claim of complete Vision parity. See docs/ai/apple-vision-capabilities.md.


## FLOW Intelligence standalone engine

| Capability | Implementation area | Current scope |
|---|---|---|
| Still image segmentation and cutouts | `Core/AI/FlowVisionEngine.swift` | PNG output; source remains unchanged |
| OCR, classification, face/landmark, barcode, shape, document, pose and saliency | `Core/AI/FlowVisionEngine.swift` | Structured JSON report |
| Video frame analysis | `FlowVisionEngine.analyzeVideo` | Bounded sampling; no full-frame-rate inference |
| Object tracking | `Core/AI/FlowVisionVideoTracker.swift` | Normalized ROI and confidence samples |
| Transparent person video | `Core/AI/FlowVisionVideoCutoutExporter.swift` | HEVC alpha MOV when supported; currently silent |
| Photos export | `Core/AI/FlowAIExportService.swift` | Add-only image/video saving |
| Project media export | `ProjectStore.addGeneratedMedia` | Copies output to media bin; does not create timeline clips |

The AI workspace is standalone. Do not claim editor-layer/keyframe integration until a separate editor bridge is implemented and verified.
