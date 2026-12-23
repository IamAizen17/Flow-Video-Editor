> **Superseded design note:** The original visual direction in this historical document is no longer authoritative. Use [docs/design.md](design.md), [docs/References/README.md](References/README.md) and [docs/UI-ENGINE-COVERAGE.md](UI-ENGINE-COVERAGE.md). Current direction: technical, compact, electric blue, mobile-first and adaptive.

# Flow rebranding and interface redesign

This branch is the long-lived development line for the Flow product redesign. Keep all follow-up work on `rebranding` and update the existing redesign PR until the maintainer explicitly requests a branch change.

## Current scope

- Projects import menu for Flow `.flowproj` packages and After Effects `.aep` files.
- Files app document importing with security-scoped access, coordinated reads and app-owned copies.
- Redesigned project cards, thumbnails, responsive project grid and Patch Notes release cards.
- Performance telemetry that distinguishes OS-reported process headroom from tracked engine cache usage.
- Bounded CPU, Metal GPU and memory-pressure diagnostics.
- Removal of outbound repository links and source-repository UI references while retaining internal project persistence.
- Responsive landscape layouts for iPhone and iPad.
- Native Swift/SwiftUI implementation with an iOS/iPadOS 16.0 deployment target.

## Project-format policy

- Flow project packages use the `FLOWPROJ` signature and version 1.
- The unshipped Flow `.flowpjf` compatibility path and legacy AES-GCM/PBKDF2 password-import UI were intentionally removed. Do not reintroduce them without an explicit compatibility requirement and migration plan.
- Unsupported or unwrapped manifests are quarantined rather than silently migrated.
- Retain only compatibility adapters required by the active preview, rendering, effects, timeline evaluation and export pipelines, plus the explicitly retained preview-preference migration.
- The After Effects `.aep` picker is wired, but conversion is not implemented. The UI must report this limitation clearly until a validated RIFX parser and tested mapping into Flow compositions, layers, keyframes, effects and footage are complete.

## Compatibility and safety

- Do not add or replace the app icon unless explicitly requested; the existing AppIcon asset catalog remains unchanged.
- Keep memory stress tests bounded, cancellable where practical and opt-in. Never allocate until the operating system terminates the app.
- Do not claim physical-device performance, full `.aep` conversion or TestFlight readiness without the corresponding implementation and verification.


## Full UI rebuild (2026-12-16)

The current user-approved redesign supersedes the earlier green-accent visual direction. The new system is technical, compact, mobile-first, electric blue and adaptive. Recreate the supplied references under docs/References at device-relative proportions, starting with Home, Projects and New Project, then the editor shell and all contextual panels.

Normative design and implementation documents:
- docs/design.md
- docs/References/README.md
- docs/UI-ENGINE-COVERAGE.md
- docs/UI-RESEARCH.md

The engine coverage document is authoritative for feature availability. Do not present Camera, Adjustment Layer, Transitions, 3D Particles, Aurora, SVG/PSD import, Motion Sculpt, motion blur, HEVC, still PNG, image-sequence or GIF workflows as functional until their respective engines are implemented and tested. Keep all existing project, timeline, preview, audio, effects and export behavior compatible.
