# Flow UI research: After Effects and Alight Motion

**Purpose:** Verify the interaction semantics behind the supplied references. This is a workflow comparison, not a request to copy either product's branding.

## After Effects: Graph Editor semantics

Adobe distinguishes the Value Graph from the Speed Graph. The Value Graph plots the property's value over composition time. The Speed Graph plots the rate of change. Temporal interpolation affects values over time; spatial interpolation affects a motion path in space. Bezier handles provide control over curve shape. Speed Graph handles expose velocity and influence. Hold interpolation is temporal and produces a step change.

Design implications for Flow:
- Keep Value Graph and Speed Graph as distinct modes with distinct axes and labels.
- Keep the Easing Curve editor distinct from both timeline graphs; it is a normalized interpolation curve, not a property-value plot.
- Preserve incoming/outgoing temporal speed and influence, spatial tangents, roving state and interpolation type in the engine and project model.
- Use the same time viewport and composition-frame conversion in timeline and graph views.
- Never draw a graph mode that does not correspond to the actual selected property data.

## Alight Motion: mobile workflow semantics

Alight Motion's official product information describes a mobile-first editor with multiple graphics, video and audio layers; vector and bitmap content; keyframe animation across settings; easing presets and custom curves; grouping and masking; and effect building blocks. Its official help article for easing curves describes opening the curve editor from a property, positioning the playhead between keyframes, selecting a preset from the right-side controls or dragging curve handles. The X axis represents original project time and the Y axis represents remapped time.

Design implications for Flow:
- Keep the preview, timeline and layer list central to the mobile editing workspace.
- Use compact bottom tool docks, contextual sheets and direct layer manipulation instead of permanent desktop-style sidebars.
- Keep the curve preset rail close to the graph and support direct handle editing.
- Make grouping, parenting, keyframes and effect parameters discoverable from contextual layer actions.
- Treat export formats and advanced features as capabilities that must be backed by real engines, not visual menu items.

## Capability comparison relevant to Flow

Alight Motion publicly lists camera control, vector illustration, H.264 and HEVC video, GIF and PNG sequence export, and project-package sharing. The current Flow engine coverage is narrower. These differences are documented in docs/UI-ENGINE-COVERAGE.md and must remain visible until implemented:
- Camera and adjustment compositing.
- Transition, 3D particle and Aurora engines.
- Full vector illustration, SVG import and layered PSD import.
- Motion blur rendering.
- HEVC, still PNG, image sequence and GIF export.

## Sources

- Adobe, Keyframe interpolation: https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/animation-keyframes/keyframe-interpolation.html
- Adobe, Animation basics and Value/Speed Graph definitions: https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/animation-basics/animation-basics.html
- Adobe, Speed graph handles and influence: https://helpx.adobe.com/africa/after-effects/desktop/animate-in-after-effects/speed-between-keyframes/speed.html
- Alight Motion, official product features: https://alightmotion.com/
- Alight Motion Help Center, Animation Easing Curves: https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves

## Alight Motion: timeline touch interaction research

The official Alight Motion easing guide describes positioning the playhead between keyframes by scrolling the timeline, then editing the interpolation curve for that interval. Its performance guide explicitly discusses scrolling through a project and recommends reducing unnecessary preview work when the timeline becomes expensive. Public mobile workflow guides describe pinch-to-zoom timeline navigation and edge-based clip trimming. A community layer-reordering tutorial demonstrates a press-and-hold drag from the layer's reorder affordance. The public documentation does not specify Alight Motion's internal gesture recognizer, frame scheduling or exact playhead interpolation algorithm, so Flow should reproduce the mobile interaction principles rather than claim an implementation-level clone.

Design implications for Flow:
- Keep the playhead anchored at the center of the timeline lane during ordinary editing. Horizontal ruler or empty-lane drags move the timeline content beneath that fixed playhead; the time at the center becomes the current frame.
- Make ruler taps seek by moving the tapped time to the center playhead. Keep clip-body movement, clip-edge trimming, keyframe movement and layer reordering as separate gestures.
- During continuous timeline scrolling, update the current frame from the viewport center immediately and request the newest preview frame. Do not cancel and recreate the entire render pipeline for every pointer event.
- Preserve an explicit edge-follow mode as an alternative; in that mode the playhead may move within the viewport while the timeline follows playback.
- Keep pinch zoom anchored to the time beneath the fingers, and keep viewport navigation independent from programmatic seeks and playback-follow.
- Use a clear, generous layer reorder affordance with a press-and-drag interaction. Vertical movement changes track order; horizontal movement changes the layer's timeline placement while preserving the relative offsets of its clips.
- Keep clip edge trimming separate from clip-body movement and layer movement. Each gesture must have one owner and one commit boundary.
- Marker creation and editing must update the visible timeline immediately; persistence must not block the gesture or button response.
- Resize the timeline through an isolated split-view state owner so high-frequency height updates do not invalidate project-wide editor state.

Sources:
- Alight Motion Help Center, Animation Easing Curves: https://support.alightmotion.com/hc/en-us/articles/10536934703889-Animation-Easing-Curves
- Alight Motion Help Center, Performance Guide: https://support.alightmotion.com/hc/en-us/articles/10537513451793-Performance-Guide
- Alight Motion Help Center, Preview Pan and Zoom: https://support.alightmotion.com/hc/en-us/articles/10536990235409-Preview-Pan-and-Zoom
- Alight Motion official blog, Getting Started with Motion Design: https://alightmotion.com/blog/getting-started-with-motion-design/
- Community layer-reordering walkthrough: https://www.youtube.com/watch?v=X_27-BYN0Pg

## Blurrr: layer and timeline workflow research

The Blurrr app listing describes multi-track video/audio/image compositing, custom keyframes and curves, variable-speed keyframes and time remapping. Its App Store version history specifically calls out making layer up/down movement easier and moving replace/volume actions into a bottom menu. A public beginner walkthrough includes separate steps for moving layers and dragging keyframes. These sources establish the workflow priorities, but do not document Blurrr's internal gesture thresholds or timeline data model.

Design implications for Flow:
- Keep track ordering and clip timing as distinct operations, both accessible from a generous layer affordance.
- Make vertical layer reordering discoverable and immediate; do not require a narrow drag target.
- Allow horizontal layer timing movement while preserving the relative offsets of all clips belonging to that layer.
- Keep keyframe dragging separate from clip movement and track reordering.
- Keep layer actions in contextual controls rather than permanently consuming timeline width.
- Preserve independent multi-track video, image and audio editing; do not flatten layers into a single clip strip.

Sources:
- Blurrr App Store listing and version history: https://apps.apple.com/us/app/blurrr-music-video-editor/id1591007143
- Blurrr Google Play listing: https://play.google.com/store/apps/details?id=ai.blurrr.video
- Beginner Blurrr walkthrough, including moving layers and dragging keyframes: https://www.youtube.com/watch?v=ihuLRpf-L3c
