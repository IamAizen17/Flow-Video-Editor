# FLOW Intelligence: Advanced Vision Implementation

Scope: expand the standalone on-device Vision workspace. Keep iOS/iPadOS 17 as the deployment baseline. Newer OS and hardware APIs must be gated at the feature boundary. Do not integrate outputs into the editor timeline in this phase.

## P0 - Engine correctness and capability gates
- [ ] AI-ADV-P0-001 Central capability registry for OS and hardware-gated Vision features.
- [ ] AI-ADV-P0-002 Runtime availability checks and iOS 17 fallbacks.
- [ ] AI-ADV-P0-003 Tests for transform serialization, motion-vector sampling, invalid ROI, and model result normalization.
- [ ] AI-ADV-P0-004 Serialize optical-flow requests, bound sampling, and release pixel buffers promptly.
- [ ] AI-ADV-P0-005 Reject unsupported custom-model file types and never execute imported code.

## P1 - Advanced Vision engine
- [ ] AI-ADV-P1-001 Rectangle tracking across sampled video frames.
- [ ] AI-ADV-P1-002 Trajectory detection with point timestamps and curve coefficients.
- [ ] AI-ADV-P1-003 Translational and homographic image registration.
- [ ] AI-ADV-P1-004 Lens-smudge detection with OS and hardware gates.
- [ ] AI-ADV-P1-005 Custom Core ML model loading for .mlmodel, .mlpackage, and .mlmodelc.
- [ ] AI-ADV-P1-006 Normalize custom-model classification, object-detection, and generic observations.
- [ ] AI-ADV-P1-007 Dedicated optical-flow workspace with bounded vector visualization and export.
- [ ] AI-ADV-P1-008 Visual-similarity workspace with two-image comparison and distance interpretation.
- [ ] AI-ADV-P1-009 Person-instance chooser with per-person preview and selected-instance export.

## P2 - Capture and document workflows
- [ ] AI-ADV-P2-001 VisionKit multi-page document scanner and PDF export.
- [ ] AI-ADV-P2-002 Interactive live text and barcode scanning with VisionKit DataScanner.
- [ ] AI-ADV-P2-003 Camera permission, availability, and simulator fallback states.
- [ ] AI-ADV-P2-004 Persist source references so history retry can restore inputs.
- [ ] AI-ADV-P2-005 Per-record deletion, bulk deletion, retry, and safe output cleanup.

## P3 - Transparent video production
- [ ] AI-ADV-P3-001 Preserve source audio in HEVC-with-alpha exports.
- [ ] AI-ADV-P3-002 Validate audio formats, timestamps, channel layouts, and writer passthrough support.
- [ ] AI-ADV-P3-003 Handle variable frame rate, rotation, cancellation, and partial-file cleanup.
- [ ] AI-ADV-P3-004 Verify alpha and audio playback on physical devices and in Photos/Files/AVPlayer.

## P4 - UI and release verification
- [ ] AI-ADV-P4-001 Add advanced tools to FLOW Intelligence navigation and categories.
- [ ] AI-ADV-P4-002 Add tool-specific progress, empty, unsupported, failure, cancellation, and completed states.
- [ ] AI-ADV-P4-003 For iOS 18-only features, block execution before iOS 18 and show: "This feature is only available on iOS 18. Update iOS to use it. (But honestly, iOS 17 is peak asf. Don't let us convince you.)"
- [ ] AI-ADV-P4-004 For iOS 26 or hardware-gated features, explain their actual requirement rather than showing the iOS 18 message.
- [ ] AI-ADV-P4-005 Add retry/deletion/cleanup controls and an explicit source/output retention policy.
- [ ] AI-ADV-P4-006 Verify on an older iOS 17 device, a current iOS 17/18 device, and an iOS 18+ device.

## Implementation evidence
The advanced engine file currently implements rectangle tracking, trajectory detection, translational/homographic registration, custom Core ML inference, lens-smudge confidence, and sampled optical-flow vectors. Keep these items unchecked until CI and device verification pass.
