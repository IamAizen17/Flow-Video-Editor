# Deployment and Release Guide

## Current delivery state

FLOW - VIDEO EDITOR is a native SwiftUI iOS/iPadOS application with a minimum deployment target of iOS 17.0. XcodeGen uses `project.yml` as the project specification. Generated Xcode project/workspace files are not committed.

GitHub Actions currently provides:
- **Test Run**: validates the repository and XcodeGen specification, generates the Xcode project, then builds and tests on an iOS Simulator with code signing disabled.
- **Build iOS IPA**: archives the iOS app and packages an unsigned IPA. The artifact is not installable until signed with an appropriate distribution certificate and provisioning profile.

No signed TestFlight upload has been completed. Apple signing credentials and provisioning configuration are not present in the repository workflow.

## Local build preparation

On macOS with a compatible Xcode installation:

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open FlowEditor.xcodeproj
```

Before a release build:
1. Use the authorized release branch and inspect the complete diff.
2. Generate the project from `project.yml`.
3. Run the Test Run workflow and wait for the Simulator tests to pass.
4. Run the Build iOS IPA workflow and verify the uploaded artifact.
5. Configure signing and provisioning before attempting TestFlight distribution.
6. Verify app version/build number, permissions, packaged resources and absence of secrets.
7. Test project creation, media import, editing, background save/recovery, playback and export on supported physical devices.

## Release validation

- Verify project save/reopen, backup recovery and legacy manifest migration.
- Test large media imports, iCloud downloads, low-storage errors, duplicate decisions and per-file retries.
- Verify timeline editing, keyframe behavior, nested compositions and track mattes.
- Verify audio synchronization, export cancellation, partial-file cleanup and Photos save/share.
- Profile memory, thermal behavior, frame pacing and full-resolution export on supported devices.
- Test iPhone X-class hardware, current iPhones and iPad portrait/landscape layouts.

## Artifacts and rollback

- Preserve versioned release artifacts and checksums.
- Keep signing material in an approved secure store.
- Retain the previous known-good release.
- Document project-format migration and rollback behavior.
- Never roll back by overwriting newer user project data with an older snapshot.

## Release runbook

- **Release version:**
- **Commit/tag:**
- **Target platform:** iOS/iPadOS 17.0+
- **Toolchain:** Xcode version used by the workflow
- **Validation workflow/run:**
- **IPA artifact/checksum:**
- **Signing/distribution:**
- **Physical-device verification:**
- **Rollback procedure:**
- **Known limitations:**
