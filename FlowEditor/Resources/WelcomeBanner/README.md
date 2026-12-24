# FLOW welcome animation

Place the final looping animation in this directory using this exact filename:

`WelcomeBanner.gif`

The app loads it from the main bundle at runtime. No Swift source changes are needed when replacing the animation.

Recommended source dimensions: 2400 × 1200 (2:1).
Displayed size on the Home screen: 112 × 56 points.
Use a seamless loop, optimized palette, and moderate frame rate. The app downsamples frames to a maximum dimension of 480 pixels and retains at most 60 frames to limit memory use.

Keep the GIF visually legible when cropped to a 2:1 banner. The artwork is decorative; the Home screen title remains readable independently.
