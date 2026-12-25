# Flow Easing Curve Editor

## Current scope

The editor currently exposes one graph surface: **Easing Curve**. Value Graph and Speed Graph are intentionally deferred. The graph editor is a contextual mode inside the existing Move & Transform panel, and the standalone workspace Graph Editor uses the same panel dimensions. Neither entry point is a modal sheet or may take over the screen. Both inherit the Move & Transform panel width and height.

The graph is tied to the active property track and one adjacent keyframe interval. The plot uses normalized interval time on X and normalized interpolation progress on Y. Selecting another segment changes the interval being edited without changing the layer's keyframe data model.

## Interaction model

- The header identifies the Easing Curve surface and active property. Back and Done return to the host (Move & Transform or the editor workspace); both commit stable curve edits first.
- Property selection is available when the layer contains multiple animated properties.
- Vector properties expose per-dimension curves unless the property uses a shared spatial path. Spatial position paths use one shared progress curve for the full vector.
- Previous/next segment controls navigate adjacent keyframe intervals and seek the composition playhead to the selected interval.
- The empty state explains that a curve requires two keyframes and can add a second key at the next frame when the playhead is already on the only key.
- The graph has editable outgoing and incoming cubic handles. Handle X coordinates remain ordered and bounded inside the interval. Y coordinates are limited to the normalized range unless overshoot handles are enabled.
- The Linear, Ease In, Ease Out and Ease In-Out cubic presets expose their corresponding Bézier control points immediately; dragging either handle converts only that segment to a custom curve while preserving the other handle. Advanced non-cubic presets retain their engine-defined shape and do not expose misleading cubic controls.
- Each visible handle has a 44-point touch target, is drawn above the curve stroke, and maps local drag translation from a stable drag origin into plot coordinates. The outgoing and incoming handles remain separately addressable for accessibility and UI regression tests.
- Dragging a handle owns the interaction as a keyframe edit. Pan and pinch use separate gesture owners; they cannot mutate the curve while a handle drag owns the interaction.
- Pan and pinch affect the graph viewport only. Fit resets the graph viewport without changing the timeline viewport or keyframe times. Zoom, pan, overshoot range and selected dimension are owned by the host so they survive leaving and reopening either Graph Editor entry point.
- Copy, Paste and Paste All operate on easing metadata and incoming/outgoing tangent data. Paste preserves keyframe values, frame positions, spatial path tangents and unrelated adjacent-segment handles.

## Engine contract

1. TimelineKeyframe remains the serialized source of truth for per-dimension temporal speeds/influences, spatial temporal progress speeds/influences, easing presets and legacy interpolation compatibility.
2. TimelineGraphEngine owns interpolation and evaluation. The view does not implement a second renderer-side easing function.
3. Built-in preset curves are sampled from TimelineGraphEngine.easingValue. Legacy interpolation curves are sampled through the canonical evaluator. Custom curves use the same Bezier segment controls consumed by evaluation.
4. Spatial paths use TimelineGraphEngine.spatialProgress and spatialProgressSegment; path geometry and temporal progress remain separate.
5. Curve edits write to the same bound keyframe array used by Move & Transform, preview, history, persistence and export. Preview composition and CompositionExportService both use TimelineFrameCompositor, whose evaluated transform path uses TimelineGraphEngine.compiledEvaluator.
6. Curve mutations are grouped into semantic history transactions. Cancelled handle drags restore their original keyframe snapshot.

## Presets and boundaries

The editor exposes the engine-defined presets: Custom Bezier, Hold, Linear, Ease In, Ease Out, Ease In-Out, Bounce, Elastic, Back / Overshoot, Steps, Cyclic, Random and Spring.

- Preset output is always the engine's defined output. The overshoot control does not silently rewrite built-in preset evaluation.
- The overshoot control expands the visible Y range and permits custom handles outside the normalized 0–1 range. With it disabled, custom handle drags are clamped to 0–1 and the plot clips out-of-range preset samples.
- Handle time positions are clamped to the open interval (0, 1). The outgoing handle cannot cross the incoming handle; the incoming handle cannot cross the outgoing handle.
- Hold remains a discontinuous step. Steps retains its evaluator-defined discrete progression.
- Random is deterministic for a given normalized time because the engine evaluator is a deterministic function, not a random-number stream.
- Elastic Steps is not available because the engine has no Elastic Steps evaluator. The UI must not approximate or invent one.

## Clipboard contract

Copy stores the source interval's start and end keyframe easing metadata. Paste transfers the source start's outgoing easing data and the source end's incoming easing data to the target interval. It does not copy values, frame numbers, IDs, spatial path tangents or unrelated handles. Pasted temporal handles become Independent so a neighboring Auto/Continuous mode cannot silently reshape the pasted curve.

## Verification

Unit coverage checks deterministic preset samples, custom scalar tangent serialization and evaluation, shared spatial progress serialization and evaluation, compiled evaluator parity across serialized segments, overshoot preset behavior, curve clipboard mutation, gesture ownership and cancellation rollback. The editor workspace UI test opens Easing Curve from Move & Transform, adds a second keyframe, applies an engine preset, returns to Move & Transform, and checks that both graph entry points have the same dimensions as the Move & Transform panel rather than full-screen dimensions.

The final acceptance gate requires a successful iOS Simulator build/test run and visual inspection of the compact-panel screenshot on the supported phone simulator.