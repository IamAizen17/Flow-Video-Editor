# Flow Animation Graph and Keyframe Parity

## Reference surfaces

The Graph Editor follows the five approved graph references in `docs/References`:

- `GraphEditor-ValueGraph-KeyframeCurve.png`: Value Graph, keyframe nodes, selected-keyframe indicator, time/value axes and the compact lower graph dock.
- `GraphEditor-SpeedGraph.png` and `GraphEditor-Bezier-Value-Curve.jpeg`: signed velocity plot, zero-velocity baseline, incoming/outgoing speed handles, current-time indicator, scale controls and visible frame range.
- `GraphEditor-ValueGraph-EasingCurve.png` and `GraphEditor-Value-Curve-Controls.jpeg`: separate normalized easing-curve editor, direct cubic handle editing, left utility rail and right two-column easing preset library.

The panel is a compact bottom editor surface over the existing composition workspace. The left utility rail owns keyframe navigation, add/select and graph actions. Property and dimension selection remain compact above the plot. Value, Speed and Easing are distinct graph modes, navigated from the lower dock. Easing mode uses its own normalized square plot and preset rail. The workspace remains visible above the graph panel.

## After Effects behavior

- Value Graph: property value versus composition time, with independent dimensions.
- Speed Graph: signed derivative of property value with respect to time. Spatial properties display path-speed magnitude.
- Temporal interpolation is independent from spatial interpolation.
- Temporal modes: Hold, Linear, Bezier, Continuous Bezier and Auto Bezier.
- Bezier direction handles control speed and influence. Handles may be linked or split.
- Roving spatial keyframes redistribute time between fixed temporal anchors.
- Keyframe Velocity exposes incoming/outgoing speed and influence numerically.

## Alight Motion behavior

- Each adjacent keyframe pair owns an independent easing curve.
- Curve X is normalized original time in that interval; Y is normalized remapped progress.
- Cubic Bezier handles are directly draggable.
- Presets, overshoot, copy curve, paste curve and paste curve to all keyframe intervals are supported.
- The curve editor is contextual to the selected property and interval.

## Engine contract

1. `TimelineKeyframe` persists frame, value vector, per-dimension incoming/outgoing speed and influence, spatial tangents, roving state and compatibility data.
2. `TimelineGraphEngine` owns interpolation, Bezier time solving, value evaluation, velocity derivatives, spatial tangent handling, roving reflow and graph sampling.
3. Value-graph samples use one evaluator per sampling pass. Speed-graph samples reuse one canonicalized property track and compute signed scalar velocity or spatial path-speed magnitude in value-units per second.
4. Transform, effect, audio and time-remap consumers use the same evaluator. No view owns interpolation math.
5. Graph edits modify the serialized keyframe model and flow through the editor's live-preview and history transaction callbacks.

## Current implementation

- Value, Speed and Easing modes are separate.
- The graph surface uses the approved compact rail/plot/dock hierarchy and expands to a larger bottom sheet than ordinary property panels.
- The Value Graph includes Bezier control handles and scales its value range to include control points so intentional overshoot is not clipped.
- The Speed Graph displays a zero baseline, signed scalar velocity, spatial path-speed magnitude, editable incoming/outgoing temporal handles and samples only the visible timeline range.
- The Easing Curve uses normalized interval time/progress, direct cubic handles, overshoot control, per-interval presets, copy/paste and a two-column preset rail.
- Fit-to-project uses the shared timeline viewport and composition duration; zoom/pan remains shared with the timeline.
- Graph sample generation is centralized in `TimelineGraphEngine`, avoiding repeated evaluator construction and per-sample keyframe filtering in SwiftUI.
- Numeric velocity editing validates finite speeds and 0–100% influence. Changing one handle independently exits Continuous Bezier mode.
- Temporal modes persist as Independent, Continuous or Auto Bezier. Continuous mode links incoming/outgoing velocity; Auto uses monotone tangent generation to reduce overshoot.
- Spatial motion paths expose draggable keyframes and tangent handles. Linear, independent Bezier, Continuous Bezier and Auto Bezier are supported; continuous handle drags preserve collinearity and auto tangents refresh when adjacent position keys change.

## Acceptance criteria

- Value Graph and Speed Graph represent the same evaluated Bezier segment and its derivative.
- Changing a handle changes preview and export identically without moving endpoint keyframe values or times.
- Speed is displayed in units per second; scalar negative direction is preserved and spatial speed is a nonnegative path magnitude.
- Graph samples are clipped to the shared viewport and remain frame-accurate at the composition frame rate.
- Moving a multi-selection preserves relative frame/value offsets, avoids duplicate frames on a property and refreshes temporal/spatial Auto/Continuous tangents.
- Each adjacent keyframe interval can have a different easing curve.
- Copy/paste curve affects only the selected property unless Paste to All is explicitly chosen.
- Overshoot remains visible when enabled and is clamped only when the user explicitly disables it.
- Graph edits are live, undoable, saveable and survive project reopen.
- iOS 16 deployment target remains supported.
