# After Effects 50-effect reference for Flow

Research baseline: Adobe's official After Effects effect catalogue and effect-specific Help pages, checked 7 December 2026. Names below are copied as catalogue labels, not claims of implementation parity.

## Scope and parity policy

Flow implements effects as independent .floweffect packages. Each package owns its manifest, parameters, shader, version and tests. The Adobe catalogue documents effect availability and broad capabilities, but it does not publish every control's exact default, range, precision, interpolation policy or pixel algorithm. Where those details are not documented, Flow must not invent them and call the result 1:1.

The implementation target is:
- Preserve the official effect display name.
- Use Adobe's documented parameter labels verbatim when available.
- Match documented units, options, semantics and defaults only when the source actually publishes them.
- Independently implement the visual behavior in Metal. No Adobe binaries, source, private SDK internals or proprietary assets are copied.
- Record unknown defaults/ranges as requiring controlled reference capture from the corresponding After Effects version before declaring parity.

## 50 effect names

These are 50 selected built-in effects from Adobe's current catalogue, grouped by the catalogue category. They are a curated Flow target set, not the full After Effects catalogue.

| # | Adobe effect name | Category | Flow status |
|---:|---|---|---|
| 1 | Bilateral Blur | Blur & Sharpen | Planned |
| 2 | Camera Lens Blur | Blur & Sharpen | Planned |
| 3 | CC Radial Blur | Blur & Sharpen | Planned |
| 4 | Directional Blur | Blur & Sharpen | Implemented in Flow; visual parity review required |
| 5 | Fast Box Blur | Blur & Sharpen | Planned |
| 6 | Gaussian Blur | Blur & Sharpen | Existing package; parity review required |
| 7 | Radial Blur | Blur & Sharpen | Existing package; parity review required |
| 8 | Sharpen | Blur & Sharpen | Flow package added; visual parity review required |
| 9 | Unsharp Mask | Blur & Sharpen | Flow package added; radius/threshold range and pixel-parity review required |
| 10 | Auto Color | Color Correction | Planned |
| 11 | Auto Contrast | Color Correction | Planned |
| 12 | Auto Levels | Color Correction | Planned |
| 13 | Black & White | Color Correction | Flow package added; control-label and pixel-parity review required |
| 14 | Brightness & Contrast | Color Correction | Existing package; parameter parity review required |
| 15 | Channel Mixer | Color Correction | Flow package added; parameter-range and pixel-parity review required |
| 16 | Color Balance | Color Correction | Flow package added; tonal-weighting parity review required |
| 17 | Curves | Color Correction | Flow package added with Bezier/Pencil/Smooth/Reset; Auto and visual parity review remain |
| 18 | Exposure | Color Correction | Flow package added with Master/Individual Channels and Bypass Linear Light Conversion; range parity review required |
| 19 | Hue/Saturation | Color Correction | Partial related controls exist; not parity |
| 20 | Levels | Color Correction | Existing package; parameter parity review required |
| 21 | Tint | Color Correction | Flow package added with Map Black To, Map White To, Amount To Tint and Swap Colors |
| 22 | Bezier Warp | Distort | Planned |
| 23 | Bulge | Distort | Planned |
| 24 | Corner Pin | Distort | Planned |
| 25 | Displacement Map | Distort | Planned |
| 26 | Magnify | Distort | Planned |
| 27 | Mirror | Distort | Planned |
| 28 | Offset | Distort | Planned |
| 29 | Polar Coordinates | Distort | Planned |
| 30 | Spherize | Distort | Planned |
| 31 | 4-Color Gradient | Generate | Planned |
| 32 | Audio Spectrum | Generate | Planned |
| 33 | Audio Waveform | Generate | Planned |
| 34 | Beam | Generate | Planned |
| 35 | Gradient Ramp | Generate | Planned |
| 36 | Cartoon | Stylize | Planned |
| 37 | Emboss | Stylize | Implemented in Flow; visual parity review required |
| 38 | Find Edges | Stylize | Existing package; parameter parity review required |
| 39 | Glow | Stylize | Existing package; parameter parity review required |
| 40 | Mosaic | Stylize | Existing package; parameter parity review required |
| 41 | Posterize | Stylize | Implemented in Flow; visual parity review required |
| 42 | Color Range | Keying | Planned |
| 43 | Extract | Keying | Planned |
| 44 | Keylight (1.2) | Keying | Planned |
| 45 | Echo | Time | Planned |
| 46 | Posterize Time | Time | Planned |
| 47 | Timewarp | Time | Planned |
| 48 | Block Dissolve | Transition | Planned |
| 49 | Linear Wipe | Transition | Planned |
| 50 | Radial Wipe | Transition | Planned |

