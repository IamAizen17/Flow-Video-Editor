# FLOW Engineering Contract

## Product
- Product name: FLOW - VIDEO EDITOR.
- Native iOS/iPadOS application using Swift and SwiftUI.
- Minimum deployment target: iOS/iPadOS 17.
- Support iPhone and iPad with adaptive layouts.
- Keep the engine modular and preserve existing working behavior while the FLOW UI is rebuilt.

## Repository workflow
- The canonical repository and development branch are IamAizen17/Flow-Video-Editor on main.
- Do not create branches or pull requests unless explicitly requested.
- Never force-push, reset, or rewrite main.
- Preserve the existing FLOW product specification in task.md and update it as UI work progresses.
- Keep documentation aligned with the implementation.

## Architecture
- Keep App, Core/Models, Core/Storage, Core/Media, Core/Rendering, Features, FlowEffects, and FlowEditorTests separated by responsibility.
- Keep domain models and media/project services independent from SwiftUI views.
- Keep media operations bounded and cancellable where practical.
- Persist project data atomically and keep imported assets inside app-owned project storage.
- Preserve source media and avoid mutating originals.

## Formats and identity
- Native project package extension: .flowproj.
- Effect package extension: .floweffect.
- Effect resources live under FlowEffects.
- Do not reintroduce legacy product identifiers, bundle IDs, file extensions, or user-facing strings.

## Engineering standards
- Inspect relevant code, tests, and documentation before editing.
- Preserve unrelated user work and existing engine behavior.
- Validate project generation, simulator builds, tests, and unsigned IPA packaging through GitHub Actions.
- Do not claim a build or IPA succeeded until the workflow and artifact confirm it.
- Report exact checks and remaining limitations.
