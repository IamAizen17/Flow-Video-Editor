# Flow Editor

Flow Editor is an original native iPhone and iPad video-editing application inspired by professional layer-based editors.

## Platform
- Swift and SwiftUI
- iOS/iPadOS 16.0 minimum
- iPhone and iPad adaptive layouts
- iOS 26+ enhancements are optional and availability-gated

## Architecture
The app is organized by responsibility:
- `App/`: application lifecycle and root composition
- `Core/Models/`: project and media domain models
- `Core/Storage/`: project persistence and asset storage
- `Core/Media/`: importing, inspection and thumbnail services
- `Core/Rendering/`: renderer contracts and rendering implementation
- `Features/`: isolated editor, project and media workflows
- `FlowEditorTests/`: model and service tests

## Xcode project generation
The repository intentionally does not contain an `.xcodeproj` or `.xcworkspace`. `project.yml` is the XcodeGen specification. GitHub Actions installs XcodeGen and generates the project on its macOS runner.

For local development on macOS:

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open FlowEditor.xcodeproj
```

## GitHub Actions
- **Test Run** validates the project specification, generates the Xcode project and runs simulator tests.
- **Build iOS IPA** generates the Xcode project, archives the iOS app and packages an unsigned IPA.
- Add `[build-ipa]` to a commit message on `rebranding` to trigger IPA packaging, or run the workflow manually from GitHub Actions.

Unsigned IPAs are not TestFlight-ready and require signing for installation.

## Product constraints
Vanta Studio is a technical reference for media workflows and CI patterns only. Flow Editor does not import Vanta source code, compression UI or compression engine.
