# FLOW - VIDEO EDITOR

FLOW is a native iPhone and iPad video editor built with Swift, SwiftUI, and a modular media and rendering engine.

## Platform
- iOS 17 and iPadOS 17 minimum
- iPhone and iPad adaptive layouts
- Swift and SwiftUI
- Metal-based rendering and native Apple media frameworks

## Architecture
- `FlowEditor/App`: application lifecycle and root composition
- `FlowEditor/Core/Models`: project, media, and timeline domain models
- `FlowEditor/Core/Storage`: project persistence and asset storage
- `FlowEditor/Core/Media`: importing, decoding, playback, audio, and export services
- `FlowEditor/Core/Rendering`: effect packages, render graph, and Metal rendering
- `FlowEditor/Features`: Home, Projects, Editor, and Settings
- `FlowEffects`: bundled effect packages and Metal shaders
- `FlowEditorTests`: model, media, timeline, rendering, and package tests

## Project formats
- FLOW project packages use `.flowproj`.
- FLOW effect packages use `.floweffect`.
- The project package signature is `FLOWPROJ`.

## Project generation
The repository uses XcodeGen. It intentionally does not commit a generated Xcode project.

```sh
brew install xcodegen
xcodegen generate --spec project.yml
open FlowEditor.xcodeproj
```

## GitHub Actions
- Test Run generates the Xcode project and runs the simulator test suite.
- Build iOS IPA creates an unsigned IPA artifact.
- Unsigned IPAs require signing before installation.

## Product direction
The existing engine and application implementation are the foundation. The FLOW product specification in `task.md` governs the UI rebuild. Do not replace working engine capabilities with mock implementations.