Flow also has effects outside this selected set, including Invert, Saturation, Hue Shift and Vignette. Their presence does not imply that they are exact replacements for an Adobe effect.

Flow currently bundles 24 effect packages. Mirror is a native ABI v2 implementation with animatable Reflection Center and Reflection Angle controls. Black & White, Channel Mixer and Unsharp Mask are also independent ABI v2 packages. None of these new packages is marked parity-verified until reference captures and image-difference fixtures are added.

## Per-effect control-name matrix

This matrix records exact labels published by Adobe Help where available. Adobe does not enumerate every property for every effect in the public Help pages. Those gaps are marked explicitly instead of being filled with guessed labels.

| # | Effect | Publicly documented parameter/control labels |
|---:|---|---|
| 1 | Bilateral Blur | Threshold; Radius; Colorize |
| 2 | Camera Lens Blur | Shape; Roundness; Aspect Ratio; Rotation; Diffraction Fringe; Layer; Channel; Blur Focal Distance; Highlight; Gain; Threshold; Saturation; Edge Behavior; Use Linear Working Space |
| 3 | CC Radial Blur | Third-party Cycore effect; exact list requires the matching Cycore manual/reference capture |
| 4 | Directional Blur | Direction; Blur Length is present in historical After Effects control references and needs target-version range/default verification |
| 5 | Fast Box Blur | Current Help does not enumerate the full control list |
| 6 | Gaussian Blur | Repeat Edge Pixels is explicitly described; current Help does not enumerate the full control list |
| 7 | Radial Blur | Type; Amount; Center; Antialiasing |
| 8 | Sharpen | Sharpen Amount (legacy effect-control label; current-version default/range still requires capture) |
| 9 | Unsharp Mask | Radius; Threshold |
| 10 | Auto Color | Temporal Smoothing; Scene Detect; Black Clip; White Clip; Snap Neutral Midtones |
| 11 | Auto Contrast | Temporal Smoothing; Scene Detect; Black Clip; White Clip |
| 12 | Auto Levels | Uses many Auto Color/Auto Contrast controls; exact target-version list requires reference capture |
| 13 | Black & White | Per-color channel contribution and tint controls are described; exact labels require reference capture |
| 14 | Brightness & Contrast | Brightness; Contrast |
| 15 | Channel Mixer | Red-Red; Red-Green; Red-Blue; Red-Const; Green-Red; Green-Green; Green-Blue; Green-Const; Blue-Red; Blue-Green; Blue-Blue; Blue-Const; Monochrome |
| 16 | Color Balance | Shadow Red/Green/Blue; Midtone Red/Green/Blue; Highlight Red/Green/Blue; Preserve Luminosity |
| 17 | Curves | Channel; Bezier; Pencil; Smooth; Reset; Auto |
| 18 | Exposure | Channel (Master / Individual Channels); Master: Exposure, Offset, Gamma Correction; Red/Green/Blue: Exposure, Offset, Gamma Correction; Bypass Linear Light Conversion |
| 19 | Hue/Saturation | Channel Control; Channel Range; Master Hue; Master Saturation; Master Lightness; Colorize; Colorize Hue; Colorize Saturation; Colorize Lightness |
| 20 | Levels | Channel; Input Black Level; Input White Level; Gamma; Output Black Level; Output White Level; Histogram |
| 21 | Tint | Map Black To; Map White To; Amount To Tint; Swap Colors |
| 22 | Bezier Warp | Editable warp boundaries and distortion mesh; full panel labels require reference capture |
| 23 | Bulge | Horizontal Radius; Vertical Radius; Bulge Height; Taper Radius; Antialiasing; Pin All Edges |
| 24 | Corner Pin | Upper Left; Upper Right; Lower Left; Lower Right |
| 25 | Displacement Map | Displacement Map Layer; Displacement Map Behavior; Expand Output; Wrap Pixels Around; full horizontal/vertical channel controls require target-version capture |
| 26 | Magnify | Shape; Center; Magnification; Link; Size; Feather; Opacity; Scaling; Blending Mode |
| 27 | Mirror | Reflection Center; Reflection Angle |
| 28 | Offset | Shift Center To; Blend With Original |
| 29 | Polar Coordinates | Interpolation; Type of Conversion |
| 30 | Spherize | Help describes spherical distortion and quality behavior; full control list requires reference capture |
| 31 | 4-Color Gradient | Positions & Colors; Blend; Jitter; Opacity; Blending Mode |
| 32 | Audio Spectrum | Audio Layer; Start Point; End Point; Path; Use Polar Path; Start Frequency; End Frequency; Frequency Bands; Maximum Height; Audio Duration; Audio Offset; Thickness; Softness; Inside Color; Outside Color; Blend Overlapping Colors; Hue Interpolation; Dynamic Hue Phase; Color Symmetry; Display Options; Side Options; Duration Averaging; Composite On Original |
| 33 | Audio Waveform | Audio Layer; Start Point; End Point; Path; Displayed Samples; Maximum Height; Audio Duration; Audio Offset; Thickness; Softness; Inside Color; Outside Color; Waveform Options; Display Options; Composite On Original |
| 34 | Beam | Length; Time; 3D Perspective; remaining control list requires reference capture |
| 35 | Gradient Ramp | Start Of Ramp; End Of Ramp; Ramp Scatter; color and ramp-shape controls require target-version capture |
| 36 | Cartoon | Current Help does not enumerate the full control list |
| 37 | Emboss | Direction; Relief; Contrast; Blend With Original |
| 38 | Find Edges | Invert; Blend With Original |
| 39 | Glow | Glow Based On; Glow Threshold; Glow Radius; Glow Intensity; Composite Original; Glow Colors; Color Looping; Color Loops; Color Phase; A & B Midpoint; Color A; Color B; Glow Dimensions |
| 40 | Mosaic | Horizontal Blocks; Vertical Blocks; Sharp Colors |
| 41 | Posterize | Level |
| 42 | Color Range | Color Space; Key Color; Fuzziness; Min; Max; component controls for L/a/b, Y/U/V, or R/G/B |
| 43 | Extract | Channel; White Point; Black Point; White Softness; Black Softness |
| 44 | Keylight (1.2) | General Adobe Help points to the plug-in's installed documentation; use the matching Keylight manual for exact labels |
| 45 | Echo | Echo Time (seconds); Number of Echoes; Starting Intensity; Decay; Echo Operator |
| 46 | Posterize Time | Frame Rate |
| 47 | Timewarp | Method; Adjust Time By; Speed; Source Frame; Shutter Angle; Shutter Samples; additional Pixel Motion controls require the plug-in reference |
| 48 | Block Dissolve | Transition Completion; block width; block height; verify exact capitalization and other controls in the target version |
| 49 | Linear Wipe | Transition Completion; Wipe Angle |
| 50 | Radial Wipe | Transition Completion; Start Angle; Wipe |

