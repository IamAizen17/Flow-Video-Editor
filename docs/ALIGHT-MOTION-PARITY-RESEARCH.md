# Alight Motion Editor Parity Research

> Research date: 2026-12-18  
> Target application: Flow Video Editor, iOS/iPadOS 16+  
> Implementation branch: \`rebranding\`  
> Reference product: Alight Motion for iPhone/iPad  
> Goal: reproduce the reference editor's information architecture, screen composition, control placement, editing workflows, gestures, state transitions and interaction feedback as closely as the available evidence permits. Flow retains its own rendering, media, audio, effects and project engines.

## 1. Product decision and non-negotiable implementation contract

Flow's editor is to follow Alight Motion's mobile editor as the reference product, not merely borrow generic motion-editor conventions. The existing statement in TASK.md that this is not a pixel-level reference implementation is superseded for the editor UI scope.

- Treat the supplied images in \`docs/References\` as binding visual requirements for the screens they depict.
- Treat the current Alight Motion iOS app as the behavioural reference for all editor screens and interactions.
- Reproduce the same hierarchy, screen regions, toolbar placement, control density, panel navigation, timeline presentation, selection model, gestures, menus, labels where appropriate, animation feedback and state transitions.
- Do not invent an Flow-specific editor layout, floating dock, new control arrangement, alternate panel taxonomy, oversized cards, decorative banners, arbitrary gradients, or redesigned interaction patterns.
- Do not "improve" a reference pattern by replacing it with a different pattern. First match the reference. Any platform adaptation must be limited to unavoidable iOS system conventions, safe areas, accessibility and device-size constraints.
- Use Flow branding only where the reference app has a product identity/logo location. Do not let branding change editor geometry or control hierarchy.
- Preserve the existing Flow composition model, timeline engine, Metal preview, compositor, effects runtime, audio engine, project persistence and export pipeline. UI work must call existing engine APIs; it must not fake engine functionality.
- Every visible control must have a defined state transition and a working action. No decorative/inert controls.
- Every edit must be transactional, undoable, saveable, frame-accurate and restored after reopening.
- No speculative implementation based on generic editor intuition. If reference evidence is missing, mark the behaviour as unknown and capture it from the running Alight Motion app before coding.
- No visual acceptance based only on source-code review. Compare actual iPhone screenshots and interaction recordings side by side.

This is a compatibility/reimplementation effort. Recreate observable workflows and visual structure; do not copy Alight Motion source code, private assets, trademarks, proprietary effect implementation or private project data.

## 2. Evidence quality and limits

### Confirmed by official Alight Motion material

1. Alight Motion is a layer-based mobile motion-design/compositing editor. Official product material lists graphics, video and audio layers; vector and bitmap support; keyframe animation; parenting; camera objects; grouping and masking; color adjustment; easing curves; bookmarks; motion blur; MP4/GIF/PNG-sequence/still export; project packages; fills, borders, shadows, strokes; custom fonts; and copy/paste of layers or styles.
2. The official quick-start guide describes the core workflow as Add, Adjust, Animate. It explicitly warns that menus may differ between versions and devices.
3. Keyframe easing applies to keyframe-capable properties including position, scale, rotation, color and opacity. The Curve Editor is opened from a control in the property UI; the playhead must sit between two keyframes to expose that segment's curve. Presets and manually dragged Bezier handles are supported. Each adjacent keyframe pair has its own curve. Advanced types include Bounce, Elastic, Cyclic, Random, Steps and Elastic Steps. Overshoot can be enabled. Curves can be copied/pasted, including to all keyframes of the selected property.
4. Preview pan/zoom is a distinct mode. When no layer is selected, a magnifier-mode toggle enables two-finger pinch zoom and pan. A two-finger double tap recenters to 100%; repeating it restores the previous zoom/pan. With a layer selected, two-finger gestures manipulate the selected layer instead. Preview zoom is also available in View Options. Active Camera View recenters to 100% and restores the prior preview state when disabled.
5. Project settings can be opened from the top-right settings control in an open project. Changing dimensions/settings may shift layer alignment, so the operation needs clear state and preview feedback.
6. iOS audio import is documented as Add (+) > Audio > View All > Files after the file is available to the app. Video-layer audio extraction is available from the layer overflow menu.
7. Layer parenting is a one-parent/many-children relationship. Parent position, rotation and scale affect children; hierarchy chains are supported; timeline stacking order does not define parent relationships. A child cannot parent itself. Null objects are invisible control layers suitable for parenting.
8. Camera objects have position, rotation, scale and Z depth, can be keyframed, can parent/track other layers, and support Active Camera View, focus blur and fog. The active camera is determined by timeline order; disabling an active camera changes which camera is used.
9. Performance guidance recommends controlling expensive effects, disabling layer visibility when appropriate, matching source resolution/frame rate to project needs, and using reduced preview quality on Android. The official guide says the reduced-quality preview toggle is unavailable on iOS because iOS manages preview resolution automatically.
10. Elements are reusable linked components available in a separate Projects > Elements area and in the Add menu. Elements can be edited, converted to groups, customized through exposed text/properties, created from groups, shared, and retimed with Freeze, Stretch, Loop, Loop & Stretch, Blank or Off behaviour. Intro/outro marks define the retimed middle section.
11. Project packages are the documented backup/share mechanism, using an export action that produces a link and QR code. The exact cloud/service workflow may vary by app version and region.

### Not established by public documentation

Public docs do not specify every pixel dimension, exact current iOS toolbar icon, all timeline row heights, exact hit target sizes, every layer long-press action, every selection gesture, every panel animation duration, every menu order, all default project settings, or every current app-version-specific screen. The quick-start guide explicitly says menu layouts vary by app version/device.

These details must be captured from the installed Alight Motion iOS app. Do not fill the gaps with invented UI.

### Required reference capture set

Capture the current iPhone Alight Motion app version, device model, iOS version, orientation, display zoom and text-size setting. Save uncropped screenshots and short screen recordings under a new, clearly versioned reference folder. Record the action sequence and resulting state for every recording.

Required captures:
- Home and bottom navigation.
- Projects list, project context menu, multi-select, sorting/filtering if present, Elements tab.
- New project sheet, all aspect-ratio/resolution/frame-rate/background controls and creation transition.
- Empty editor, editor with one video, one image, one text layer, multiple layers, audio, nested group and selected layer.
- Main preview and timeline at compact/expanded/full available states; portrait and landscape.
- Add menu and every category/submenu.
- Layer selection, deselection, multi-select, long-press, drag reorder, overflow menu.
- Timeline ruler, playhead scrub, viewport pan, pinch zoom, playback follow, markers/bookmarks, snapping, clip move, trim, split, duplicate and delete.
- Every property panel: Move & Transform, Color & Fill, Border & Shadow, Blending & Opacity, Effects, Text, Shape, Audio, Speed/Time Remapping, Parenting, Camera, Group/Mask and Element Properties.
- Keyframe creation, navigation, selection, drag, copy/paste/delete, easing preset, manual curve, overshoot and graph editor.
- Effect browser, effect stack, effect parameter editor, copy/paste effect/style and effect reordering.
- Export/share sheet, video settings, codec/quality/resolution/frame rate, GIF, PNG sequence, still image and project package.
- Keyboard open/close states, numeric field editing, confirmation, cancellation, undo/redo, autosave/reopen.
- Empty/loading/error/success states and system permission prompts.

## 3. Reference product architecture and interaction model

### 3.1 Application-level navigation

The public listing and tutorial material show a project-oriented app with a creation entry point and project/template/element workflows. Exact current iOS tab labels/order must be captured from the installed app rather than assumed from older tutorials.

Tasks:
- [ ] Capture the current iOS home and bottom navigation exactly.
- [ ] Record tab order, labels, selected/unselected icon states, navigation transitions and safe-area behaviour.
- [ ] Reproduce the current project-list and reusable-elements navigation model.
- [ ] Match project card/list density, thumbnail proportions, metadata, overflow actions and multi-select behaviour.
- [ ] Match create-project entry point and the exact transition into project setup.
- [ ] Match project open, return-to-list, unsaved-change and recovery behaviour.
- [ ] Remove Flow-only home/dock patterns if they conflict with captured reference screens.

### 3.2 New project setup

Confirmed product capabilities include user-configurable project resolution and frame rate. Existing project settings are opened from the top-right of the editor. Exact sheet layout and default values require capture.

Tasks:
- [ ] Capture the complete new-project sheet at the reference app version.
- [ ] Match sheet height, presentation style, field order, selection controls, preview, spacing, typography and button position.
- [ ] Match aspect-ratio presets and custom ratio entry.
- [ ] Match resolution presets and custom dimensions.
- [ ] Match frame-rate choices and any custom value handling.
- [ ] Match background colour/transparent background choices where exposed.
- [ ] Match project name handling, default name and validation.
- [ ] Match Create/Cancel state transitions and creation animation.
- [ ] Verify created composition dimensions, frame rate, background and duration are reflected by the engine.
- [ ] Match the in-editor settings entry point and settings categories.
- [ ] Test changing format on a populated project and explicitly handle alignment changes.

### 3.3 Main editor shell

The editor is a unified preview + timeline + contextual editing workspace. It must not become a generic desktop-style inspector UI squeezed into a phone.

Tasks:
- [ ] Measure the reference editor's top bar, preview region, contextual controls, timeline header, ruler, layer rows and bottom controls.
- [ ] Match the exact relative order and grouping of editor controls.
- [ ] Match the reference preview-to-timeline split and the way it changes when property tools are opened.
- [ ] Match how a selected layer changes the available controls and visible panel.
- [ ] Match back, project title, settings, export and overflow placement.
- [ ] Match transport controls, playhead/time display and undo/redo placement.
- [ ] Match Add (+) entry point and its relationship to the timeline.
- [ ] Match selected/unselected/disabled/pressed/playing/loading states.
- [ ] Match contextual panel presentation, dismissal and back-navigation.
- [ ] Ensure the timeline and preview remain usable at the smallest supported iPhone viewport.
- [ ] On iPad, follow the actual iPad reference rather than stretching the phone layout arbitrarily.
- [ ] Do not insert an Flow header, welcome banner, floating buttons or extra dock into the editor unless the reference shows the same element.

### 3.4 Preview canvas and view options

Confirmed behaviour: explicit Pan and Zoom mode, two-finger pan/pinch when no layer is selected, two-finger double-tap recenter to 100%, repeat to restore prior state, View Options zoom control, and Active Camera View state restoration.

Tasks:
- [ ] Match preview canvas background, composition bounds, checkerboard/transparent presentation and framing.
- [ ] Match fit-to-screen behaviour and zoom percentages.
- [ ] Implement explicit Pan and Zoom mode.
- [ ] When Pan and Zoom mode is active and no layer is selected, implement two-finger pan and pinch around the gesture centroid.
- [ ] Implement two-finger double-tap recenter to 100% and restore-previous-state toggle.
- [ ] When a layer is selected, route gestures to the selected layer exactly as the reference does.
- [ ] Match the View Options panel and its zoom control.
- [ ] Implement Active Camera View recenter/restore semantics.
- [ ] Match selection outlines, transform handles, anchor controls, rotation affordances and snapping guides.
- [ ] Keep overlay controls out of the composition render and export.
- [ ] Ensure preview zoom/pan never changes composition data.

### 3.5 Add-layer flow

Official product information confirms multiple graphics/video/audio layers, vector/bitmap, text, shapes, cameras, nulls, groups, masks and reusable elements. Official iOS audio docs confirm Add (+) > Audio > View All > Files.

Tasks:
- [ ] Capture Add (+) menu's exact current tabs, categories, ordering and layout.
- [ ] Match category icons, thumbnails, labels, search and back navigation.
- [ ] Match Media browser, source tabs, permission prompts, import selection and multiple selection.
- [ ] Match Audio browser and Files integration.
- [ ] Match Shape picker and shape presets.
- [ ] Match Text creation and text editor entry.
- [ ] Match Object category including Camera and Null.
- [ ] Match Elements browser and linked-element insertion.
- [ ] Match Vector Drawing and freehand entry points.
- [ ] Match add confirmation, immediate timeline insertion, selection and playhead placement.
- [ ] Preserve original source media and project references.
- [ ] Verify every add category creates the correct Flow model object and can be edited/rendered/exported.

### 3.6 Timeline and layer stack

The timeline is the highest-priority parity surface. It must match the reference's visual grammar and interaction model rather than Flow's current invented layout.

Tasks:
- [ ] Capture reference ruler labels, tick spacing, row order, row height, separators, clip appearance, thumbnails, waveform, keyframe glyphs and playhead.
- [ ] Match the relationship between layer headers and their corresponding timeline lanes.
- [ ] Match the root composition/background row if present in the reference.
- [ ] Match video, image, text, shape, group, audio, camera, null and element track presentations.
- [ ] Match the layer stacking order and how visual/audio tracks are grouped.
- [ ] Match the selected layer highlight and selected clip highlight.
- [ ] Match layer name truncation, type icons and thumbnails.
- [ ] Match visibility, lock, solo/mute and other row controls exactly as captured.
- [ ] Match layer header tap, clip tap, long-press and multi-select.
- [ ] Match the layer context toolbar/menu and its exact actions/order.
- [ ] Match duplicate, copy, paste, delete, split, group, ungroup, reorder and extract-audio actions where available.
- [ ] Match layer reorder drag affordance, insertion indicator, auto-scroll and commit feedback.
- [ ] Match clip-body movement and left/right trim affordances.
- [ ] Match clip split at playhead and source-boundary rules.
- [ ] Match timeline zoom levels, pinch anchor, horizontal scroll, ruler scrub and playback-follow.
- [ ] Ensure horizontal viewport movement and playhead movement are distinct, unless the captured reference explicitly couples them for a particular gesture.
- [ ] Match snap guides and snapping to playhead, clip edges, markers and keyframes.
- [ ] Match marker/bookmark add, select, rename/edit and delete flows.
- [ ] Match empty timeline and dense multi-track states.
- [ ] Support vertical scrolling without losing horizontal timeline position.
- [ ] Ensure no timeline panel can exceed the available screen or push essential controls offscreen.
- [ ] Use measured reference dimensions and responsive constraints; do not choose arbitrary percentages/minimum heights.
- [ ] Validate portrait, landscape, iPhone 11 and iPad layouts.

### 3.7 Layer selection and contextual property panels

The official workflow is Add, Adjust, Animate. The quick-start material describes adding and adjusting layers before animation. Exact property panel layout must be captured.

Tasks:
- [ ] Capture every property-panel entry point and return path.
- [ ] Match panel header, title, close/back affordance, section order, tab layout and scroll behaviour.
- [ ] Match property rows, sliders, numeric values, increment/decrement controls and toggles.
- [ ] Match property-specific keyframe buttons and current-keyframe states.
- [ ] Match how opening a property panel changes the timeline to show that property's keyframes.
- [ ] Match numeric field focus, keyboard type, decimal formatting, commit/cancel and keyboard dismissal.
- [ ] Match reset-to-default and copy/paste-value actions.
- [ ] Match live preview update while dragging or typing.
- [ ] Ensure the selected property and timeline lane remain synchronized.
- [ ] Preserve scroll position when switching values within the same panel where the reference does.
- [ ] Keep panel edits undoable and persisted.

### 3.8 Move & Transform

Official support material confirms Position, Scale, Rotation and Anchor controls and precise numeric editing. The user's supplied Move & Transform references are binding for the panel layout.

Tasks:
- [ ] Recreate the supplied MoveTransform-Panel reference layout and annotated requirements.
- [ ] Match Position, Scale, Rotation and Anchor selection/navigation.
- [ ] Match the two-axis/single-axis scale linking behaviour and controls.
- [ ] Match numeric value format, units, decimal precision and slider/control-pad behaviour.
- [ ] Match direct manipulation handles in preview.
- [ ] Match anchor/pivot visualization and reposition gesture.
- [ ] Match rotation gesture, snapping and numeric entry.
- [ ] Match keyframe add/remove/current/previous/next controls per property.
- [ ] Match the property-specific timeline lane and keyframe glyph state.
- [ ] Match easing/curve entry point and selected-segment logic.
- [ ] Verify position, scale, rotation and anchor values map to existing Flow transform engine without coordinate drift.
- [ ] Verify undo/redo and reopen persistence for each property.

### 3.9 Keyframes, easing and Graph Editor

Officially documented behaviours are detailed above. This section is a hard requirement, not a cosmetic graph redesign.

Tasks:
- [ ] Match keyframe glyph shapes, active-property contrast, inactive-property dimming and selected states.
- [ ] Match add, remove, previous, next and current-keyframe actions.
- [ ] Match property-lane expansion/collapse and timeline alignment.
- [ ] Match keyframe drag, snapping, multi-selection and copy/paste/delete.
- [ ] Match the Curve Editor entry control and panel transition.
- [ ] Match curve visibility only when the playhead is between the relevant adjacent keyframes.
- [ ] Match per-segment curve model: N keyframes produce N-1 interpolation segments.
- [ ] Match cubic Bezier handle placement, drag sensitivity, constraints and overshoot.
- [ ] Match preset easing controls and all documented advanced easing types.
- [ ] Match copy curve, paste curve and paste to all keyframes in the selected property.
- [ ] Match graph axes, labels, grid, selected property, playhead and keyframe markers from supplied graph references.
- [ ] Distinguish value graph from speed graph using the reference's exact controls and semantics.
- [ ] Keep graph time range, timeline viewport, selected keyframe and playhead synchronized as the reference does.
- [ ] Ensure graph edits modify the same keyframe data used by preview and export.
- [ ] Add deterministic interpolation tests for all easing types and boundary cases.

### 3.10 Effects browser and effect stack

Official product material confirms a large composable effects library. The official guide describes opening an effect's Guide from the effect browser/panel. Effects can interact with animation, parenting and compositing.

Tasks:
- [ ] Capture Effects panel and Effect Browser layouts, categories, search, favorites and detail views.
- [ ] Match Add Effect entry point and return path.
- [ ] Match effect card/list presentation, category grouping, labels and thumbnails.
- [ ] Match effect stack ordering and reorder gestures.
- [ ] Match effect enable/disable, delete, duplicate and overflow actions.
- [ ] Match per-effect parameter controls, grouping, units, keyframe affordances and reset.
- [ ] Match effect guide/help entry point.
- [ ] Match effect copy/paste and style-copy semantics where available.
- [ ] Match effect selection and its associated keyframe lanes.
- [ ] Match effects that operate on the layer versus those that affect parent/child transforms.
- [ ] Connect every UI parameter to the existing Flow effect manifest/runtime; no fake preview-only values.
- [ ] Preserve effect package identity, versioning, serialization and import compatibility.
- [ ] Verify preview/export parity for every supported effect and failure handling for unsupported effects.

### 3.11 Text, shapes, vector drawing and color

Official product material confirms custom fonts, vector/bitmap editing, solid/gradient/media fills, borders, shadows and strokes. Detailed panel layouts require capture.

Tasks:
- [ ] Match Text layer creation, text editor, font browser and font import flow.
- [ ] Match text input, alignment, spacing, size, style, fill, stroke, shadow and background controls.
- [ ] Match on-canvas text selection and bounding handles.
- [ ] Match text property keyframing and text animator entry points where supported.
- [ ] Match Shape picker, shape creation, path editing and shape-specific properties.
- [ ] Match vector drawing/freehand tools, brush controls, path closure and edit handles.
- [ ] Match Color & Fill panel, solid colour, gradients, media fill and opacity.
- [ ] Match Border & Shadow controls and their ordering/enable states.
- [ ] Match Blending & Opacity panel and blend-mode picker.
- [ ] Match color picker, eyedropper if present, recent colours and exact numeric entry.
- [ ] Ensure all values map to Flow shape/text/vector models and renderer.

### 3.12 Groups, masks, parenting, nulls, cameras and elements

Confirmed behaviours:
- Parenting is one-way; a layer has at most one parent and can have multiple children; parent transforms affect descendants; timeline order does not define parentage.
- Null objects are invisible control layers.
- Cameras define rendered view, can be animated and support focus blur/fog; active camera selection follows timeline order.
- Elements are reusable linked components and can be converted to groups. Element retiming supports Freeze, Stretch, Loop, Loop & Stretch, Blank and Off, with intro/outro marks.

Tasks:
- [ ] Match group and ungroup selection gestures and action placement.
- [ ] Match group hierarchy, expand/collapse and nested editing navigation.
- [ ] Match mask creation, mask source selection, mask mode and edit workflow.
- [ ] Match parenting control, parent picker, none/unparent action and hierarchy indicators.
- [ ] Match null-object add flow and preview wireframe.
- [ ] Match camera add flow, Active Camera View, camera controls and multiple-camera order.
- [ ] Match camera focus blur/fog panels and their property controls.
- [ ] Match Elements list, create, add, edit original, convert to group, rename, duplicate and delete.
- [ ] Match linked element updates across projects.
- [ ] Match element resolution/frame-rate/background settings and retiming modes.
- [ ] Match intro/outro mark placement and retiming feedback.
- [ ] Test hierarchy cycles, missing parents, deleted parents and nested composition persistence.

### 3.13 Audio editing

Official iOS docs confirm adding audio via Add > Audio > View All > Files; a video layer can expose Extract Audio in its overflow menu. Full timeline waveform and audio panel details need capture.

Tasks:
- [ ] Capture Add Audio browser and iOS Files integration.
- [ ] Match audio track row, waveform, clip selection and clip context menu.
- [ ] Match audio volume, pan, mute, fades, trim, split, duplicate and delete controls where exposed.
- [ ] Match audio keyframes/automation and its graph representation.
- [ ] Match extract-audio from video layer.
- [ ] Match source audio import, relink and missing-file states.
- [ ] Preserve sample rate/channel conversion and playback-rate semantics in Flow's audio engine.
- [ ] Verify audio preview and exported mux stay synchronized after trim, move, split and retime.

### 3.14 Export and sharing

Official product material lists MP4, GIF, PNG sequences and stills, plus project packages. Official support documents export-from-project-list as a lower-resource path and settings for codec, resolution, frame rate and quality.

Tasks:
- [ ] Capture editor export entry point and project-list export entry point.
- [ ] Match export format chooser, rows, icons, details and transition.
- [ ] Match Video export settings including dimensions, frame rate, codec and quality/bitrate.
- [ ] Match GIF, PNG sequence and still-image export options and settings.
- [ ] Match project package export and its progress/completion/share result.
- [ ] Match export progress, cancel, completion, error and retry states.
- [ ] Match save-to-Photos/Files/share-sheet destinations and permissions.
- [ ] Match export summary metadata and ensure values are interpolated correctly.
- [ ] Verify exports use full render quality independent of preview quality.
- [ ] Verify output dimensions, frame rate, duration, audio and alpha/format support.
- [ ] Preserve lower-memory export paths and report actionable resource errors.

## 4. Existing Flow reference set

The following supplied references are already in the repository and must be used as screen-specific acceptance criteria:

- \`docs/References/Editor-Workspace-Timeline-Preview.png\`
- \`docs/References/Precomposition-LayerActions.png\`
- \`docs/References/MOVE AND TRANSFORM/MoveTransform-Panel.jpeg\`
- \`docs/References/MOVE AND TRANSFORM/MoveTransform-Annotated-Requirements.jpeg\`
- \`docs/References/GraphEditor-ValueGraph-EasingCurve.png\`
- \`docs/References/GraphEditor-ValueGraph-KeyframeCurve.png\`
- \`docs/References/GraphEditor-SpeedGraph.png\`
- \`docs/References/GraphEditor-Bezier-Value-Curve.jpeg\`
- \`docs/References/GraphEditor-Value-Curve-Controls.jpeg\`
- \`docs/References/EffectsPanel-EffectStack.png\`
- \`docs/References/ElementPicker-Library.png\`
- \`docs/References/ShapePicker-Library.png\`
- \`docs/References/VectorDrawing-ToolPicker.png\`
- \`docs/References/ProjectSettings-Format-Preview.png\`
- \`docs/References/ProjectSettings-General-MotionBlur.jpeg\`
- \`docs/References/ExportAndShare-OutputFormats.png\`
- \`docs/References/ExportSettings-VideoEncoding.png\`
- \`docs/References/NewProject-EmptyComposition-Workspace.jpeg\`

Do not treat these as loose inspiration. Create a reference-to-screen-to-component mapping and mark each image complete only after a screenshot comparison.

## 5. Implementation plan and priority order

### P0 — Reference capture and parity specification
- [ ] Record exact Alight Motion iOS app version and test device/OS configuration.
- [ ] Capture all required screens and interaction recordings in Section 2.
- [ ] Annotate screen regions, relative dimensions, typography hierarchy, spacing, icons, colours, touch targets and panel transitions.
- [ ] Create an interaction state diagram for editor entry, layer selection, property editing, timeline operations, graph editing and export.
- [ ] Create a reference matrix: reference capture -> Flow screen -> SwiftUI view -> state owner -> engine API -> test.
- [ ] Mark each behaviour as confirmed, inferred or unknown. Unknown items block implementation rather than invite invention.
- [ ] Replace contradictory legacy UI direction statements in project docs with this parity contract.

### P1 — Main editor shell and timeline visual parity
- [ ] Rebuild the editor shell to match the captured iPhone editor screen.
- [ ] Match preview/timeline proportions, transport, ruler, layer headers, rows, clip shapes, keyframe marks and menus.
- [ ] Implement exact selection and deselection states.
- [ ] Implement layer context actions and menu hierarchy.
- [ ] Implement clip move, trim, split, duplicate, reorder, markers and snapping.
- [ ] Implement viewport pan/zoom and playhead semantics from observed gestures.
- [ ] Validate compact, expanded, landscape and iPad states.
- [ ] Remove all editor-specific UI that does not exist in the reference or in supplied Flow reference images.

### P2 — Contextual property panels
- [ ] Match Move & Transform reference 1:1 in hierarchy and control placement.
- [ ] Match Color & Fill, Border & Shadow and Blending & Opacity.
- [ ] Match Effects browser, effect stack and parameter panels.
- [ ] Match Text, Shape, Vector Drawing and Audio panels.
- [ ] Match panel open/close/back/scroll/keyboard transitions.
- [ ] Bind every property control to the actual model/engine and transactional edit API.

### P3 — Keyframe and graph parity
- [ ] Match keyframe glyphs, lane expansion and property selection.
- [ ] Match curve editor and value/speed graph layouts.
- [ ] Implement preset/manual Bezier, advanced easing, overshoot and curve copy/paste.
- [ ] Synchronize timeline, graph, preview and playhead.
- [ ] Add interpolation and UI interaction tests.

### P4 — Composition objects and advanced editing
- [ ] Match groups, masks, parenting and null objects.
- [ ] Match camera object workflows and active camera view.
- [ ] Match reusable Elements and retiming.
- [ ] Match text/vector workflows and audio extraction/automation.
- [ ] Complete effect stack parity and effect package integration.

### P5 — Project setup, library and export parity
- [ ] Match home/project navigation and project list.
- [ ] Match New Project and existing Project Settings.
- [ ] Match project package, export format and encoding settings.
- [ ] Match empty, loading, error and success states.
- [ ] Verify import/export round trips and backwards compatibility.

### P6 — Visual regression, device qualification and release gate
- [ ] Build a screenshot comparison suite using fixed project fixtures.
- [ ] Compare reference and Flow at the same device resolution, orientation, display zoom and app state.
- [ ] Set explicit tolerances for region bounds, alignment, spacing, text baselines and icon positions.
- [ ] Record interaction videos for every gesture-driven flow.
- [ ] Run the full simulator test suite and IPA archive workflow.
- [ ] Test on physical iPhone 11 and at least one newer iPhone and iPad.
- [ ] Test small viewport, landscape, keyboard-visible, long project, many tracks and nested compositions.
- [ ] Measure scroll/gesture latency, playback frame pacing, memory and export stability.
- [ ] Do not mark parity complete while any reference screen has unexplained differences.

## 6. Required test matrix

| Area | Required test |
|---|---|
| Editor shell | Reference screenshot at matching device/orientation; no clipped controls |
| Preview | Fit, zoom, pan, recenter, restore previous zoom, selection-dependent gestures |
| Timeline | Pan, zoom, scrub, playback follow, vertical scroll, marker navigation |
| Clips | Move, trim both edges, extend within source bounds, split, duplicate, delete |
| Layers | Select, multi-select, reorder, hide, lock, solo, group, ungroup |
| Transform | Position, scale, rotation, anchor, direct manipulation and numeric entry |
| Keyframes | Add, remove, select, move, copy/paste, snap, undo/redo |
| Curves | Presets, Bezier handles, overshoot, advanced easing, curve copy/paste |
| Effects | Add, reorder, enable, edit parameters, keyframe, delete, persist |
| Text/shape | Create, edit, style, transform, animate, reopen |
| Audio | Import, extract, trim, move, volume, fades, playback and export sync |
| Hierarchy | Parent/child, null, camera, nested groups, cycle prevention |
| Persistence | Save, terminate, reopen, same selection-independent project state |
| Export | MP4/GIF/PNG/still/package settings and correct output metadata |
| Device layout | iPhone 11, newer iPhone, iPad, portrait, landscape, keyboard visible |

## 7. Acceptance criteria

The editor is accepted only when all of the following are true:

1. Every supplied reference image maps to an implemented screen/component and passes screenshot comparison.
2. Every captured Alight Motion workflow in the parity matrix can be performed in Flow with the same sequence of user actions and equivalent visible result.
3. The timeline fits the screen at all supported viewport sizes without hiding essential controls or distorting the reference hierarchy.
4. Preview, timeline, property panels and Graph Editor remain synchronized.
5. All edits call real Flow engine APIs and survive undo/redo, save/reopen and export.
6. No placeholder or inert UI remains in the covered workflows.
7. No unrequested redesign or Flow-only visual invention has been introduced into the editor.
8. All simulator tests and build/archive workflows pass, followed by physical-device verification.
9. Any deliberate deviation is documented with the exact iOS constraint and a screenshot/video showing why it is necessary.

## 8. Research sources

Official/current product sources consulted on 2026-12-18:

- Alight Motion iOS App Store listing and product feature summary: https://apps.apple.com/us/app/alight-motion/id1459833443
- Alight Motion Google Play listing and feature summary: https://play.google.com/store/apps/details?id=com.alightcreative.motion
- Official Alight Motion product site: https://alightmotion.com/
- Official Quick Start Guide (Add, Adjust, Animate; menu differences across versions/devices): https://support.alightmotion.com/hc/en-us/articles/10536777320337-Alight-Motion-Quick-Start-Guide
- Official Getting Started with Motion Design: https://alightmotion.com/blog/getting-started-with-motion-design/
- Animation Easing Curves: https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves
- Preview Pan and Zoom: https://support.alightmotion.com/hc/en-us/articles/10536990235409-Preview-Pan-and-Zoom
- Camera Objects Guide: https://support.alightmotion.com/hc/en-us/articles/10536993608977-Camera-Objects-Guide
- Layer Parenting and Null Objects: https://support.alightmotion.com/hc/en-us/articles/10536997444369-Layer-Parenting-and-Null-Objects
- Effects Guide: https://support.alightmotion.com/hc/en-us/articles/10536991943569-Effects-Guide
- Project Settings: https://support.alightmotion.com/hc/en-us/articles/10537431788049-How-do-I-change-the-settings-of-an-existing-project
- iOS Audio Import: https://support.alightmotion.com/hc/en-us/articles/13131623412369-How-do-I-add-my-own-music-audio-recordings-to-a-project-iOS
- Extract Audio: https://support.alightmotion.com/hc/en-us/articles/13398462602257-How-do-I-extract-audio-from-a-video-layer
- Elements Guide: https://support.alightmotion.com/hc/en-us/articles/10536791122449-Elements-The-Complete-Guide
- Project Backup/Package: https://support.alightmotion.com/hc/en-us/articles/13724965664785-How-do-I-back-up-my-projects
- Performance Guide: https://support.alightmotion.com/hc/en-us/articles/10537513451793-Performance-Guide
- Precise Move & Transform numeric editing (published November 30, 2026): https://support.alightmotion.com/hc/en-us/articles/53553597654673-How-do-I-resize-or-position-an-object-precisely
- Export troubleshooting and project-list export path: https://support.alightmotion.com/hc/en-us/articles/10537514944785-I-can-t-export-my-project-What-should-I-do

Community tutorials are useful only as secondary workflow evidence. They are not authoritative when they conflict with the current iOS app or official help material. The current installed iOS app plus the user's supplied references take precedence.
