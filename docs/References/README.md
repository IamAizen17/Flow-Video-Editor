# Flow UI reference set

These files are the approved visual and interaction references for the full Flow UI rebuild. The screenshots are preserved byte-for-byte; only their filenames have been made descriptive.

## Reference inventory

| Reference | Required recreation |
|---|---|
| `NewProject-EmptyComposition-Workspace.jpeg` | New project opens into the empty composition editor; compact top bar, preview, transport, timeline and add control. |
| `Editor-Workspace-Timeline-Preview.png` | Main editor workspace, timeline tracks, preview, transport and bottom tool dock. |
| `ProjectSettings-Format-Preview.png` | Project settings sheet and format controls. |
| `ProjectSettings-General-MotionBlur.jpeg` | Project settings including aspect, resolution, frame rate, background and motion blur. |
| `ShapePicker-Library.png` | Shape insertion picker and shape catalog. |
| `ElementPicker-Library.png` | Element insertion picker. |
| `VectorDrawing-ToolPicker.png` | Vector creation and import choices. |
| `ExportAndShare-OutputFormats.png` | Export destination and format selection. |
| `ExportSettings-VideoEncoding.png` | Video export settings, codec, frame rate, quality and advanced options. |
| `GraphEditor-ValueGraph-EasingCurve.png` | Easing/value graph editor. |
| `GraphEditor-ValueGraph-KeyframeCurve.png` | Editable value graph and keyframe handles. |
| `GraphEditor-SpeedGraph.png` | Editable speed graph and velocity handles. |
| `GraphEditor-Bezier-Value-Curve.jpeg` | Bezier value graph reference. |
| `GraphEditor-Value-Curve-Controls.jpeg` | Graph curve and control affordances. |
| `EffectsPanel-EffectStack.png` | Applied effect stack, ordering, enable/disable and parameters. |
| `Precomposition-LayerActions.png` | Precomposition context actions and layer operations. |
| `MOVE AND TRANSFORM/MoveTransform-Panel.jpeg` | Move, rotate, scale and skew workspace. |
| `MOVE AND TRANSFORM/MoveTransform-Annotated-Requirements.jpeg` | Explicit Move & Transform layout requirements: keep keyframe and Graph Editor actions in the left rail; move remaining options/settings into the right-side control area. |

## Recreation contract

- Recreate the visible layouts and interaction patterns at the reference's device-relative scale, not by copying a fixed screenshot pixel size across devices.
- Preserve Flow's own branding and blue accent identity.
- Implement native SwiftUI layouts for iPhone and iPad, with compact mobile behavior and adaptive expansion on larger screens.
- Connect every visible control to an existing engine/service or list it as unsupported in `docs/UI-ENGINE-COVERAGE.md`.
- Do not expose controls that appear functional but have no backing implementation.
- Keep existing project files, media, serialization, timeline, compositor, audio and export behavior compatible.
- The graph editor must preserve the distinction between value and speed graphs; the curve editor is a separate easing preset/editor mode.
- The Move & Transform reference is annotated and its placement notes are normative.