The published labels are the source of truth for Flow's UI naming. A row marked as requiring reference capture is not yet safe to call an exact parameter match.


## Flow package additions from Flow New Effects.zip

The archive contributed these independent Metal packages: Sharpen, Exposure, Tint, Tritone and Color Balance. Tint was already present on the branch; Sharpen, Exposure, Tritone and Color Balance were added in this pass. Flow's built-in Curves package was also authored to exercise the ABI v2 path parameter and the new interactive curve editor.

These are native Flow implementations using documented labels where available, not binary-compatible Adobe effects. Known differences remain:
- Exposure exposes Channels (Master / Individual Channels), Master Exposure / Offset / Gamma Correction, Red / Green / Blue equivalents, and Bypass Linear Light Conversion. Its transfer curve and slider bounds still need pinned-version reference capture.
- Tint exposes Map Black To, Map White To, Amount To Tint and a Swap Colors action. Swapping also exchanges the associated animated property tracks.
- Color Balance uses a smooth luminance-based tonal weighting approximation. Adobe's exact internal weighting curves are not publicly specified.
- Tritone includes the documented Blend With Original control. Its value follows Adobe's blend convention: 0 applies the effect fully and 100 returns the original.
- Sharpen uses a local unsharp-mask-style kernel. Exact Adobe kernel, range/default and edge handling still need reference capture.
- Curves supports RGB, Red, Green and Blue channels with point-based cubic Bezier and freehand Pencil editing, Smooth and Reset actions. The Metal shader locates curve segments with binary search for up to 256 sorted points. Adobe's Auto adjustment database and .amp/.acv interchange remain unimplemented.

