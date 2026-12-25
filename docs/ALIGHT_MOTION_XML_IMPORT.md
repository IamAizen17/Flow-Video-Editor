# Alight Motion XML import

Flow imports Alight Motion scene exports (`.xml`) as native editable `.flowproj` projects. Import is performed into a new project; the source XML is never modified.

## Import pipeline

1. Read the selected document through the coordinated file importer.
2. Parse the XML with external entity resolution disabled, a 100 MB document limit, a 250,000-node limit and a 128-level nesting limit.
3. Validate the Alight Motion scene signature and composition dimensions/frame rate.
4. Build Flow media references, compositions, timeline layers, clip timing, bookmarks, static transforms, transform keyframes, text, shapes, null objects, nested compositions, blend modes and supported built-in effects.
5. Persist the converted project using the normal ProjectRepository manifest path.

Media is intentionally not copied from an Alight Motion XML export. The XML stores app-specific media URIs rather than the original media bytes. Flow creates missing-media placeholders using each exported filename. From the project action menu, choose **Relink Missing Media** and select the corresponding source files. Relinking matches filenames case-insensitively and preserves each media UUID, so all layer references remain intact.

## Current mapping

| Alight Motion element | Flow representation |
| --- | --- |
| scene | EditorProject and TimelineComposition |
| media | MediaAsset placeholder |
| shape with fillVideo | Media-backed TimelineLayer and TimelineClip |
| color shape | Shape TimelineLayer |
| text/content | Text TimelineLayer and TimelineTextStyle |
| audio | Media-backed audio layer |
| nullobj | Null TimelineLayer |
| embedScene | Precomposition TimelineLayer and nested TimelineComposition |
| bookmark | TimelineMarker |
| location, scale, rotation, opacity | TimelineTransform |
| transform kf elements | TimelineKeyframe |
| supported brightness/contrast, saturation, blur, hue, vignette and invert effects | Flow built-in TimelineEffect |
| unsupported effects | Explicit import warnings; not silently mapped |

## Fidelity limits

Alight Motion's effect IDs and parameter semantics are proprietary and vary by version. Only explicitly mapped effects are converted. Unsupported effects are counted and reported. Custom temporal easing is linearized with a warning; animated effect parameters are reported but not converted. Advanced shape operators, text animators, masks/mattes, audio automation, custom fonts, and unrecognized layer metadata are not yet fully translated. An import is therefore an editable best-effort conversion, not a claim of pixel-identical rendering.

The importer must not discard unknown content silently. Extend the mapping only with fixture-backed tests and a documented parameter conversion.

## Validation

Run the focused suite on macOS with Xcode and XcodeGen installed:

```sh
bash Scripts/test-alight-motion-import.sh
```

The standard Flow simulator workflow also includes `AlightMotionXMLImporterTests` in its complete FlowEditorTests target. The focused script is intended for fast parser/relink regression checks.
