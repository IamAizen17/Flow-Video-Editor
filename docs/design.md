# Flow UI and Interaction Specification

**Design direction:** Technical, compact, mobile-first, adaptive  
**Accent:** Electric blue (#3185FF), with user-selected accent overrides  
**Platforms:** iPhone and iPad, iOS/iPadOS 17.0 minimum  
**Implementation:** Native SwiftUI  
**Normative references:** docs/References/

## 1. Product direction

Flow is a mobile-first motion graphics and video editor. Its interaction model adopts the compact, direct-manipulation ergonomics of Alight Motion while retaining precise compositing and animation workflows associated with professional desktop tools.

Flow must not become a desktop editor compressed onto a phone. The editor should be designed for touch first, with additional workspace density on iPad. The supplied reference images define the intended screen structure, control placement, proportions and interaction patterns. Recreate their layouts at device-relative scale while retaining Flow branding and native iOS behavior.

## 2. Design principles

- Compact controls and high information density without sacrificing touch accuracy.
- Preview and timeline receive priority over application chrome.
- Contextual controls appear only when relevant.
- Menus use compact grids, popovers and bottom sheets rather than persistent bulky sidebars.
- Adaptive layouts preserve the same editing state when switching between compact, expanded and immersive modes.
- No decorative gradients, purple styling, oversized cards or unnecessary glass effects.
- A visible control must either invoke a working engine or be explicitly marked unavailable with a documented reason.

## 3. Color tokens

| Token | Value | Use |
|---|---|---|
| Background | #080D16 | Main workspace |
| Surface 1 | #111A27 | Panels and sheets |
| Surface 2 | #1A2738 | Elevated controls |
| Surface 3 | #23344A | Selected and pressed surfaces |
| Accent | #3185FF | Active tools, selection, primary actions |
| Accent (light) | #1D5FC7 | Primary accent on light surfaces |
| Primary text | #F3F6FA | Main labels |
| Secondary text | #929CAB | Supporting labels |
| Muted text | #667181 | Inactive metadata |
| Separator | #2A3B50 | Hairlines and borders |
| Success | #36C98B | Successful operations |
| Warning | #F2B84B | Warnings |
| Error | #F06464 | Errors |

Electric blue is the default semantic interaction color. Use it for selection, active state, key actions and numeric focus. User-selected accent overrides remain supported. Keep all colors in centralized tokens and preserve custom theme support.

## 4. Geometry and typography

- Spacing base: 4 pt; common gaps 8, 12 and 16 pt.
- Workspace geometry is centralized in `EditorWorkspaceLayoutMetrics`: header height/insets, preview inset, transport, resize handle, timeline header/ruler/rows, marker geometry, tool dock and minimum hit-target dimensions.
- Safe-area ownership belongs to the outer editor workspace container. Child regions measure only the height and width remaining after the container's safe-area insets; never subtract the header or safe area a second time.
- Compact controls: 32–38 pt visual height.
- Minimum interactive target: 44 × 44 pt where practical. Icon controls use consistent rounded-rectangle surfaces, clear selected/disabled/destructive states, a restrained pressed scale response, and shared FlowEditorControlButtonStyle rather than one-off button styling. Use neutral slate surfaces with electric-blue semantic emphasis; avoid decorative gradients, purple casts, and inconsistent rectangular button treatments. Use FlowActionButton for labeled primary/secondary/destructive actions and FlowCompactIconButton for compact icon actions. Both share FlowEditorControlButtonStyle for restrained pressed feedback. The editor workspace also provides the shared style and Flow accent tint to nested controls and menus, while explicitly bordered controls retain their native outline treatment.
- Small radius: 6 pt; standard radius: 8–10 pt; sheet radius: 14–18 pt.
- Use 1 pt subtle separators. Avoid shadows except when they clarify elevation.
- SF Pro is the primary typeface. Use monospaced digits for timecode, frame numbers, coordinates, values and technical metadata.
- Screen titles: 22–26 pt; section labels: 9–12 pt; control labels: 11–14 pt.
- Do not use oversized headings inside editing workspaces.

## 5. Home and project management

### Home
- Compact Flow identity header.
- Immediate New Project action.
- A compact welcome banner using the supplied 2400 × 1200 Flow image asset, rendered at a restrained height without distorting its aspect ratio.
- "YOUR WORKSPACE" as an uppercase, distinct section label.
- Recent project cards with a larger aspect-ratio-aware thumbnail, project name, dimensions and last-edited time.
- Last-edited labels use "Just now", minute-relative labels such as "2 mins ago", then a calendar date. Do not use a continuously ticking display.
- Clear route to the full Projects library.
- No oversized marketing hero or decorative card stacks.
- Adapt recent projects to a compact list on iPhone and a denser grid on iPad.

### Projects
- Compact search and sort controls.
- Responsive project thumbnail grid/list.
- Contextual rename, duplicate, export and delete actions.
- Preserve Flow package import/export and the existing After Effects import limitation messaging.
- Empty and filtered states must provide a clear next action.

### New Composition
- Use "New Composition" as the screen title and primary action language.
- Project name.
- Compact live aspect-ratio preview that animates to the selected dimensions.
- Aspect-ratio options are selected from a compact menu rather than a persistent row of ratio buttons.
- Resolution, frame rate and background.
- Show only the default background swatches initially; a trailing plus button opens the custom color picker.
- Custom dimensions are validated and bounded.
- Keep the create action reachable and visible above the home indicator.

## 6. Project settings

Use a compact sheet with horizontally scrollable tabs: Format, Preview & Render, Editing, Import.

Format includes aspect ratio, dimensions/resolution, frame rate, duration and background. Preview & Render includes preview quality and available render preferences. Editing includes snapping, keyframe and timeline behavior. Import includes media proxy preferences.

Do not present stored-but-unimplemented motion blur settings as active functionality. Show them as unavailable until the compositor/export engine consumes them.

## 7. Main editor workspace

Follow the supplied Editor Workspace and Empty Composition references.

### Top bar
- Back.
- Project/composition name and compact format metadata.
- Contextual overflow.
- Project settings.
- Export/share.

### Preview
- Maximize usable preview area.
- Preserve composition aspect ratio.
- Preserve the existing Metal-backed preview and sequence/freshness guards.
- Keep selection bounds and transform handles direct-manipulation friendly.
- Allow preview expansion without losing editor state.
- In the compact iPhone workspace, reduce the composition preview's previous vertical allocation by approximately 30%; keep the composition aspect-correct and centered in the available preview frame.
- Reallocate the released height to the timeline so more layer rows and clip metadata are visible without opening the expanded timeline mode.
- Keep preview sizing device-relative. The timeline resize handle remains the explicit way to change the preview/timeline split.

### Transport
- Compact frame/time readout.
- Previous/next frame.
- Play/pause.
- Marker and relevant playback actions.
- Undo/redo remain available from the top/context toolbar.
- Transport controls use unboxed, icon-first buttons with consistent hit areas and no rectangular outlines; play/pause remains the single visually emphasized transport action.

### Timeline
- Multi-layer tracks and hierarchy.
- Root/composition row visually distinct from ordinary tracks.
- Audio tracks grouped and distinguishable.
- Shared timeline viewport transform across ruler, clips, keyframes, playhead, cache strip and Graph Editor.
- Compact layer metadata and direct clip/keyframe manipulation. Clips use flat, high-contrast fills, clear selected outlines, and visible accent trim handles. Layer-action grids use separated rounded control surfaces rather than dense full-cell borders.
- Resize and zoom gestures must not conflict with playhead scrubbing. Marker dragging is a frame-snapped, undoable timeline operation; interrupted clip, trim, marker, reorder, and keyframe gestures restore the pre-gesture project snapshot.
- During composition playback, keep the playhead fixed at the horizontal center of the timeline lane. Move the ruler, clips, markers, keyframes and cache coverage underneath it using the shared viewport transform.
- Starting playback restores centered-follow mode after any prior manual pan or zoom. Stopping playback preserves the centered viewport; direct timeline navigation may disable follow until playback starts again.
- The ruler uses a clear hierarchy of labeled major ticks, intermediate ticks and fine subdivisions. Timeline markers use compact, color-coded flag pins aligned to the same frame-to-x mapping.

### Bottom tool dock
- Horizontal, compact, touch-first tool strip.
- Supported tools include Media, Audio, Shapes, Text, Elements, Presets and Vector Path. Effects remain in the selected-layer action panel. Captions, 3D and Drawing appear disabled until their engines exist.
- Do not show unsupported Captions, 3D, Drawing, transitions or other engine-less tools as working actions.
- Selection opens contextual actions instead of permanently expanding all controls.

## 8. Shape and element pickers

### Shapes
- Compact, scrollable grid with consistent icon scale and labels.
- Use the reference's first-page catalog and second-page extension. Preset actions are available for selected layers; Captions, 3D and Drawing remain visibly disabled. Supported shapes create layers; Capsule, Slice, Flower, Star 4, Star 6 and Gear remain disabled until generators exist.
- Selection creates a real shape layer and closes the picker.

### Elements
- Two-column compact catalog matching the reference.
- Working items: Null, Empty Group and Project import. Camera, Transitions, 3D Particles and Aurora are disabled. Adjustment Layer is disabled until its compositing engine exists.
- Camera and Adjustment Layer must be shown as unavailable until their rendering/compositing engines exist.
- Transitions, 3D Particles and Aurora are unavailable until a corresponding model and renderer exist.
- Disabled entries must explain the missing engine and cannot mutate the project.

## 9. Vector tools

- Provide a compact tool picker.
- Draw with Points uses the existing editable vector path workflow.
- Rectangle, Ellipse, Polygon and Star create supported shape layers.
- Import SVG and Import Layered PSD remain unavailable until safe parsers/importers and model mappings exist.
- Do not imply that the current point-path tool is a full vector illustration engine.

## 10. Move & Transform

Recreate the annotated Move & Transform reference:

- Compact title and close/confirm actions.
- Horizontal Move, Rotate, Scale and Skew mode tabs.
- Numeric value readouts directly above the control surface.
- Keyframe and Graph Editor actions in the left utility rail.
- More options and property utilities in the left rail.
- Large central direct-manipulation surface.
- Fine mode remains available on the trackpad surface.
- Keep anchor-point editing accessible without confusing it with position.
- All changes use existing transform/keyframe transactions and preserve undo/persistence.

## 11. Graph Editor

The Graph Editor must distinguish three modes:

- Value Graph: property values over composition time.
- Speed Graph: rate of change over composition time.
- Easing Curve: normalized interpolation/easing curve.

Use a central graph canvas with compact property selection, a left utility rail and contextual graph/preset controls. Preserve frame-accurate keyframe selection and dragging, multi-select, snapping, Bezier handles, temporal speed/influence, spatial tangents, roving behavior, undo and persistence.

The same graph viewport and time conversion must remain synchronized with the timeline. Do not replace the real graph engine with static curve artwork.

## 12. Effects and precomposition

### Effects
- Compact effect stack.
- Clear enable/disable state.
- Reorder and remove controls.
- Contextual parameter inspector.
- Preserve installed package management, parameter definitions and renderer contracts.
- Do not imply that built-in and package effects can be interleaved if the current project model stores them separately.

### Precomposition
- Contextual layer actions.
- Open, create, rename and manage nested compositions using the existing composition engine.
- Preserve hierarchy, timing, keyframes, media references, mattes and project serialization.

## 13. Export

The video export UI must reflect the actual engine contract. Current supported video output is MP4/H.264 with configured dimensions, frame rate and bitrate. Do not show HEVC as selectable until an HEVC writer path is implemented.

Flow project package export/import is supported through the project package service. PNG stills, image sequences and GIF output must remain listed as unavailable until dedicated export engines exist. Export progress, cancellation, queue behavior, storage checks and audio muxing must remain connected to the current services.

## 14. Adaptive behavior

### iPhone
- Compact navigation and tool dock.
- Bottom sheets and popovers.
- Preview/timeline vertical allocation adapts to device height and orientation.
- Contextual controls replace the active workspace region when necessary.
- Minimum touch targets remain usable.

### iPad
- More timeline tracks and layer metadata visible.
- Optional expanded inspector and navigation rail.
- More simultaneous workspace regions where width permits.
- Pointer and keyboard support.
- Never scale the iPhone layout uniformly; reflow it.

Compact, expanded and immersive editor modes share selection, viewport, playhead, zoom, playback and edit state.

## 15. Implementation and compatibility contract

- Native Swift and SwiftUI, iOS/iPadOS 17 compatible.
- Preserve project schema and backwards compatibility.
- Preserve media import/storage, composition model, timeline commands, history, compositor, Metal preview, effects ABI, audio engine and export engine.
- Keep presentation code separate from domain and rendering services.
- Extract reusable components instead of growing monolithic view bodies.
- Keep existing user work and branch history intact.
- Add tests for every newly wired action and keep UI state changes undoable/persisted where applicable.
- Run XcodeGen validation, simulator build and tests through GitHub Actions. Physical-device claims require physical-device testing.

## 16. Normative reference inventory

See docs/References/README.md for descriptive filenames and the screen-by-screen reference list. The annotated Move & Transform image is normative for control placement. See docs/UI-ENGINE-COVERAGE.md for supported and unavailable engine capabilities.


## 17. Home and creation refinement (2026-12-24)

The Flow icon is the source of the refreshed palette. Use the coral-pink central mark as the primary accent over deep violet-black surfaces. Do not retain the former electric-blue default. The Home welcome banner must use the supplied 2400 × 1200 image asset at a compact display height; preserve its 2:1 ratio and do not stretch it.

The Home recent-project card is a compact media-first card. Display the project thumbnail, aspect ratio, project name, dimensions and a stable last-edited label. The label is computed when the view renders, not driven by a periodic timer: "Just now", minute-relative text, then a calendar date.

The project-library After Effects import menu item remains visible but disabled until conversion is implemented and validated. Do not present a working import affordance.

The project creation sheet is titled "New Composition". Its aspect preview remains compact and visibly reflects the current aspect ratio with a spring transition. Aspect choices live behind one compact Change menu. Custom background selection is opened from a plus button after the built-in swatches.

Patch notes are maintained in `FlowEditor/Resources/PatchNotes.json` and decoded at runtime. Updating release notes must not require editing Swift source. Settings should be grouped by purpose: project defaults, editor behavior, appearance, playback/performance, export, storage/cache, diagnostics, and about/support.

Timeline sizing must account for the available workspace height exactly once. Do not subtract the top editor header twice when calculating the maximum timeline height.


## Home welcome banner asset

Add the supplied 2400 × 1200 banner image at:

`FlowEditor/Assets.xcassets/WelcomeBanner.imageset/WelcomeBanner.png`

Create the imageset directory and add this `Contents.json` alongside the image:

```json
{
  "images": [
    {
      "filename": "WelcomeBanner.png",
      "idiom": "universal"
    }
  ],
  "info": {
    "author": "xcode",
    "version": 1
  }
}
```

Keep the filename exactly `WelcomeBanner.png`. Xcode compiles the image through the asset catalog; do not add it as a separate project resource. The Home welcome card displays it in a compact 112 × 56 point frame using aspect-fill cropping. The image is intentionally not committed yet, so the asset catalog stays build-safe until the artwork is supplied.

## App customization

Settings now groups preferences into collapsible categories: Create, Customize, Edit, Export, Playback, Manage, System, and About. App Customization includes installed font family selection, global inherited text sizing, compact/comfortable spacing tokens, app accent presets and a custom accent colour, reduced motion, and interface haptics. These preferences are stored in UserDefaults using the `flow.customization.*` keys and persist across launches. Shared typography tokens and inherited SwiftUI text use the selected font; explicit one-off font declarations may continue to use their declared face until migrated to the shared typography system.


## 18. Onboarding, customization and support refinement (2026-12-24)

- First launch presents a three-page onboarding: animated Flow welcome, Create/Build/Animate/Export introduction, and theme selection (Flow Default selected initially, White Theme, Dark Theme (OLED)).
- Onboarding supports swipe, automatic progression and arrow navigation; Reduce Motion disables decorative motion.
- Choosing White Theme triggers the requested achievement toast.
- All Settings sections start closed.
- Density offers Default and Compact; shared tokens and participating layouts update live without scaling the whole screen or shrinking touch targets.
- TTF, OTF and TTC fonts can be imported from Files. Imported font selection is staged and applied at next app launch.
- Reduce Interface Motion controls the New Composition aspect preview.
- Help & Support provides practical guides and an email bug report to officialtoxxictech@gmail.com with device/app metadata. Device Information remains in Settings.
- Patch-note releases are collapsible and closed by default; changes carry New, Fixed, Improved, Removed or Changed flags.
- Project timestamps are stable labels, Home cards are compact with an Open Project action, and package copy describes only user-relevant contents.
- Project import, duplication and deletion use the shared toast system.


## 15. FLOW Intelligence / AI workspace

The AI destination keeps the shared Flow brand header and bottom navigation. Its content is a dedicated visual-analysis workspace, not a chatbot.

- Introduce the workspace with a compact FLOW INTELLIGENCE label, a short creative headline and an on-device indicator.
- Feature the first genuinely implemented workflow: still-image Person Cutout.
- Show a compact two-column quick-tool grid and a categorized Apple Vision library.
- Categories: Cutout & Segmentation, Motion & Tracking, Recognition, Pose & Movement, and Image Intelligence.
- Every tool has an explicit status. Only a complete, tested workflow is labelled available; SDK availability alone is not sufficient.
- Tool detail screens explain input requirements, show progress and errors, and preserve source media.
- Recent activity remains an honest empty state until persistent operation records and result references are implemented.
- Use existing FlowTheme and FlowSpacing tokens. Respect the active theme, accent, font, density and reduced-motion preference.
- AI analysis is on-device by default. No cloud upload or generative-AI claim is implied by Apple Vision.


## FLOW Intelligence workspace

The AI page is a standalone visual-analysis workspace, not a chatbot and not an editor mode. It uses the shared FLOW header/dock and semantic theme. Tools are grouped by Cutout & Segmentation, Motion & Tracking, Recognition, Pose & Movement, and Image Intelligence.

Each tool opens a dedicated workflow: choose media, configure analysis, process, preview, then export. Supported outputs can be saved to Photos, shared through the system share sheet, or copied into a selected FLOW project's media bin. Project insertion only adds a media asset; it does not create a timeline layer or mutate the composition. History displays completed and failed operations.

Tool availability must reflect verified end-to-end capability, not merely the existence of a Vision request. Show accurate format limitations, especially that transparent HEVC output requires encoder support and is currently silent.


## 19. Editor workspace vertical budget (2026-12-24)

The compact editor workspace uses `EditorWorkspaceLayoutMetrics` to derive preview and timeline heights from the safe-area-constrained workspace after the active bottom dock. The default allocation targets at least a 30% reduction in preview height against the previous 19%-timeline baseline, subject to minimum preview and timeline sizes. The 40% compact / 42% expanded timeline preference remains a floor, not a substitute for the baseline comparison. Very short landscape workspaces retain the minimum canvas and ruler sizes that physically fit.

A user-resized timeline height takes precedence over the default allocation while it fits, and is clamped when the device orientation or available height changes. The composition canvas uses minimal vertical inset, aspect-fit geometry, centred placement and clipping at the preview boundary so zoom cannot overlap the transport or timeline.

The layout calculation is independent of device model and is covered by unit tests across phone/tablet workspace heights, compact landscape sizing, saved-height clamping and non-finite input. Simulator screenshot review remains required before visual acceptance.

The editor's bottom tool/layer dock participates in the vertical stack instead of floating over the timeline. The workspace GeometryReader measures the remaining area after the active dock's intrinsic height, so changing between the tool dock, selected-layer actions and multi-selection controls does not hide timeline rows. Contextual inspector panels overlay the reserved dock area without changing the underlying workspace's timeline/preview geometry.


## 21. Preview modes and short-height workspace behavior (2026-12-24)

- Fit uses aspect-fit geometry; Fill uses aspect-fill and clips to the preview bounds; 100% maps composition pixels to display points using the active display scale.
- Preview Navigation is a transient mode available only when no layer is selected. Pan, pinch zoom and double-tap reset require this mode, respect the scale lock, and yield while anchor-point or motion-path editing overlays are active. Navigation gestures do not change layer transform properties. Fit resets pan; explicit Fit/Fill/100% and zoom menu commands remain available independently.
- Short-height workspaces use a reduced preview minimum and timeline minimum so the ruler remains visible in landscape instead of forcing the timeline below its own usable height.
- The preview fit calculation subtracts its own horizontal and vertical insets before computing composition geometry, preventing the frame from being clipped by its container padding.


## 22. Editor workspace layout tokens (2026-12-24)

The editor uses EditorWorkspaceLayoutMetrics for the workspace's vertical budget and shared geometry: transport and resize heights, timeline header/ruler/row sizes, label/reorder/track-control widths, marker hit targets, transport group widths and button targets, and tool-dock dimensions. Preview insets and aspect calculations live in EditorPreviewCanvasMetrics. Global color, typography and spacing continue to come from FlowTheme and FlowSpacing. Workspace sizing is measured from the safe-area-constrained content after the bottom dock, rather than assuming a device-specific screen height.


## 20. Toolbar responsiveness, ruler density and editor session state

The project title remains the primary toolbar label. Composition dimensions and frame rate use a width-aware metadata fallback so compact iPhone widths retain the settings and export actions without horizontal overflow. Toolbar actions expose stable accessibility identifiers; exact icon ordering and pixel spacing must still be compared with a current Alight Motion capture before claiming visual parity.

Ruler intervals follow a 1-2-5 progression. At high zoom, divisions are integer frame multiples; at lower zoom, divisions use readable time intervals. The target minimum label separation is 64 points, and every division maps to a frame boundary at the active composition frame rate.

Editor presentation state is separate from the project document. A project-scoped session snapshot preserves the active composition, selection, playhead, timeline viewport/follow mode, preview viewport, selected tool, workspace mode and active inspector. The snapshot is saved on scene inactivity/background and workspace close, then restored after the project timeline is initialized. Stale selections are discarded. Transient gestures and in-flight edits are never restored as active operations.