Do not mark any of these packages as pixel-exact until reference captures and image-difference fixtures pass for a pinned After Effects version.

## Implementation notes

### Effects that need non-single-frame contracts

- Echo, Timewarp and temporal blur variants need explicit frame dependencies or source-frame sampling; they must not be faked as single-image kernels.
- Camera Lens Blur, Bilateral Blur and Unsharp Mask need deliberate sampling, edge handling and alpha tests.
- Audio Spectrum and Audio Waveform need access to audio analysis data, not only an image texture.
- Displacement Map and Corner Pin need layer/point inputs and correct output-region planning.
- Color Range, Extract and Keylight (1.2) need matte/alpha correctness tests and soft-edge controls.
- Bezier Warp, Bulge, Magnify, Polar Coordinates and Spherize need inverse coordinate mapping and edge behavior defined.
- Auto Color, Auto Contrast and Auto Levels need a deterministic frame-analysis pass and stable histogram semantics.

### Required parity evidence per effect

Before a package is marked parity-verified, store:
1. The exact After Effects version used for reference capture.
2. Effect UI screenshot or a manually transcribed property panel.
3. Every control's exact name, default, minimum, maximum, step/precision, units and enum options.
4. Reference stills for default, minimum, maximum, alpha-edge and representative intermediate values.
5. Flow output fixtures and image-difference tolerance rationale.
6. Preview and export agreement tests, plus animated-parameter/keyframe tests.

Do not use the label "1:1" for a package until these checks pass.

## Official Adobe sources

- [Effect list](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/effects-and-animation-presets/effect-list.html)
- [Effects and animation presets overview](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/effects-and-animation-presets/effects-animation-presets-overview.html)
- [Blur and Sharpen effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/blur-sharpen-effects.html)
- [Color Correction effects](https://helpx.adobe.com/after-effects/desktop/adjust-colors/work-with-color-correction-effects/color-correction-effects.html)
- [Distort effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/distort-effects.html)
- [Generate effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/generate-effects.html)
- [Keying effects](https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/work-with-keying-effects/keying-effects.html)
- [Time effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/time-effects.html)
- [Transition effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/transition-effects.html)
- [Stylize effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/stylize-effects.html)
- [Simulation effects](https://helpx.adobe.com/after-effects/desktop/apply-effects-and-animation-presets/list-of-effects/simulation-effects.html)
