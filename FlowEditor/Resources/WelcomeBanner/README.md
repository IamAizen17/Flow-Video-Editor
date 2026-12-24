# FLOW welcome banner artwork

Place your two banner files in this folder:

- `WelcomeBanner.gif` for the animated Home banner.
- `WelcomeBanner.png` for the static Home banner.

Both files are optional. The app includes a gradient and waveform fallback if an artwork file is missing.

## Recommended artwork

- Canvas: 2400 × 1200 pixels (2:1).
- Display size: 112 × 56 points.
- Keep the main subject centred and legible at the small display size.
- GIF: make the loop seamless and optimize the palette and frame rate. The app decodes at most 60 frames and downsamples frames to a maximum dimension of 480 pixels.
- PNG: use the same 2:1 composition so it matches the animated version.

## User setting

Settings → App Customization → Animated Welcome Banner.

Enabled uses `WelcomeBanner.gif` (and falls back to the PNG if the GIF is unavailable or invalid). Disabled uses `WelcomeBanner.png`.
